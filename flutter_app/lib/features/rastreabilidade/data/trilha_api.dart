import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';

import '../domain/trilha_models.dart';

/// Acesso aos endpoints da trilha de auditoria do lote.
class TrilhaApi {
  final ApiClient _api;

  TrilhaApi(this._api);

  Future<TrilhaCadeia> fetchCadeia(String loteId) async {
    final r = await _api.apiGet<TrilhaCadeia>(
      '/lotes/$loteId/rastreabilidade/completa',
      fromJson: (j) => TrilhaCadeia.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  /// Pede ao servidor que recalcule o SHA-256 de todos os elos.
  Future<TrilhaVerificacao> verificar(String loteId) async {
    final r = await _api.apiGet<TrilhaVerificacao>(
      '/lotes/$loteId/rastreabilidade/verificar',
      fromJson: (j) => TrilhaVerificacao.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  /// Certificado, ou `null` se o lote ainda nao tem eventos (404).
  Future<CertificadoTrilha?> certificado(String loteId) async {
    try {
      final r = await _api.apiGet<CertificadoTrilha>(
        '/lotes/$loteId/rastreabilidade/certificado',
        fromJson: (j) => CertificadoTrilha.fromJson(j as Map<String, dynamic>),
      );
      return r.data;
    } on ServerException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }
}
