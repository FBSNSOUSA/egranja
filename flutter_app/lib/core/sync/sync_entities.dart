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
  // P3-D (operacional)
  static const medicaoCloro = 'medicao_cloro';
  static const higienizacaoCaixa = 'higienizacao_caixa';
  static const pontoPraga = 'ponto_praga';
  static const inspecaoPraga = 'inspecao_praga';
  static const tarefa = 'tarefa';
  static const romaneio = 'romaneio';
  // Onda A (alojamento integrado)
  static const loteOrigem = 'lote_origem';
  static const loteRecebimento = 'lote_recebimento';
  static const vacinacao = 'vacinacao';
  static const gta = 'gta';
  // Onda B1 (ficha do lote, página 2)
  static const retiradaAves = 'retirada_aves';
  // Onda B2 (ficha do lote, página 3)
  static const medicamento = 'medicamento';
  static const produtoQuimico = 'produto_quimico';
  static const acaoAmbiente = 'acao_ambiente';
  // Onda C1 (assistência técnica)
  static const visitaTecnica = 'visita_tecnica';
  static const orientacaoTecnica = 'orientacao_tecnica';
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
  SyncEntity.medicaoCloro: 'galpao_id',
  SyncEntity.higienizacaoCaixa: 'galpao_id',
  SyncEntity.pontoPraga: 'galpao_id',
  SyncEntity.inspecaoPraga: 'galpao_id',
  SyncEntity.tarefa: 'granja_id',
  SyncEntity.romaneio: 'lote_id',
  SyncEntity.loteOrigem: 'lote_id',
  SyncEntity.loteRecebimento: 'lote_id',
  SyncEntity.vacinacao: 'lote_id',
  SyncEntity.gta: 'lote_id',
  SyncEntity.retiradaAves: 'lote_id',
  SyncEntity.medicamento: 'lote_id',
  SyncEntity.produtoQuimico: 'lote_id',
  SyncEntity.acaoAmbiente: 'lote_id',
  SyncEntity.visitaTecnica: 'lote_id',
  SyncEntity.orientacaoTecnica: 'lote_id',
};

/// Entidades filhas de galpão (apagadas junto quando o galpão sai do escopo).
Iterable<String> get kEntidadesDeGalpao => kSyncParentField.entries
    .where((e) => e.value == 'galpao_id' && e.key != SyncEntity.lote)
    .map((e) => e.key);

/// Entidades filhas direto de granja, além do galpão (ex.: tarefa).
Iterable<String> get kEntidadesDeGranja => kSyncParentField.entries
    .where((e) => e.value == 'granja_id' && e.key != SyncEntity.galpao)
    .map((e) => e.key);

/// Entidades filhas de lote (apagadas junto quando o lote sai do escopo).
Iterable<String> get kEntidadesDeLote =>
    kSyncParentField.entries.where((e) => e.value == 'lote_id').map((e) => e.key);

/// Id do pai lido do registro.
String? syncParentIdOf(String entity, Map<String, dynamic> record) {
  final field = kSyncParentField[entity];
  if (field == null) return null;
  return record[field] as String?;
}
