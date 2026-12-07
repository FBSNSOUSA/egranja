import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../sync/sync_entities.dart';
import 'app_database.dart';

/// Status de sincronização de um registro local.
abstract final class LocalSyncStatus {
  static const synced = 'synced';
  static const pending = 'pending';
  static const error = 'error';
}

/// Status de uma operação da fila.
abstract final class OutboxStatus {
  static const pending = 'pending';
  static const rejected = 'rejected';
}

/// Registro local já decodificado.
class LocalRecordView {
  final String entity;
  final String id;
  final String? parentId;
  final Map<String, dynamic> data;
  final String? serverVersion;
  final String syncStatus;

  const LocalRecordView({
    required this.entity,
    required this.id,
    required this.parentId,
    required this.data,
    required this.serverVersion,
    required this.syncStatus,
  });

  bool get isPending => syncStatus == LocalSyncStatus.pending;
  bool get hasError => syncStatus == LocalSyncStatus.error;

  factory LocalRecordView.fromRow(LocalRecord r) => LocalRecordView(
        entity: r.entity,
        id: r.id,
        parentId: r.parentId,
        data: Map<String, dynamic>.from(jsonDecode(r.dataJson) as Map),
        serverVersion: r.serverVersion,
        syncStatus: r.syncStatus,
      );
}

/// Contagem da fila de um usuário.
class OutboxCounts {
  /// Aguardando envio (inclui as que esperam o próximo retry).
  final int pending;

  /// Recusadas pelo servidor: precisam de ação do usuário.
  final int rejected;

  /// Pendentes que o servidor segurou por bloqueio de escrita da assinatura
  /// (`ESCRITA_BLOQUEADA`): continuam na fila e contam em [pending].
  final int blocked;

  const OutboxCounts({this.pending = 0, this.rejected = 0, this.blocked = 0});

  int get total => pending + rejected;

  @override
  bool operator ==(Object other) =>
      other is OutboxCounts && other.pending == pending && other.rejected == rejected && other.blocked == blocked;

  @override
  int get hashCode => Object.hash(pending, rejected, blocked);
}

/// Código do servidor para escrita bloqueada por inadimplência.
const kCodigoEscritaBloqueada = 'ESCRITA_BLOQUEADA';

/// Repositório offline: cópia local dos registros + fila de operações.
///
/// Toda gravação do usuário passa por [saveLocal]/[deleteLocal], que gravam
/// o registro e a operação na MESMA transação: ou os dois existem, ou
/// nenhum (nunca um "salvo" sem envio pendente). [SYNC-001]
class LocalStore {
  final AppDatabase db;
  final Uuid _uuid;
  final DateTime Function() _now;

  LocalStore(this.db, {Uuid? uuid, DateTime Function()? now})
      : _uuid = uuid ?? const Uuid(),
        _now = now ?? DateTime.now;

  /// Novo UUID v4 (id de registro ou op_id).
  String newId() => _uuid.v4();

  // ── Leitura ────────────────────────────────────────────────────────────

