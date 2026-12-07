import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../database/app_database.dart';
import '../database/local_store.dart';
import '../error/exceptions.dart';
import 'sync_api.dart';

/// Resultado de um ciclo de sync (push + pull).
class SyncRunResult {
  /// Operações aplicadas (ou já aplicadas antes) no servidor.
  final int sent;

  /// Operações recusadas de forma permanente neste ciclo.
  final int rejected;

  /// Operações que voltaram para a fila com backoff.
  final int retrying;

  /// Mudanças recebidas no pull.
  final int pulled;

  /// Operações seguradas pelo servidor por bloqueio de escrita da assinatura
  /// (`blocked`/`ESCRITA_BLOQUEADA`): continuam guardadas no aparelho.
  final int blocked;

  /// Erro que interrompeu o ciclo (sem rede, sessão expirada...).
  final Object? error;

  const SyncRunResult({
    this.sent = 0,
    this.rejected = 0,
    this.retrying = 0,
    this.pulled = 0,
    this.blocked = 0,
    this.error,
  });

  bool get ok => error == null;

  @override
  String toString() =>
      'SyncRunResult(sent: $sent, rejected: $rejected, retrying: $retrying, pulled: $pulled, blocked: $blocked, error: $error)';
}

/// Motor do sync offline-first de um usuário (P2-B).
///
/// Ciclo ([syncNow]): envia a fila em ordem causal (pai antes do filho; um
/// registro com operação presa bloqueia as seguintes dele e dos filhos),
/// aplica os resultados e depois puxa o delta desde o cursor salvo.
///
/// - Falha transitória (sem rede, timeout, 5xx, `error`): a operação volta
///   para a fila com backoff exponencial ([backoffFor]); nunca fica presa.
/// - Recusa permanente (`rejected`): fica visível até o usuário descartar.
/// - `applied`/`duplicate`: sai da fila e a cópia local recebe a versão do
///   servidor.
class SyncService {
  final LocalStore store;
  final SyncApi api;
  final String userId;
  final DateTime Function() _now;
  final Random _random;

  /// Máximo de operações por push (o servidor aceita até 200).
  static const int maxOpsPorPush = 200;

  static const String _cursorKey = 'pull_cursor';

  Future<SyncRunResult>? _running;
  Timer? _debounce;
  bool _parado = false;

  /// `true` depois de [parar]/[dispose]: nenhum ciclo novo começa e o pull
  /// em andamento para antes da próxima página (logout, troca de usuário).
  bool get parado => _parado;

  SyncService({
    required this.store,
    required this.api,
    required this.userId,
    DateTime Function()? now,
    Random? random,
  })  : _now = now ?? DateTime.now,
        _random = random ?? Random();

  /// Espera antes da tentativa número [attempts] (1, 2, ...): 5 s, 10 s,
  /// 20 s... até 15 min, com ±20% de variação para não sincronizar todos
  /// os aparelhos no mesmo instante.
  Duration backoffFor(int attempts) {
    final base = 5 * pow(2, max(0, attempts - 1));
    final seconds = min(base.toDouble(), 900.0);
    final jitter = 0.8 + _random.nextDouble() * 0.4;
    return Duration(milliseconds: (seconds * 1000 * jitter).round());
  }

  /// Executa um ciclo agora. Chamadas simultâneas compartilham o mesmo ciclo.
  Future<SyncRunResult> syncNow() {
    if (_parado) return Future.value(SyncRunResult(error: StateError('sync parado')));
    return _running ??= _run().whenComplete(() => _running = null);
  }

  /// Pede um ciclo em breve (agrupa gravações seguidas).
  void requestSync({Duration delay = const Duration(milliseconds: 800)}) {
    _debounce?.cancel();
    _debounce = Timer(delay, () => unawaited(syncNow()));
  }

  /// Para o sync deste usuário (logout): cancela o pedido agendado e faz o
  /// ciclo em andamento parar na próxima página, sem gravar mais nada dele.
  void parar() {
    _parado = true;
    _debounce?.cancel();
  }

