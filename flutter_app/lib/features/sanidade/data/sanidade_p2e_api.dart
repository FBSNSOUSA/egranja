import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';

import '../domain/entities/sanidade_models.dart';

/// A emissao da GTA foi bloqueada porque ha medicamento em carencia na data
/// de abate (409 `LOTE_EM_CARENCIA`, D26). Reenviar com justificativa libera.
class LoteEmCarenciaException implements Exception {
  final List<MedicamentoCarencia> medicamentos;

  const LoteEmCarenciaException(this.medicamentos);

  @override
  String toString() => 'LoteEmCarenciaException(${medicamentos.length})';
}

/// Endpoints de sanidade do P2-E: GTA, biosseguridade e vacinas programadas.
class SanidadeP2eApi {
  final ApiClient _api;

  SanidadeP2eApi(this._api);

  // ── Causas de mortalidade (D25) ───────────────────────────────────────

  /// Lista unica de causas, na ordem do servidor.
  Future<List<CausaMortalidade>> fetchCausasMortalidade() async {
    final r = await _api.apiGet<List<CausaMortalidade>>(
      '/causas-mortalidade',
      fromJson: (j) => ((j as List<dynamic>?) ?? const [])
          .map((e) => CausaMortalidade.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return r.data;
  }

  // ── GTA ───────────────────────────────────────────────────────────────

  Future<GtaResumo> fetchGta(String loteId) async {
    final r = await _api.apiGet<GtaResumo>(
      '/lotes/$loteId/gta',
      fromJson: (j) => GtaResumo.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  /// Registra a GTA (entrada ou saída, D106). Na saída, lança
  /// [LoteEmCarenciaException] se o servidor bloquear por carência.
  Future<Gta> registrarGta(String loteId, Map<String, dynamic> corpo) async {
    try {
      final r = await _api.apiPost<Gta>(
        '/lotes/$loteId/gta',
        data: corpo,
        fromJson: (j) => Gta.fromJson(j as Map<String, dynamic>),
      );
      return r.data;
    } on ServerException catch (e) {
      if (e.code == 'LOTE_EM_CARENCIA') {
        final lista = (e.details['medicamentos'] as List<dynamic>?) ?? const [];
        throw LoteEmCarenciaException(lista
            .map((m) => MedicamentoCarencia.fromJson(m as Map<String, dynamic>))
            .toList());
      }
      rethrow;
    }
  }

  // ── Biosseguridade ────────────────────────────────────────────────────

  Future<List<ItemBiosseguranca>> fetchItensBiosseguranca() async {
    final r = await _api.apiGet<List<ItemBiosseguranca>>(
      '/biosseguranca/itens',
      fromJson: (j) => ((j as List<dynamic>?) ?? const [])
          .map((e) => ItemBiosseguranca.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return r.data;
  }

  Future<List<ChecklistBiosseguranca>> fetchBiosseguranca(String granjaId) async {
    final r = await _api.apiGet<List<ChecklistBiosseguranca>>(
      '/granjas/$granjaId/biosseguranca',
      queryParams: {'page': 1, 'page_size': 20},
      fromJson: (j) => ((j as List<dynamic>?) ?? const [])
          .map((e) => ChecklistBiosseguranca.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return r.data;
  }

  /// Registra o checklist. [respostas] mapeia codigo do item -> conforme;
  /// [fotos], codigo -> midia_ids (midias contexto biosseguranca da granja).
  Future<ChecklistBiosseguranca> registrarBiosseguranca(
    String granjaId, {
    required String data,
    required Map<String, bool> respostas,
    Map<String, List<String>> fotos = const {},
  }) async {
    final r = await _api.apiPost<ChecklistBiosseguranca>(
      '/granjas/$granjaId/biosseguranca',
      data: {
        'data': data,
        'itens': [
          for (final e in respostas.entries)
            {
              'codigo': e.key,
              'conforme': e.value,
              if ((fotos[e.key] ?? const []).isNotEmpty) 'midia_ids': fotos[e.key],
            },
        ],
      },
      fromJson: (j) => ChecklistBiosseguranca.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  // ── Vacinas programadas ───────────────────────────────────────────────

  Future<List<VacinaProgramada>> fetchProgramadas(String loteId) async {
    final r = await _api.apiGet<List<VacinaProgramada>>(
      '/lotes/$loteId/vacinas-programadas',
      fromJson: (j) => ((j as List<dynamic>?) ?? const [])
          .map((e) => VacinaProgramada.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return r.data;
  }

  Future<void> programar(String loteId, String vacina, String dataPrevista) async {
    await _api.apiPost<dynamic>(
      '/lotes/$loteId/vacinas-programadas',
      data: {'vacina': vacina, 'data_prevista': dataPrevista},
      fromJson: (j) => j,
    );
  }

  Future<void> cancelar(String loteId, String id) async {
    await _api.apiPatch<dynamic>(
      '/lotes/$loteId/vacinas-programadas/$id/cancelar',
      fromJson: (j) => j,
    );
  }
}
