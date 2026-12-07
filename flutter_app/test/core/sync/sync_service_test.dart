import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/sync/sync_api.dart';
import 'package:egranja_flutter/core/sync/sync_service.dart';

import '../../helpers/offline_test_helpers.dart';

/// Servidor falso que segue o contrato do /sync (docs/sync.md): aplica por
/// op_id (reenvio = duplicate), devolve o registro com `updated_at` do
/// servidor e entrega o pull por cursor.
class FakeSyncApi implements SyncApi {
  final Map<String, Map<String, dynamic>> records = {}; // entity/id -> record
  final Set<String> appliedOps = {};
  final List<List<Map<String, dynamic>>> pushes = [];
  final List<String?> pullCursors = [];
  final List<SyncChange> pending = [];
  List<String> granjas = const ['G1'];
  int clock = 0;

  /// Segura a resposta do pull (simula rede lenta) até ser completado.
  Completer<void>? segurarPull;

  /// Programa a resposta de uma operação (`rejected`/`error`) por entidade.
  final Map<String, SyncOpResult Function(OutboxOp)> overrides = {};
  Object? pushError;

  @override
  Future<List<SyncOpResult>> push(String deviceId, List<OutboxOp> ops) async {
    pushes.add(ops.map(outboxOpToJson).toList());
    if (pushError != null) throw pushError!;
    return [
      for (final op in ops)
        if (overrides[op.entity] != null)
          overrides[op.entity]!(op)
        else
          _apply(op),
    ];
  }

  SyncOpResult _apply(OutboxOp op) {
    final key = '${op.entity}/${op.entityId}';
    final dup = !appliedOps.add(op.opId);
    if (!dup) {
      final payload = Map<String, dynamic>.from(outboxOpToJson(op)['payload'] as Map? ?? {});
      records[key] = {
        ...?records[key],
        ...payload,
        'id': op.entityId,
        'updated_at': 'v${++clock}',
        if (op.action == 'delete') 'deleted_at': 'agora',
      };
    }
    return SyncOpResult(
      opId: op.opId,
      entity: op.entity,
      id: op.entityId,
      status: dup ? 'duplicate' : 'applied',
      record: records[key],
    );
  }

  @override
  Future<SyncPullPage> pull(String? cursor, {int limit = 500}) async {
    pullCursors.add(cursor);
    if (segurarPull != null) await segurarPull!.future;
    final page = List<SyncChange>.from(pending);
    pending.clear();
    return SyncPullPage(changes: page, cursor: 'c${pullCursors.length}', hasMore: false, granjas: granjas);
  }
}