  SimpleSelectStatement<$LocalRecordsTable, LocalRecord> _byParent(
      String user, String entity, String? parentId) {
    final q = db.select(db.localRecords)
      ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity));
    if (parentId != null) q.where((t) => t.parentId.equals(parentId));
    return q;
  }

  /// Registros de uma entidade (opcionalmente de um pai).
  Future<List<LocalRecordView>> list(String user, String entity, {String? parentId}) async =>
      (await _byParent(user, entity, parentId).get()).map(LocalRecordView.fromRow).toList();

  /// Observa os registros de uma entidade (opcionalmente de um pai).
  ///
  /// Usa os avisos de alteração de tabela do Drift (sem o cache de streams
  /// de consulta, que deixa timers pendentes nos testes de widget).
  Stream<List<LocalRecordView>> watch(String user, String entity, {String? parentId}) =>
      _watchTable(db.localRecords, () => list(user, entity, parentId: parentId));

  Stream<T> _watchTable<T>(TableInfo<Table, dynamic> table, Future<T> Function() read) async* {
    yield await read();
    await for (final _ in db.tableUpdates(TableUpdateQuery.onTable(table))) {
      yield await read();
    }
  }

  /// Um registro.
  Future<LocalRecordView?> get(String user, String entity, String id) async {
    final row = await (db.select(db.localRecords)
          ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity) & t.id.equals(id)))
        .getSingleOrNull();
    return row == null ? null : LocalRecordView.fromRow(row);
  }

  // ── Gravação do usuário ────────────────────────────────────────────────

  /// Grava o registro no aparelho e enfileira o `upsert`.
  ///
  /// [record] é o registro completo (formato do protocolo, para as telas);
  /// [payload] é o que vai para o servidor. Uma edição ainda não enviada
  /// substitui a operação pendente (mesmo `op_id`), sem duplicar.
  Future<void> saveLocal({
    required String user,
    required String entity,
    required String id,
    required Map<String, dynamic> record,
    required Map<String, dynamic> payload,
  }) {
    return db.transaction(() async {
      final now = _now();
      final existing = await get(user, entity, id);
      await db.into(db.localRecords).insertOnConflictUpdate(LocalRecordsCompanion.insert(
            usuarioId: user,
            entity: entity,
            id: id,
            parentId: Value(syncParentIdOf(entity, record)),
            dataJson: jsonEncode(record),
            serverVersion: Value(existing?.serverVersion),
            syncStatus: const Value(LocalSyncStatus.pending),
            updatedAtLocal: now,
          ));

      final unsent = await _unsentUpsert(user, entity, id);
      if (unsent != null) {
        await (db.update(db.syncOutbox)..where((t) => t.seq.equals(unsent.seq)))
            .write(SyncOutboxCompanion(payloadJson: Value(jsonEncode(payload))));
        return;
      }
      await db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(
            opId: newId(),
            usuarioId: user,
            entity: entity,
            entityId: id,
            parentId: Value(syncParentIdOf(entity, record)),
            action: 'upsert',
            payloadJson: Value(jsonEncode(payload)),
            baseVersion: Value(existing?.serverVersion),
            createdAt: now,
          ));
    });
  }

  /// Exclui o registro no aparelho e enfileira o `delete` (tombstone).
  ///
  /// Se o registro nunca chegou ao servidor, some do aparelho e da fila.
  Future<void> deleteLocal({required String user, required String entity, required String id}) {
    return db.transaction(() async {
      final rec = await get(user, entity, id);
      final ops = await (db.select(db.syncOutbox)
            ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity) & t.entityId.equals(id)))
          .get();
      final everSent = rec?.serverVersion != null || ops.any((o) => o.attempts > 0);
      await (db.delete(db.syncOutbox)
            ..where((t) =>
                t.usuarioId.equals(user) &
                t.entity.equals(entity) &
                t.entityId.equals(id) &
                t.attempts.equals(0)))
          .go();
      await _deleteRecord(user, entity, id);
      if (!everSent) return;
      await db.into(db.syncOutbox).insert(SyncOutboxCompanion.insert(
            opId: newId(),
            usuarioId: user,
            entity: entity,
            entityId: id,
            parentId: Value(rec?.parentId),
            action: 'delete',
            baseVersion: Value(rec?.serverVersion),
            createdAt: _now(),
          ));
    });
  }

  Future<OutboxOp?> _unsentUpsert(String user, String entity, String id) =>
      (db.select(db.syncOutbox)
            ..where((t) =>
                t.usuarioId.equals(user) &
                t.entity.equals(entity) &
                t.entityId.equals(id) &
                t.action.equals('upsert') &
                t.status.equals(OutboxStatus.pending) &
                t.attempts.equals(0))
            ..limit(1))
          .getSingleOrNull();

  Future<void> _deleteRecord(String user, String entity, String id) =>
      (db.delete(db.localRecords)
            ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity) & t.id.equals(id)))
          .go();

  // ── Fila ───────────────────────────────────────────────────────────────

  /// Todas as operações do usuário, em ordem de criação.
  Future<List<OutboxOp>> outbox(String user) => (db.select(db.syncOutbox)
        ..where((t) => t.usuarioId.equals(user))
        ..orderBy([(t) => OrderingTerm.asc(t.seq)]))
      .get();

  /// Observa a fila do usuário.
  Stream<List<OutboxOp>> watchOutbox(String user) => _watchTable(db.syncOutbox, () => outbox(user));

  /// Contagens da fila (pendentes e recusadas).
  Stream<OutboxCounts> watchCounts(String user) => watchOutbox(user).map(_counts).distinct();

  /// Contagens atuais da fila.
  Future<OutboxCounts> counts(String user) async => _counts(await outbox(user));

  static OutboxCounts _counts(List<OutboxOp> ops) => OutboxCounts(
        pending: ops.where((o) => o.status == OutboxStatus.pending).length,
        rejected: ops.where((o) => o.status == OutboxStatus.rejected).length,
        blocked: ops
            .where((o) => o.status == OutboxStatus.pending && o.lastErrorCode == kCodigoEscritaBloqueada)
            .length,
      );

  /// Libera as operações seguradas por bloqueio de escrita para o próximo
  /// envio (ex.: depois de regularizar a assinatura).
  Future<void> releaseBlocked(String user) =>
      (db.update(db.syncOutbox)
            ..where((t) =>
                t.usuarioId.equals(user) &
                t.status.equals(OutboxStatus.pending) &
                t.lastErrorCode.equals(kCodigoEscritaBloqueada)))
          .write(const SyncOutboxCompanion(nextAttemptAt: Value(null)));

  /// Marca as operações como enviadas uma vez (antes do envio): a partir
  /// daí uma edição nova não reaproveita o `op_id`, pois o servidor pode
  /// já ter aplicado a operação.
  Future<void> markAttempted(Iterable<int> seqs) async {
    await db.transaction(() async {
      for (final seq in seqs) {
        await db.customUpdate(
          'UPDATE sync_outbox SET attempts = attempts + 1 WHERE seq = ?',
          variables: [Variable.withInt(seq)],
          updates: {db.syncOutbox},
        );
      }
    });
  }

  /// Operação aplicada (ou duplicada) no servidor: sai da fila.
  Future<void> completeOp(String opId) =>
      (db.delete(db.syncOutbox)..where((t) => t.opId.equals(opId))).go();

  /// Falha transitória: tenta de novo em [nextAttemptAt].
  Future<void> retryOp(String opId, {required DateTime nextAttemptAt, String? code, String? message}) =>
      (db.update(db.syncOutbox)..where((t) => t.opId.equals(opId))).write(SyncOutboxCompanion(
        nextAttemptAt: Value(nextAttemptAt),
        lastErrorCode: Value(code),
        lastErrorMessage: Value(message),
      ));

  /// Recusa permanente: a operação fica visível e o registro marcado com erro.
  Future<void> rejectOp(OutboxOp op, {required String code, required String message}) {
    return db.transaction(() async {
      await (db.update(db.syncOutbox)..where((t) => t.opId.equals(op.opId))).write(SyncOutboxCompanion(
        status: const Value(OutboxStatus.rejected),
        lastErrorCode: Value(code),
        lastErrorMessage: Value(message),
      ));
      await (db.update(db.localRecords)
            ..where((t) =>
                t.usuarioId.equals(op.usuarioId) & t.entity.equals(op.entity) & t.id.equals(op.entityId)))
          .write(const LocalRecordsCompanion(syncStatus: Value(LocalSyncStatus.error)));
    });
  }

  /// O usuário descarta uma operação (confirmação explícita na UI).
  ///
  /// Um registro que nunca chegou ao servidor some do aparelho. Uma edição
  /// descartada volta à versão do servidor no próximo pull completo.
  /// Devolve `true` quando é preciso refazer a carga completa.
  Future<bool> discardOp(String user, String opId) {
    return db.transaction(() async {
      final op = await (db.select(db.syncOutbox)..where((t) => t.opId.equals(opId) & t.usuarioId.equals(user)))
          .getSingleOrNull();
      if (op == null) return false;
      await completeOp(opId);
      final others = await (db.select(db.syncOutbox)
            ..where((t) => t.usuarioId.equals(user) & t.entity.equals(op.entity) & t.entityId.equals(op.entityId)))
          .get();
      if (others.isNotEmpty) return false;
      final rec = await get(user, op.entity, op.entityId);
      await _deleteRecord(user, op.entity, op.entityId);
      return rec?.serverVersion != null || op.action == 'delete';
    });
  }

  /// Descarta toda a fila do usuário (logout com descarte confirmado, D32).
  Future<void> discardAll(String user) =>
      (db.delete(db.syncOutbox)..where((t) => t.usuarioId.equals(user))).go();

  // ── Dados vindos do servidor ───────────────────────────────────────────

  /// Aplica a versão do servidor de um registro.
  ///
  /// Com [replacesId] (o servidor guardou com outro id, ex.: checklist do
  /// mesmo dia criado em dois aparelhos) a cópia local e a fila trocam de id.
  /// Se houver operação local pendente para o registro, os dados locais
  /// (mais novos) ficam e só a versão base é atualizada.
  Future<void> applyServerRecord(String user, String entity, Map<String, dynamic> record,
      {String? replacesId}) {
    return db.transaction(() async {
      final id = record['id'] as String;
      if (replacesId != null && replacesId != id) {
        await _deleteRecord(user, entity, replacesId);
        await (db.update(db.syncOutbox)
              ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity) & t.entityId.equals(replacesId)))
            .write(SyncOutboxCompanion(entityId: Value(id)));
        await (db.update(db.syncOutbox)..where((t) => t.usuarioId.equals(user) & t.parentId.equals(replacesId)))
            .write(SyncOutboxCompanion(parentId: Value(id)));
      }
      final version = record['updated_at'] as String?;
      final pending = await (db.select(db.syncOutbox)
            ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity) & t.entityId.equals(id)))
          .get();
      final existing = await get(user, entity, id);
      if (pending.isNotEmpty && existing != null) {
        await (db.update(db.localRecords)
              ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity) & t.id.equals(id)))
            .write(LocalRecordsCompanion(serverVersion: Value(version)));
        return;
      }
      await db.into(db.localRecords).insertOnConflictUpdate(LocalRecordsCompanion.insert(
            usuarioId: user,
            entity: entity,
            id: id,
            parentId: Value(syncParentIdOf(entity, record)),
            dataJson: jsonEncode(record),
            serverVersion: Value(version),
            syncStatus: const Value(LocalSyncStatus.synced),
            updatedAtLocal: _now(),
          ));
    });
  }

  /// Aplica uma página do pull numa transação só ([record] nulo = tombstone),
  /// com as mesmas regras de [applyServerRecord] e [applyTombstone].
  ///
  /// Uma transação por registro avisava as telas a cada registro: cada
  /// `watch` relia a tabela inteira (e decodificava o JSON) a cada um, custo
  /// quadrático no 1º acesso, que no navegador (SQLite em WASM) passava de 30 s
  /// para poucas centenas de registros. Assim o aviso sai uma vez por página.
  Future<void> applyServerPage(String user, List<({String entity, String id, Map<String, dynamic>? record})> changes) {
    if (changes.isEmpty) return Future.value();
    return db.transaction(() async {
      final pendentes = {for (final o in await outbox(user)) '${o.entity}\u0000${o.entityId}'};
      // Só os registros com edição local pendente precisam de leitura; o resto
      // vai num batch (uma ida ao banco por página: no navegador cada comando
      // separado é uma troca de mensagens com o worker do SQLite).
      final manterLocal = <String>{};
      for (final c in changes) {
        final rec = c.record;
        if (rec == null) continue;
        final id = rec['id'] as String;
        final chave = '${c.entity}\u0000$id';
        if (pendentes.contains(chave) && await get(user, c.entity, id) != null) manterLocal.add(chave);
      }
      final agora = _now();
      await db.batch((b) {
        for (final c in changes) {
          final rec = c.record;
          if (rec == null) {
            b.deleteWhere(db.localRecords,
                (t) => t.usuarioId.equals(user) & t.entity.equals(c.entity) & t.id.equals(c.id));
            if (pendentes.contains('${c.entity}\u0000${c.id}')) {
              b.deleteWhere(db.syncOutbox,
                  (t) => t.usuarioId.equals(user) & t.entity.equals(c.entity) & t.entityId.equals(c.id));
            }
            continue;
          }
          final id = rec['id'] as String;
          final version = rec['updated_at'] as String?;
          if (manterLocal.contains('${c.entity}\u0000$id')) {
            // Edição local pendente: os dados locais (mais novos) ficam.
            b.update(db.localRecords, LocalRecordsCompanion(serverVersion: Value(version)),
                where: (t) => t.usuarioId.equals(user) & t.entity.equals(c.entity) & t.id.equals(id));
            continue;
          }
          b.insertAllOnConflictUpdate(
            db.localRecords,
            [LocalRecordsCompanion.insert(
              usuarioId: user,
              entity: c.entity,
              id: id,
              parentId: Value(syncParentIdOf(c.entity, rec)),
              dataJson: jsonEncode(rec),
              serverVersion: Value(version),
              syncStatus: const Value(LocalSyncStatus.synced),
              updatedAtLocal: agora,
            )],
          );
        }
      });
    });
  }

  /// Aplica um tombstone: o registro some do aparelho, com as operações
  /// locais sobre ele (o servidor recusaria: registro excluído).
  Future<void> applyTombstone(String user, String entity, String id) {
    return db.transaction(() async {
      await _deleteRecord(user, entity, id);
      await (db.delete(db.syncOutbox)
            ..where((t) => t.usuarioId.equals(user) & t.entity.equals(entity) & t.entityId.equals(id)))
          .go();
    });
  }

  /// Remove do aparelho o que pertence a granjas que o usuário não lê mais
  /// (vínculo removido). Registros com envio pendente são mantidos.
  Future<void> purgeOutsideGranjas(String user, Set<String> granjas) {
    return db.transaction(() async {
      Future<List<String>> removeWhere(String entity, bool Function(LocalRecordView) gone) async {
        final removed = <String>[];
        for (final r in await list(user, entity)) {
          if (gone(r) && !r.isPending && !r.hasError) {
            await _deleteRecord(user, entity, r.id);
            removed.add(r.id);
          }
        }
        return removed;
      }

      await removeWhere(SyncEntity.granja, (r) => !granjas.contains(r.id));
      for (final entity in kEntidadesDeGranja) {
        await removeWhere(entity, (r) => !granjas.contains(r.parentId));
      }
      final galpoesFora = await removeWhere(SyncEntity.galpao, (r) => !granjas.contains(r.parentId));
      for (final entity in kEntidadesDeGalpao) {
        await removeWhere(entity, (r) => galpoesFora.contains(r.parentId));
      }
      final lotesFora = await removeWhere(SyncEntity.lote, (r) => galpoesFora.contains(r.parentId));
      if (lotesFora.isEmpty) return;
      for (final entity in kEntidadesDeLote) {
        await removeWhere(entity, (r) => lotesFora.contains(r.parentId));
      }
    });
  }

  // ── Metadados ──────────────────────────────────────────────────────────

  Future<String?> getMeta(String user, String key) async => (await (db.select(db.syncMeta)
            ..where((t) => t.usuarioId.equals(user) & t.key.equals(key)))
          .getSingleOrNull())
      ?.value;

  Future<void> setMeta(String user, String key, String? value) async {
    if (value == null) {
      await (db.delete(db.syncMeta)..where((t) => t.usuarioId.equals(user) & t.key.equals(key))).go();
      return;
    }
    await db.into(db.syncMeta).insertOnConflictUpdate(
        SyncMetaCompanion.insert(usuarioId: user, key: key, value: value));
  }

  /// Id estável deste aparelho (vai no push e no log de conflitos).
  Future<String> deviceId() async {
    final current = await getMeta('*', 'device_id');
    if (current != null) return current;
    final id = newId();
    await setMeta('*', 'device_id', id);
    return id;
  }

  /// Troca de usuário no aparelho (LGPD-007): apaga as cópias locais e os
  /// metadados dos OUTROS usuários. Só a fila de envio deles fica (D32: nada
  /// é descartado sem confirmação), invisível para [user] e enviada quando o
  /// dono entrar de novo.
  Future<void> purgeOtherUsers(String user) {
    return db.transaction(() async {
      await (db.delete(db.localRecords)..where((t) => t.usuarioId.equals(user).not())).go();
      await (db.delete(db.syncMeta)
            ..where((t) => t.usuarioId.equals(user).not() & t.usuarioId.equals('*').not()))
          .go();
    });
  }

  /// Apaga tudo do usuário neste aparelho (logout, SYNC-011).
  Future<void> clearUser(String user) {
    return db.transaction(() async {
      await (db.delete(db.syncOutbox)..where((t) => t.usuarioId.equals(user))).go();
      await (db.delete(db.localRecords)..where((t) => t.usuarioId.equals(user))).go();
      await (db.delete(db.syncMeta)..where((t) => t.usuarioId.equals(user))).go();
    });
  }
}