  void dispose() => parar();

  /// Espera antes de reenviar uma operação segurada por bloqueio de escrita.
  /// Não é erro: o sync só para de insistir; [SyncNotifier.liberarBloqueadas]
  /// libera na hora quando a assinatura é regularizada.
  static const Duration blockedRetry = Duration(minutes: 30);

  Future<SyncRunResult> _run() async {
    var sent = 0, rejected = 0, retrying = 0, pulled = 0, blocked = 0;
    try {
      // Envia em rodadas até esvaziar o que está elegível agora.
      for (var round = 0; round < 20; round++) {
        final r = await _pushOnce();
        sent += r.sent;
        rejected += r.rejected;
        retrying += r.retrying;
        blocked += r.blocked;
        if (r.error != null) {
          return SyncRunResult(sent: sent, rejected: rejected, retrying: retrying, blocked: blocked, error: r.error);
        }
        if (r.sent + r.rejected + r.retrying + r.blocked == 0 || r.retrying > 0 || r.blocked > 0) break;
      }
      pulled = await _pullAll();
      return SyncRunResult(sent: sent, rejected: rejected, retrying: retrying, pulled: pulled, blocked: blocked);
    } catch (e) {
      debugPrint('[SyncService] ciclo interrompido: $e');
      return SyncRunResult(
          sent: sent, rejected: rejected, retrying: retrying, pulled: pulled, blocked: blocked, error: e);
    }
  }

  Future<void> _block(OutboxOp op, String? message) => store.retryOp(op.opId,
      nextAttemptAt: _now().add(blockedRetry),
      code: kCodigoEscritaBloqueada,
      message: message ?? 'Registro guardado no aparelho: a assinatura está com escrita bloqueada.');

  /// Seleciona as operações elegíveis respeitando a ordem causal.
  @visibleForTesting
  static List<OutboxOp> selectBatch(List<OutboxOp> ops, DateTime now, {int limit = maxOpsPorPush}) {
    final blocked = <String>{};
    final batch = <OutboxOp>[];
    for (final op in ops) {
      final dependsOnBlocked =
          blocked.contains(op.entityId) || (op.parentId != null && blocked.contains(op.parentId));
      final waiting = op.status != OutboxStatus.pending ||
          (op.nextAttemptAt != null && op.nextAttemptAt!.isAfter(now));
      if (dependsOnBlocked || waiting || batch.length >= limit) {
        blocked.add(op.entityId);
        continue;
      }
      batch.add(op);
    }
    return batch;
  }