void main() {
  late AppDatabase db;
  late LocalStore store;
  late FakeSyncApi api;
  late DateTime now;
  late SyncService sync;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    api = FakeSyncApi();
    now = DateTime.utc(2026, 12, 3, 10);
    sync = SyncService(store: store, api: api, userId: 'u1', now: () => now, random: Random(1));
  });
  tearDown(() => db.close());

  Future<void> saveMort(String id, int qtd, {String lote = 'L1'}) => store.saveLocal(
        user: 'u1',
        entity: 'mortalidade',
        id: id,
        record: {'id': id, 'lote_id': lote, 'data': '2026-12-03', 'quantidade': qtd},
        payload: {'lote_id': lote, 'data': '2026-12-03', 'quantidade': qtd},
      );

  group('contrato do push', () {
    test('envia op_id, entity, action, id do aparelho e payload; sai da fila ao aplicar', () async {
      await saveMort('m1', 3);
      final r = await sync.syncNow();

      expect(r.ok, isTrue);
      expect(r.sent, 1);
      final sent = api.pushes.single.single;
      expect(sent['entity'], 'mortalidade');
      expect(sent['action'], 'upsert');
      expect(sent['id'], 'm1');
      expect(sent['op_id'], isNotEmpty);
      expect(sent['payload'], {'lote_id': 'L1', 'data': '2026-12-03', 'quantidade': 3});
      expect(sent.containsKey('base_version'), isFalse);

      expect(await store.outbox('u1'), isEmpty);
      final rec = await store.get('u1', 'mortalidade', 'm1');
      expect(rec!.syncStatus, LocalSyncStatus.synced);
      expect(rec.serverVersion, 'v1');
    });

    test('edicao seguinte leva a versao do servidor como base_version', () async {
      await saveMort('m1', 3);
      await sync.syncNow();
      await saveMort('m1', 4);
      await sync.syncNow();
      expect(api.pushes.last.single['base_version'], 'v1');
    });

    test('reenvio depois de timeout usa o mesmo op_id e e aceito como duplicate', () async {
      await saveMort('m1', 3);
      api.pushError = const NetworkException(code: 'TIMEOUT', message: 'timeout');
      final r1 = await sync.syncNow();
      expect(r1.ok, isFalse);
      expect(r1.retrying, 1);
      final opId = api.pushes.single.single['op_id'];

      // O servidor tinha aplicado (timeout depois do commit).
      api.appliedOps.add(opId as String);
      api.pushError = null;
      now = now.add(const Duration(minutes: 1));
      final r2 = await sync.syncNow();
      expect(r2.sent, 1);
      expect(api.pushes.last.single['op_id'], opId);
      expect(await store.outbox('u1'), isEmpty);
    });
  });

  group('fila com retry e backoff (sem failed eterno)', () {
    test('falha transitoria agenda nova tentativa e respeita o backoff', () async {
      await saveMort('m1', 3);
      api.pushError = const ServerException(code: 'INTERNAL_ERROR', statusCode: 503);
      await sync.syncNow();

      final op = (await store.outbox('u1')).single;
      expect(op.status, OutboxStatus.pending);
      expect(op.attempts, 1);
      expect(op.nextAttemptAt!.isAfter(now), isTrue);

      // Antes do horario: nao reenvia.
      api.pushError = null;
      await sync.syncNow();
      expect(api.pushes, hasLength(1));

      // Depois do horario: reenvia e conclui.
      now = op.nextAttemptAt!.add(const Duration(seconds: 1));
      final r = await sync.syncNow();
      expect(r.sent, 1);
      expect(await store.outbox('u1'), isEmpty);
    });

    test('backoff cresce e para em 15 min', () {
      final s = SyncService(store: store, api: api, userId: 'u1', random: Random(0));
      final d1 = s.backoffFor(1), d3 = s.backoffFor(3), d20 = s.backoffFor(20);
      expect(d1.inSeconds, inInclusiveRange(4, 6));
      expect(d3.inSeconds, inInclusiveRange(16, 24));
      expect(d20.inSeconds, lessThanOrEqualTo(1080));
    });

    test('status error de uma operacao volta para a fila; as outras seguem', () async {
      await saveMort('m1', 3);
      await store.saveLocal(
          user: 'u1',
          entity: 'consumo_agua',
          id: 'a1',
          record: {'id': 'a1', 'lote_id': 'L1'},
          payload: {'lote_id': 'L1', 'data': '2026-12-03', 'quantidade_litros': 10});
      api.overrides['consumo_agua'] = (op) => SyncOpResult(
          opId: op.opId, entity: op.entity, id: op.entityId, status: 'error', errorCode: 'INTERNAL_ERROR');
      final r = await sync.syncNow();
      expect(r.sent, 1);
      expect(r.retrying, 1);
      final left = await store.outbox('u1');
      expect(left.single.entityId, 'a1');
      expect(left.single.status, OutboxStatus.pending);
    });

    test('recusa permanente fica visivel e bloqueia os filhos do registro', () async {
      await store.saveLocal(
          user: 'u1',
          entity: 'lote',
          id: 'L9',
          record: {'id': 'L9', 'galpao_id': 'P1'},
          payload: {'galpao_id': 'P1', 'quantidade': 0});
      await saveMort('m9', 1, lote: 'L9');
      api.overrides['lote'] = (op) => SyncOpResult(
          opId: op.opId,
          entity: op.entity,
          id: op.entityId,
          status: 'rejected',
          errorCode: 'VALIDATION_ERROR',
          errorMessage: 'Dados invalidos.');

      // Pai e filho vao no mesmo envio, na ordem causal.
      final r = await sync.syncNow();
      expect(api.pushes.first.map((o) => o['entity']), ['lote', 'mortalidade']);
      expect(r.rejected, 1);
      expect(await store.counts('u1'), const OutboxCounts(pending: 0, rejected: 1));
      expect((await store.get('u1', 'lote', 'L9'))!.hasError, isTrue);

      // Filho novo de um pai recusado nao e enviado.
      await saveMort('m10', 2, lote: 'L9');
      api.pushes.clear();
      await sync.syncNow();
      expect(api.pushes, isEmpty);
    });

    test('ordem causal: filho espera o pai que esta em backoff', () {
      OutboxOp op(int seq, String entity, String id, String? parent, {DateTime? next}) => OutboxOp(
            seq: seq,
            opId: 'op$seq',
            usuarioId: 'u1',
            entity: entity,
            entityId: id,
            parentId: parent,
            action: 'upsert',
            createdAt: now,
            status: OutboxStatus.pending,
            attempts: next == null ? 0 : 1,
            nextAttemptAt: next,
          );
      final batch = SyncService.selectBatch([
        op(1, 'lote', 'L1', 'P1', next: now.add(const Duration(minutes: 1))),
        op(2, 'mortalidade', 'm1', 'L1'),
        op(3, 'mortalidade', 'm2', 'L2'),
        op(4, 'lote', 'L2', 'P1'),
      ], now);
      expect(batch.map((o) => o.seq), [3, 4]);
    });

    test('REGISTRO_EXCLUIDO: segue o servidor e apaga a copia local', () async {
      await saveMort('m1', 3);
      api.overrides['mortalidade'] = (op) => SyncOpResult(
          opId: op.opId, entity: op.entity, id: op.entityId, status: 'rejected', errorCode: 'REGISTRO_EXCLUIDO');
      await sync.syncNow();
      expect(await store.get('u1', 'mortalidade', 'm1'), isNull);
      expect(await store.outbox('u1'), isEmpty);
    });

    test('sessao expirada interrompe sem perder a fila', () async {
      await saveMort('m1', 3);
      api.pushError = const AuthException(code: 'UNAUTHORIZED');
      final r = await sync.syncNow();
      expect(r.error, isA<AuthException>());
      expect((await store.outbox('u1')).single.status, OutboxStatus.pending);
    });
  });

  group('pull', () {
    test('aplica mudancas e tombstones e guarda o cursor', () async {
      await store.applyServerRecord('u1', 'mortalidade', {'id': 'velha', 'lote_id': 'L1', 'updated_at': 'v0'});
      api.pending.addAll([
        const SyncChange(entity: 'lote', id: 'L1', deleted: false, record: {'id': 'L1', 'galpao_id': 'P1', 'updated_at': 'v5'}),
        const SyncChange(entity: 'mortalidade', id: 'velha', deleted: true),
      ]);
      final r = await sync.syncNow();
      expect(r.pulled, 2);
      expect(api.pullCursors, [null]);
      expect((await store.get('u1', 'lote', 'L1'))!.serverVersion, 'v5');
      expect(await store.get('u1', 'mortalidade', 'velha'), isNull);

      await sync.syncNow();
      expect(api.pullCursors.last, 'c1', reason: 'delta a partir do cursor salvo');
      expect(await sync.lastSync(), isNotNull);
    });

    test('parar (logout) no meio do pull: nada mais é gravado e nenhum ciclo novo começa', () async {
      api.segurarPull = Completer<void>();
      api.pending.add(const SyncChange(
          entity: 'lote', id: 'L1', deleted: false, record: {'id': 'L1', 'galpao_id': 'P1', 'updated_at': 'v5'}));
      final ciclo = sync.syncNow();
      await Future<void>.delayed(Duration.zero);
      sync.parar();
      api.segurarPull!.complete();
      await ciclo;
      expect(await store.get('u1', 'lote', 'L1'), isNull, reason: 'a página que chegou depois do logout não é gravada');
      expect(await sync.lastSync(), isNull);
      final depois = await sync.syncNow();
      expect(depois.ok, isFalse);
      expect(api.pullCursors, hasLength(1), reason: 'parado, não puxa de novo');
    });

    test('dois ciclos simultaneos compartilham a mesma execucao', () async {
      await saveMort('m1', 3);
      final a = sync.syncNow();
      final b = sync.syncNow();
      await Future.wait([a, b]);
      expect(api.pushes, hasLength(1));
    });
  });

  test('descartar edicao rejeitada refaz a carga completa', () async {
    await store.applyServerRecord('u1', 'mortalidade',
        {'id': 'm1', 'lote_id': 'L1', 'data': '2026-12-03', 'quantidade': 1, 'updated_at': 'v1'});
    await sync.syncNow(); // grava o cursor
    await saveMort('m1', 99);
    api.overrides['mortalidade'] = (op) => SyncOpResult(
        opId: op.opId, entity: op.entity, id: op.entityId, status: 'rejected', errorCode: 'FORBIDDEN');
    await sync.syncNow();
    final op = (await store.outbox('u1')).single;

    await sync.discard(op.opId);
    expect(await store.outbox('u1'), isEmpty);
    api.overrides.clear();
    await sync.syncNow();
    expect(api.pullCursors.last, isNull, reason: 'cursor zerado: carga completa');
  });
}
