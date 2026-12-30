import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';

/// Ficha do lote, página 3 (Onda B2): registros do aparelho (água, ambiência,
/// ações por equipamento, produtos químicos) e o que só o servidor tem
/// (IoT do ambiente, intervalo entre lotes, observações do parceiro).

typedef _Rows = List<Map<String, dynamic>>;

Stream<_Rows> _watchLote(Ref ref, String entity, String loteId, {String campo = 'data'}) =>
    ref.watch(syncedRecordsProvider).watch(entity, parentId: loteId).map((l) => sortByDateDesc(l, field: campo));

/// Registros de água do lote (litros e leituras do hidrômetro).
final registrosAguaProvider = StreamProvider.autoDispose.family<_Rows, String>(
    (ref, loteId) => _watchLote(ref, SyncEntity.consumoAgua, loteId));

/// Mínimas e máximas diárias registradas à mão (entidade `ambiencia`).
final registrosAmbienciaProvider = StreamProvider.autoDispose.family<_Rows, String>(
    (ref, loteId) => _watchLote(ref, SyncEntity.ambiencia, loteId));

/// Ações por equipamento (X da grade, D124).
final acoesAmbienteProvider = StreamProvider.autoDispose.family<_Rows, String>(
    (ref, loteId) => _watchLote(ref, SyncEntity.acaoAmbiente, loteId));

/// Produtos químicos do lote (D122).
final produtosQuimicosProvider = StreamProvider.autoDispose.family<_Rows, String>(
    (ref, loteId) => _watchLote(ref, SyncEntity.produtoQuimico, loteId));

/// Horário fixo de leitura do hidrômetro do galpão (D119), do registro
/// local do galpão ("07:30:00" ou nulo).
final horaLeituraGalpaoProvider = StreamProvider.autoDispose.family<String?, String>((ref, galpaoId) {
  return ref.watch(syncedRecordsProvider).watch(SyncEntity.galpao).map((rows) {
    for (final g in rows) {
      if (g['id'] == galpaoId) return g['hora_leitura_agua'] as String?;
    }
    return null;
  });
});

/// Grava e exclui os registros da página 3 no aparelho (fila de envio).
class FichaB2Repo {
  final SyncedRecords _repo;

  FichaB2Repo(this._repo);

  /// Mínima e máxima do dia (substitui o registro manual do mesmo dia).
  Future<String> registrarAmbiencia({
    required String loteId,
    required String data,
    double? tempMin,
    double? tempMax,
    double? umidMin,
    double? umidMax,
    String? idExistente,
  }) {
    final id = idExistente ?? _repo.newId();
    final payload = <String, dynamic>{
      'lote_id': loteId,
      'data': data,
      'temperatura_min': tempMin,
      'temperatura_max': tempMax,
      'umidade_min': umidMin,
      'umidade_max': umidMax,
    };
    return _repo.save(
      entity: SyncEntity.ambiencia,
      id: id,
      payload: payload,
      record: {...payload, 'id': id, 'origem': 'manual', 'created_at': nowIsoUtc()},
    );
  }

  /// Marca ou desmarca o equipamento no dia. [existentes] são os ids das
  /// ações já gravadas no dia para o equipamento (duplicatas de dois
  /// aparelhos são todas removidas ao desmarcar).
  Future<void> alternarAcao({
    required String loteId,
    required String data,
    required String equipamento,
    required List<String> existentes,
    String? motivo,
  }) async {
    if (existentes.isNotEmpty) {
      for (final id in existentes) {
        await _repo.delete(SyncEntity.acaoAmbiente, id);
      }
      return;
    }
    final id = _repo.newId();
    final payload = <String, dynamic>{
      'lote_id': loteId,
      'data': data,
      'equipamento': equipamento,
      'motivo': ?motivo,
    };
    await _repo.save(
      entity: SyncEntity.acaoAmbiente,
      id: id,
      payload: payload,
      record: {...payload, 'id': id, 'created_at': nowIsoUtc()},
    );
  }

  Future<String> registrarProdutoQuimico({
    required String loteId,
    required String data,
    required String produto,
    required String finalidade,
    double? quantidade,
    String? unidade,
    String? partida,
    String? diluicao,
    String? responsavel,
    String? observacao,
  }) {
    String? t(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
    final id = _repo.newId();
    final payload = <String, dynamic>{
      'lote_id': loteId,
      'data': data,
      'produto': produto.trim(),
      'finalidade': finalidade,
      'quantidade': ?quantidade,
      'unidade': ?(quantidade == null ? null : t(unidade)),
      'partida': ?t(partida),
      'diluicao': ?t(diluicao),
      'responsavel': ?t(responsavel),
      'observacao': ?t(observacao),
    };
    return _repo.save(
      entity: SyncEntity.produtoQuimico,
      id: id,
      payload: payload,
      record: {...payload, 'id': id, 'created_at': nowIsoUtc()},
    );
  }

  Future<void> excluir(String entity, String id) => _repo.delete(entity, id);
}

final fichaB2RepoProvider = Provider<FichaB2Repo>((ref) => FichaB2Repo(ref.watch(syncedRecordsProvider)));

/// Rotas online da página 3.
class FichaB2Api {
  final ApiClient _api;

  FichaB2Api(this._api);

  /// IoT por dia de vida, de GET /lotes/:id/ambiente (`iot_temp`/`iot_umid`).
  Future<Map<int, IotDia>> iotAmbiente(String loteId) async {
    final r = await _api.apiGet<Map<String, dynamic>>('/lotes/$loteId/ambiente',
        fromJson: (j) => j as Map<String, dynamic>);
    final out = <int, IotDia>{};
    for (final d in (r.data['dias'] as List<dynamic>? ?? const [])) {
      final m = d as Map<String, dynamic>;
      final t = (m['iot_temp'] as List<dynamic>?)?.cast<num>();
      final u = (m['iot_umid'] as List<dynamic>?)?.cast<num>();
      if (t == null && u == null) continue;
      out[(m['dia'] as num).toInt()] = (
        tempMin: t?[0].toDouble(),
        tempMax: t?[1].toDouble(),
        umidMin: u?[0].toDouble(),
        umidMax: u?[1].toDouble(),
      );
    }
    return out;
  }

  Future<IntervaloLotes> intervalo(String loteId) async {
    final r = await _api.apiGet<IntervaloLotes>('/lotes/$loteId/intervalo',
        fromJson: (j) => IntervaloLotes.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  /// PATCH /lotes/:id/ficha com as observações do parceiro (vazio limpa).
  Future<void> salvarObservacoes(String loteId, String texto) async {
    await _api.apiPatch<Object?>('/lotes/$loteId/ficha',
        data: {'observacoes_parceiro': texto.trim()}, fromJson: (j) => j);
  }

  /// PATCH /galpoes/:id/agua/hora-leitura ("HH:MM" ou vazio).
  Future<void> salvarHoraLeitura(String galpaoId, String hora) async {
    await _api.apiPatch<Object?>('/galpoes/$galpaoId/agua/hora-leitura', data: {'hora': hora}, fromJson: (j) => j);
  }
}

final fichaB2ApiProvider = Provider<FichaB2Api>((ref) => FichaB2Api(ref.watch(apiClientProvider)));

/// IoT do ambiente (só com sinal; sem sinal o gráfico usa só o manual).
final iotAmbienteProvider = FutureProvider.autoDispose.family<Map<int, IotDia>, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(fichaB2ApiProvider).iotAmbiente(loteId);
});

final intervaloLotesProvider = FutureProvider.autoDispose.family<IntervaloLotes, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(fichaB2ApiProvider).intervalo(loteId);
});
