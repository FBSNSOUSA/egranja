/// Entidades do protocolo de sync (espelho de
/// `backend/internal/service/sync_entities.go`).
///
/// Para tornar uma entidade nova sincronizável, registre aqui o nome e a
/// coluna do pai (ver `docs/sync.md`). O armazenamento local é genérico
/// ([LocalRecords]); não é preciso criar tabela no Drift.
library;

/// Nomes das entidades.
abstract final class SyncEntity {
  static const granja = 'granja';
  static const galpao = 'galpao';
  static const lote = 'lote';
  static const pesagem = 'pesagem';
  static const mortalidade = 'mortalidade';
  static const recebimentoRacao = 'recebimento_racao';
  static const consumoRacao = 'consumo_racao';
  static const consumoAgua = 'consumo_agua';
  static const ambiencia = 'ambiencia';
  static const checklist = 'checklist';
}

/// Coluna do registro que aponta para o pai (`null` = raiz).
const Map<String, String?> kSyncParentField = {
  SyncEntity.granja: null,
  SyncEntity.galpao: 'granja_id',
  SyncEntity.lote: 'galpao_id',
  SyncEntity.pesagem: 'lote_id',
  SyncEntity.mortalidade: 'lote_id',
  SyncEntity.recebimentoRacao: 'lote_id',
  SyncEntity.consumoRacao: 'lote_id',
  SyncEntity.consumoAgua: 'lote_id',
  SyncEntity.ambiencia: 'lote_id',
  SyncEntity.checklist: 'lote_id',
};

/// Entidades filhas de lote (apagadas junto quando o lote sai do escopo).
Iterable<String> get kEntidadesDeLote =>
    kSyncParentField.entries.where((e) => e.value == 'lote_id').map((e) => e.key);

/// Id do pai lido do registro.
String? syncParentIdOf(String entity, Map<String, dynamic> record) {
  final field = kSyncParentField[entity];
  if (field == null) return null;
  return record[field] as String?;
}