  Future<SyncRunResult> _pushOnce() async {
    final batch = selectBatch(await store.outbox(userId), _now());
    if (batch.isEmpty) return const SyncRunResult();
    await store.markAttempted(batch.map((o) => o.seq));
    final attempts = {for (final o in batch) o.opId: o.attempts + 1};

    final List<SyncOpResult> results;
    try {
      results = await api.push(await store.deviceId(), batch);
    } on AuthException catch (e) {
      // Sessão expirada: a fila espera o novo login (nada é perdido).
      return SyncRunResult(error: e);
    } on ServerException catch (e) {
      final code = e.statusCode ?? 0;
      if (e.code == kCodigoEscritaBloqueada || code == 402) {
        // Assinatura com escrita bloqueada: nada é descartado nem vira erro.
        for (final op in batch) {
          await _block(op, e.message);
        }
        return SyncRunResult(blocked: batch.length);
      }
      if (code >= 400 && code < 500 && code != 408 && code != 429) {
        // Envio inteiro recusado (contrato): não adianta repetir igual.
        for (final op in batch) {
          await store.rejectOp(op, code: e.code, message: e.message);
        }
        return SyncRunResult(rejected: batch.length);
      }
      await _retryAll(batch, attempts, e.code, e.message);
      return SyncRunResult(retrying: batch.length, error: e);
    } on NetworkException catch (e) {
      await _retryAll(batch, attempts, e.code, e.message);
      return SyncRunResult(retrying: batch.length, error: e);
    }

    final byOp = {for (final r in results) r.opId: r};
    var sent = 0, rejected = 0, retrying = 0, blocked = 0;
    for (final op in batch) {
      final r = byOp[op.opId];
      if (r == null) {
        await store.retryOp(op.opId, nextAttemptAt: _now().add(backoffFor(attempts[op.opId]!)));
        retrying++;
        continue;
      }
      if (r.isDone) {
        await store.completeOp(op.opId);
        if (r.record != null) {
          final rec = r.record!;
          if (rec['deleted_at'] != null) {
            await store.applyTombstone(userId, op.entity, rec['id'] as String);
          } else {
            await store.applyServerRecord(userId, op.entity, rec, replacesId: op.entityId);
          }
        }
        sent++;
      } else if (r.isBlocked) {
        await _block(op, r.errorMessage);
        blocked++;
      } else if (r.status == 'rejected') {
        if (r.errorCode == 'REGISTRO_EXCLUIDO' || (op.action == 'delete' && r.errorCode == 'NOT_FOUND')) {
          // Excluído em outro aparelho (ou já inexistente): segue o servidor.
          await store.applyTombstone(userId, op.entity, op.entityId);
          sent++;
        } else {
          await store.rejectOp(op,
              code: r.errorCode ?? 'REJECTED', message: r.errorMessage ?? 'Recusado pelo servidor.');
          rejected++;
        }
      } else {
        await store.retryOp(op.opId,
            nextAttemptAt: _now().add(backoffFor(attempts[op.opId]!)),
            code: r.errorCode,
            message: r.errorMessage);
        retrying++;
      }
    }
    return SyncRunResult(sent: sent, rejected: rejected, retrying: retrying, blocked: blocked);
  }

  /// Libera as operações bloqueadas e tenta enviar de novo.
  Future<SyncRunResult> releaseBlockedAndSync() async {
    await store.releaseBlocked(userId);
    return syncNow();
  }

  Future<void> _retryAll(List<OutboxOp> batch, Map<String, int> attempts, String code, String message) async {
    for (final op in batch) {
      await store.retryOp(op.opId,
          nextAttemptAt: _now().add(backoffFor(attempts[op.opId]!)), code: code, message: message);
    }
  }

  Future<int> _pullAll() async {
    var cursor = await store.getMeta(userId, _cursorKey);
    var total = 0;
    List<String>? granjas;
    for (var page = 0; page < 1000; page++) {
      if (_parado) return total;
      final p = await api.pull(cursor);
      if (_parado) return total;
      granjas ??= p.granjas;
      // A página inteira numa transação: as telas são avisadas uma vez.
      await store.applyServerPage(userId, [
        for (final c in p.changes) (entity: c.entity, id: c.id, record: c.deleted ? null : c.record),
      ]);
      total += p.changes.length;
      if (p.cursor.isNotEmpty) {
        cursor = p.cursor;
        await store.setMeta(userId, _cursorKey, cursor);
      }
      if (!p.hasMore) break;
    }
    if (_parado) return total;
    if (granjas != null) {
      await store.purgeOutsideGranjas(userId, granjas.toSet());
    }
    await store.setMeta(userId, 'last_sync', _now().toUtc().toIso8601String());
    return total;
  }

  /// Esquece o cursor: o próximo ciclo refaz a carga completa.
  Future<void> resetCursor() => store.setMeta(userId, _cursorKey, null);

  /// Descarta uma operação (confirmada pelo usuário).
  Future<void> discard(String opId) async {
    if (await store.discardOp(userId, opId)) {
      await resetCursor();
    }
  }

  /// Último ciclo completo (pull) deste usuário.
  Future<DateTime?> lastSync() async {
    final v = await store.getMeta(userId, 'last_sync');
    return v == null ? null : DateTime.tryParse(v)?.toLocal();
  }
}
