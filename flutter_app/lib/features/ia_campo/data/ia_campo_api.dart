import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';

import '../domain/ia_campo_models.dart';

/// Acesso à API da IA de campo (`/lotes/{id}/ia-campo/*`, `/granjas/{id}/ia-campo/config`).
class IACampoApi {
  final ApiClient _api;
  final MediaUploadHelper _midias;

  IACampoApi(this._api, this._midias);

  Future<ResumoIACampo> resumo(String loteId) async {
    final r = await _api.apiGet<ResumoIACampo>('/lotes/$loteId/ia-campo',
        fromJson: (j) => ResumoIACampo.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  Future<ConfigIACampo> config(String granjaId) async {
    final r = await _api.apiGet<ConfigIACampo>('/granjas/$granjaId/ia-campo/config',
        fromJson: (j) => ConfigIACampo.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  Future<ConfigIACampo> salvarConfig(String granjaId, ConfigIACampo c) async {
    final r = await _api.apiPut<ConfigIACampo>('/granjas/$granjaId/ia-campo/config',
        data: c.toJson(), fromJson: (j) => ConfigIACampo.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  Future<List<CapturaIA>> capturas(String loteId, {String? tipo}) async {
    final r = await _api.apiGet<List<CapturaIA>>('/lotes/$loteId/ia-campo/capturas',
        queryParams: {'tipo': ?tipo},
        fromJson: (j) => ((j as List<dynamic>?) ?? const [])
            .map((e) => CapturaIA.fromJson(e as Map<String, dynamic>))
            .toList());
    return r.data;
  }

  /// Envia o arquivo (contexto ia_campo) e registra a captura. [id] é o UUID
  /// gerado no aparelho (idempotente).
  Future<CapturaIA> enviarCaptura({
    required String loteId,
    required String id,
    required String tipo,
    required List<int> bytes,
    required String contentType,
    required String fileName,
    String? regiao,
    double? escoreManual,
    Map<String, dynamic>? metadados,
  }) async {
    final midia = await _midias.enviarBytes(
      bytes: bytes,
      contentType: contentType,
      fileName: fileName,
      loteId: loteId,
      contexto: MidiaContexto.iaCampo,
    );
    final r = await _api.apiPost<CapturaIA>('/lotes/$loteId/ia-campo/capturas',
        data: {
          'id': id,
          'midia_id': midia.id,
          'tipo': tipo,
          'regiao': ?regiao,
          'escore_manual': ?escoreManual,
          'capturado_em': DateTime.now().toUtc().toIso8601String(),
          'metadados': ?metadados,
        },
        fromJson: (j) => CapturaIA.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  /// Fila de rotulagem (técnico/veterinário). Devolve o papel e os itens.
  Future<({String papel, List<CapturaIA> itens})> filaRotulagem(String loteId, {String? tipo}) async {
    final r = await _api.apiGet<Map<String, dynamic>>('/lotes/$loteId/ia-campo/rotulagem',
        queryParams: {'tipo': ?tipo}, fromJson: (j) => j as Map<String, dynamic>);
    return (
      papel: r.data['papel'] as String? ?? '',
      itens: ((r.data['itens'] as List<dynamic>?) ?? const [])
          .map((e) => CapturaIA.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<CapturaIA> rotular(String loteId, String capturaId, {required bool confirmado, double? valor}) async {
    final r = await _api.apiPost<CapturaIA>('/lotes/$loteId/ia-campo/capturas/$capturaId/rotulos',
        data: {'confirmado': confirmado, 'valor': ?valor},
        fromJson: (j) => CapturaIA.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  Future<void> feedbackAlerta(String loteId, String alertaId, String estado) async {
    await _api.apiPatch<dynamic>('/lotes/$loteId/ia-campo/alertas/$alertaId',
        data: {'estado': estado}, fromJson: (j) => j);
  }
}
