import 'package:image_picker/image_picker.dart';

import 'package:egranja_flutter/core/network/api_client.dart';

/// Contextos de mídia aceitos pelo backend (a quem a mídia pertence no lote).
abstract final class MidiaContexto {
  static const chat = 'chat';
  static const mortalidade = 'mortalidade';
  static const checklist = 'checklist';
  static const iaCampo = 'ia_campo';
}

/// Mídia gravada no storage do backend. [INT-001]
///
/// [url] é pré-assinada e expira (15 min): para exibir depois, peça de novo
/// (`GET /midias/{id}`) ou recarregue a lista. Guarde o [id], nunca a URL.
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

  /// Envia [bytes] ligados ao lote [loteId]. O tipo real é detectado pelo
  /// conteúdo no servidor; [contentType] só desempata áudio (m4a/webm).
  Future<MidiaUploada> enviarBytes({
    required List<int> bytes,
    required String contentType,
    required String fileName,
    required String loteId,
    String contexto = MidiaContexto.chat,
  }) async {
    final response = await _apiClient.apiUploadBytes(
      bytes,
      contentType,
      fileName,
      fields: {'lote_id': loteId, 'contexto': contexto},
    );
    return MidiaUploada.fromJson(response.data);
  }

  /// Envia um [XFile] (foto do image_picker ou áudio do record, inclusive
  /// blob URL na web).
  Future<MidiaUploada> enviarXFile(
    XFile file, {
    required String loteId,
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
      contexto: contexto,
    );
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
