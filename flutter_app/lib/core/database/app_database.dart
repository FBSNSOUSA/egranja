/// Banco local Drift do eGranja (offline-first, P2-B).
///
/// - [LocalRecords]: cópia local de cada registro sincronizável, guardada
///   como o JSON do protocolo (`docs/sync.md`). O id é o UUID definitivo,
///   gerado no aparelho quando o registro nasce offline (SYNC-004/007).
///   Cada linha pertence a um usuário (SYNC-011).
/// - [SyncOutbox]: fila de operações a enviar (`op_id`, retry com backoff,
///   rejeição permanente visível). Gravada na MESMA transação do registro.
/// - [SyncMeta]: cursor do pull e id do aparelho.
/// - [Pesagens]/[PesagemItems]: rascunho da pesagem ave a ave em andamento.
library;

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'daos/pesagens_dao.dart';

part 'app_database.g.dart';

// ============================================================================
// SYNC
// ============================================================================

/// Registro sincronizável no aparelho.
@DataClassName('LocalRecord')
class LocalRecords extends Table {
  /// Dono da cópia local (o mesmo aparelho pode ter mais de um usuário).
  TextColumn get usuarioId => text()();

  /// Entidade do protocolo (`mortalidade`, `lote`...).
  TextColumn get entity => text()();

  /// UUID do registro (definitivo, igual no servidor).
  TextColumn get id => text()();

  /// Id do pai (granja do galpão, galpão do lote, lote do registro diário).
  TextColumn get parentId => text().nullable()();

  /// Registro no formato do protocolo (as colunas do servidor).
  TextColumn get dataJson => text()();

  /// `updated_at` do servidor que o aparelho conhece (base para editar).
  TextColumn get serverVersion => text().nullable()();

  /// `synced`, `pending` (aguardando envio) ou `error` (recusado).
  TextColumn get syncStatus => text().withDefault(const Constant('synced'))();

  DateTimeColumn get updatedAtLocal => dateTime()();

  @override
  Set<Column> get primaryKey => {usuarioId, entity, id};
}

/// Operação pendente de envio (outbox).
@DataClassName('OutboxOp')
class SyncOutbox extends Table {
  /// Ordem de criação (o envio respeita a ordem causal).
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get opId => text().unique()();
  TextColumn get usuarioId => text()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get parentId => text().nullable()();

  /// `upsert` ou `delete`.
  TextColumn get action => text()();
  TextColumn get payloadJson => text().nullable()();
  TextColumn get baseVersion => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// `pending` (envia quando [nextAttemptAt] passar) ou `rejected`
  /// (recusa permanente: fica visível até o usuário descartar).
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  TextColumn get lastErrorCode => text().nullable()();
  TextColumn get lastErrorMessage => text().nullable()();
}

/// Metadados do sync por usuário (`*` = do aparelho).
@DataClassName('SyncMetaEntry')
class SyncMeta extends Table {
  TextColumn get usuarioId => text()();
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {usuarioId, key};
}

// ============================================================================
// RASCUNHO DA PESAGEM
// ============================================================================

/// Rascunho da pesagem em andamento (antes de salvar).
class Pesagens extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get serverId => text().nullable()();
  TextColumn get loteId => text()();
  DateTimeColumn get data => dateTime()();
  IntColumn get quantidadeTotal => integer()();
  RealColumn get pesoTotal => real()();
  RealColumn get pesoMedio => real()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// Amostras do rascunho da pesagem.
class PesagemItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get serverId => text().nullable()();
  TextColumn get pesagemId => text()();
  IntColumn get quantidade => integer()();
  RealColumn get peso => real()();
  RealColumn get pesoMedio => real()();
  DateTimeColumn get createdAt => dateTime()();
}

// ============================================================================
// DATABASE
// ============================================================================

@DriftDatabase(
  tables: [LocalRecords, SyncOutbox, SyncMeta, Pesagens, PesagemItems],
  daos: [PesagensDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Construtor para testes (ex.: `NativeDatabase.memory()`).
  AppDatabase.forTesting(super.executor);

  /// v1: 12 tabelas espelho com PK inteira e fila por URL (nunca usadas
  /// em campo, D70). v2: armazenamento por entidade + outbox (P2-B).
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) => m.createAll(),
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            // Tabelas da v1 sem uso real: o aparelho volta a ser preenchido
            // pelo pull. O rascunho da pesagem (pesagens) é preservado.
            for (final t in const [
              'lotes', 'mortalidades', 'feed_receipts', 'feed_consumptions',
              'water_consumptions', 'checklists', 'mensagens', 'galpaos',
              'benchmarks_linhagem', 'sync_queue_entries',
            ]) {
              await customStatement('DROP TABLE IF EXISTS $t');
            }
            await m.createTable(localRecords);
            await m.createTable(syncOutbox);
            await m.createTable(syncMeta);
          }
        },
        beforeOpen: (details) async {
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_local_records_parent '
            'ON local_records (usuario_id, entity, parent_id)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_sync_outbox_user '
            'ON sync_outbox (usuario_id, status, seq)',
          );
        },
      );
}

QueryExecutor _openConnection() {
  return driftDatabase(
    name: 'egranja',
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('sqlite3.wasm'),
      driftWorker: Uri.parse('drift_worker.js'),
    ),
  );
}
