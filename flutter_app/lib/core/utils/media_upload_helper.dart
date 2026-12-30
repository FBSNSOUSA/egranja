import 'package:image_picker/image_picker.dart';

import 'package:egranja_flutter/core/network/api_client.dart';

/// Contextos de mídia aceitos pelo backend (a quem a mídia pertence).
abstract final class MidiaContexto {
  // Do lote (`loteId`).
  static const chat = 'chat';
  static const mortalidade = 'mortalidade';
  static const checklist = 'checklist';
  static const iaCampo = 'ia_campo';
  static const visita = 'visita'; // fotos da visita técnica (D127)
  static const fechamento = 'fechamento'; // papel da ficha assinado (D133)
  // Da granja (`granjaId`).
  static const granja = 'granja';
  static const biosseguranca = 'biosseguranca';
  // Do próprio usuário (sem lote nem granja).
  static const perfil = 'perfil';
}

/// Mídia gravada no storage do backend. [INT-001]
///
/// [url] é pré-assinada e expira (15 min): para exibir depois, peça de novo
/// (`GET /midias/{id}`, [MediaUploadHelper.buscarUrl]). Guarde o [id], nunca
/// a URL.
class MidiaUploada {
  final String id;
  final String url;
  final String contentType;
  final int tamanho;

  const MidiaUploada({
    required this.id,
    required this.url,
    required this.contentType,
    required this.tamanho,
  });

  factory MidiaUploada.fromJson(Map<String, dynamic> json) => MidiaUploada(
        id: json['id'] as String,
        url: json['url'] as String? ?? '',
        contentType: json['content_type'] as String? ?? '',
        tamanho: (json['tamanho'] as num?)?.toInt() ?? 0,
      );
}

/// Envia fotos e áudios ao backend por bytes, o que funciona no Android,
/// no iOS e na web (sem `dart:io`). [IA-004]
class MediaUploadHelper {
  final ApiClient _apiClient;

  MediaUploadHelper({required ApiClient apiClient}) : _apiClient = apiClient;

  /// Envia [bytes]. O dono vem do [contexto]: lote ([loteId]) para chat,
  /// mortalidade, checklist e ia_campo; granja ([granjaId]) para granja e
  /// biosseguranca; nenhum para perfil. O tipo real é detectado pelo conteúdo
  /// no servidor; [contentType] só desempata áudio (m4a/webm).
  Future<MidiaUploada> enviarBytes({
    required List<int> bytes,
    required String contentType,
    required String fileName,
    String? loteId,
    String? granjaId,
    String contexto = MidiaContexto.chat,
  }) async {
    final response = await _apiClient.apiUploadBytes(
      bytes,
      contentType,
      fileName,
      fields: {
        'contexto': contexto,
        'lote_id': ?loteId,
        'granja_id': ?granjaId,
      },
    );
    return MidiaUploada.fromJson(response.data);
  }

  /// Envia um [XFile] (foto do image_picker ou áudio do record, inclusive
  /// blob URL na web).
  Future<MidiaUploada> enviarXFile(
    XFile file, {
    String? loteId,
    String? granjaId,
    String contexto = MidiaContexto.chat,
    String? contentType,
  }) async {
    final bytes = await file.readAsBytes();
    final nome = file.name.isNotEmpty ? file.name : 'midia';
    return enviarBytes(
      bytes: bytes,
      contentType: contentType ?? file.mimeType ?? tipoPorNome(nome),
      fileName: nome,
      loteId: loteId,
      granjaId: granjaId,
      contexto: contexto,
    );
  }

  /// URL pré-assinada atual (15 min) da mídia [midiaId].
  Future<String> buscarUrl(String midiaId) async {
    final r = await _apiClient.apiGet<Map<String, dynamic>>(
      '/midias/$midiaId',
      fromJson: (j) => j as Map<String, dynamic>,
    );
    return r.data['url'] as String? ?? '';
  }

  /// Define (ou remove, com `null`) a foto de perfil.
  Future<void> definirFotoPerfil(String? midiaId) async {
    await _apiClient.apiPut<dynamic>('/auth/profile/foto',
        data: {'midia_id': midiaId}, fromJson: (j) => j);
  }

  /// Define (ou remove, com `null`) a foto da granja.
  Future<void> definirFotoGranja(String granjaId, String? midiaId) async {
    await _apiClient.apiPut<dynamic>('/granjas/$granjaId/foto',
        data: {'midia_id': midiaId}, fromJson: (j) => j);
  }

  /// Tipo MIME provável pelo nome do arquivo.
  static String tipoPorNome(String nome) {
    final n = nome.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
    if (n.endsWith('.m4a') || n.endsWith('.mp4') || n.endsWith('.aac')) {
      return 'audio/mp4';
    }
    if (n.endsWith('.ogg') || n.endsWith('.opus')) return 'audio/ogg';
    if (n.endsWith('.webm')) return 'audio/webm';
    if (n.endsWith('.wav')) return 'audio/wav';
    if (n.endsWith('.mp3')) return 'audio/mpeg';
    return 'application/octet-stream';
  }
}
