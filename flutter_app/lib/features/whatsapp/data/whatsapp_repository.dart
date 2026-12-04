import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/features/whatsapp/domain/whatsapp_entities.dart';

/// Acesso aos endpoints de WhatsApp do lote.
class WhatsappRepository {
  final ApiClient _api;

  WhatsappRepository(this._api);

  Map<String, dynamic> _map(dynamic j) => j as Map<String, dynamic>;

  Future<bool> cloudHabilitada() async {
    final r = await _api.apiGet<bool>('/whatsapp/status',
        fromJson: (j) => _map(j)['cloud_api_habilitada'] as bool? ?? false);
    return r.data;
  }

  Future<List<DestinatarioWA>> destinatarios(String loteId) async {
    final r = await _api.apiGet<List<DestinatarioWA>>('/lotes/$loteId/whatsapp_recipients',
        fromJson: (j) => (j as List? ?? const [])
            .map((e) => DestinatarioWA.fromJson(_map(e)))
            .toList());
    return r.data;
  }

  Future<DestinatarioWA> adicionar(String loteId,
      {required String numero, String? nome, bool titular = false}) async {
    final r = await _api.apiPost<DestinatarioWA>('/lotes/$loteId/whatsapp_recipients',
        data: {'numero': numero, if (nome != null && nome.isNotEmpty) 'nome': nome, 'titular': titular},
        fromJson: (j) => DestinatarioWA.fromJson(_map(j)));
    return r.data;
  }

  Future<void> remover(String loteId, String id) async {
    await _api.apiDelete<void>('/lotes/$loteId/whatsapp_recipients/$id', fromJson: (_) {});
  }

  Future<void> convidar(String loteId, String id) async {
    await _api.apiPost<void>('/lotes/$loteId/whatsapp_recipients/$id/convite', fromJson: (_) {});
  }

  Future<MensagemWA> previa(String loteId, String tipo, {String? refId, String? data}) async {
    final r = await _api.apiGet<MensagemWA>('/lotes/$loteId/whatsapp/previa',
        queryParams: {
          'tipo': tipo,
          if (refId != null) 'ref_id': refId,
          if (data != null) 'data': data,
        },
        fromJson: (j) => MensagemWA.fromJson(_map(j)));
    return r.data;
  }

  /// Registra o compartilhamento depois que o WhatsApp foi aberto (WA-001).
  Future<void> registrarCompartilhamento(String loteId,
      {required String recipientId, required String tipo, required String mensagem, String? refId}) async {
    await _api.apiPost<void>('/lotes/$loteId/whatsapp/compartilhamentos',
        data: {
          'recipient_id': recipientId,
          'tipo_envio': tipo,
          'mensagem': mensagem,
          if (refId != null && tipo == 'pesagem') 'pesagem_id': refId,
          if (refId != null && tipo == 'mortalidade') 'mortalidade_id': refId,
        },
        fromJson: (_) {});
  }

  /// Enfileira o envio pela Cloud API (template aprovado).
  Future<void> enviarCloud(String loteId,
      {required String recipientId, required String tipo, String? refId, String? data}) async {
    await _api.apiPost<void>('/lotes/$loteId/whatsapp/envios',
        data: {
          'recipient_id': recipientId,
          'tipo_envio': tipo,
          if (refId != null && tipo == 'pesagem') 'pesagem_id': refId,
          if (refId != null && tipo == 'mortalidade') 'mortalidade_id': refId,
          if (data != null) 'data': data,
        },
        fromJson: (_) {});
  }

  Future<List<HistoricoWA>> historico(String loteId) async {
    final r = await _api.apiGet<List<HistoricoWA>>('/lotes/$loteId/whatsapp/historico',
        queryParams: {'page_size': 50},
        fromJson: (j) => (j as List? ?? const [])
            .map((e) => HistoricoWA.fromJson(_map(e)))
            .toList());
    return r.data;
  }
}
