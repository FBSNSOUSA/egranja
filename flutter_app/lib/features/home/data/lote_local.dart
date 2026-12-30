import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/curva_padrao.dart';

/// Resumo do lote calculado no aparelho a partir dos registros locais
/// (o mesmo que a API devolve em `LoteResponse`), para a Home e o detalhe
/// funcionarem sem rede e com o lote criado offline. [SYNC-007]
///
/// - `galpao_nome`: do galpão local (ou o que veio com o lote);
/// - `mortalidade_total`: soma das mortalidades do lote;
/// - `aves_vivas`: alojadas menos a mortalidade;
/// - `dias_de_vida`: dias desde o alojamento;
/// - `ultimo_peso_medio`: peso médio da pesagem mais recente (`peso_medio_g`
///   no protocolo; `peso_medio` em registros antigos);
/// - `peso_padrao_g`: padrão da linhagem na idade dessa pesagem (curva local).
Future<Map<String, dynamic>> enrichLoteLocal(
  SyncedRecords repo,
  Map<String, dynamic> lote, {
  DateTime? now,
}) async {
  final id = lote['id'] as String;
  final galpaoId = lote['galpao_id'] as String?;
  final galpao = galpaoId == null ? null : await repo.get(SyncEntity.galpao, galpaoId);
  final mortes = await repo.list(SyncEntity.mortalidade, parentId: id);
  final retiradas = await repo.list(SyncEntity.retiradaAves, parentId: id); // consumo próprio (D113)
  final pesagens = sortByDateDesc(await repo.list(SyncEntity.pesagem, parentId: id));

  final ultima = pesagens.isEmpty ? null : pesagens.first;
  final pesoUltima = ((ultima?['peso_medio_g'] ?? ultima?['peso_medio']) as num?)?.toDouble();
  final dataUltima = DateTime.tryParse((ultima?['data'] ?? '').toString());
  final idadeUltima = dataUltima == null ? null : idadeNaData(lote['data_alojamento']?.toString(), dataUltima);
  final padrao = idadeUltima == null
      ? null
      : CurvaPadrao.daLinhagem(lote['linhagem']?.toString())?.pesoNoDia(idadeUltima);

  final mortalidade = mortes.fold<int>(0, (s, m) => s + ((m['quantidade'] as num?)?.toInt() ?? 0));
  final retirado = retiradas.fold<int>(0, (s, m) => s + ((m['quantidade'] as num?)?.toInt() ?? 0));
  final quantidade = (lote['quantidade'] as num?)?.toInt() ?? 0;
  final alojamento = DateTime.tryParse((lote['data_alojamento'] ?? '').toString());
  final hoje = now ?? DateTime.now();
  final dias = alojamento == null
      ? null
      : DateTime(hoje.year, hoje.month, hoje.day)
          .difference(DateTime(alojamento.year, alojamento.month, alojamento.day))
          .inDays;

  return {
    ...lote,
    'galpao_nome': galpao?['nome'] ?? lote['galpao_nome'] ?? '',
    'mortalidade_total': mortalidade,
    'aves_vivas': quantidade - mortalidade - retirado,
    'dias_de_vida': ?dias,
    'ultimo_peso_medio': pesoUltima,
    'peso_padrao_g': pesoUltima == null ? null : padrao,
    'created_at': lote['created_at'] ?? nowIsoUtc(),
    'updated_at': lote['updated_at'] ?? lote['created_at'] ?? nowIsoUtc(),
  };
}
