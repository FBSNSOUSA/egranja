import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';

/// Arquivo baixado do backend (PDF ou CSV).
class ArquivoRelatorio {
  final Uint8List bytes;
  final String nome;
  final String mimeType;

  const ArquivoRelatorio({required this.bytes, required this.nome, required this.mimeType});

  /// Assinatura de PDF valido (REQ-004: o backend gera PDF de verdade).
  bool get pareceSerPdf =>
      bytes.length > 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46;
}

/// Compartilha um arquivo (WhatsApp, e-mail, salvar...). Na web, o
/// share_plus usa a Web Share API ou baixa o arquivo.
typedef CompartilharArquivo = Future<void> Function(ArquivoRelatorio arquivo, {String? texto});

Future<void> compartilharComSharePlus(ArquivoRelatorio a, {String? texto}) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(a.bytes, mimeType: a.mimeType, name: a.nome)],
    fileNameOverrides: [a.nome],
    text: texto,
    subject: texto,
  ));
}

/// Baixa relatorios em PDF/CSV e os compartilha (REQ-004).
class RelatorioArquivoService {
  final ApiClient _api;
  final CompartilharArquivo _compartilhar;

  RelatorioArquivoService(this._api, {CompartilharArquivo? compartilhar})
      : _compartilhar = compartilhar ?? compartilharComSharePlus;

  Future<ArquivoRelatorio> _baixar(String path, Map<String, dynamic>? query, String nome, String mime) async {
    try {
      final resp = await _api.dio.get<List<int>>(
        path,
        queryParameters: query,
        options: Options(responseType: ResponseType.bytes),
      );
      final data = resp.data;
      if (data == null || data.isEmpty) {
        throw const ServerException(code: 'ARQUIVO_VAZIO', message: 'O servidor devolveu um arquivo vazio.');
      }
      return ArquivoRelatorio(bytes: Uint8List.fromList(data), nome: nome, mimeType: mime);
    } on DioException catch (e) {
      final erro = e.error;
      if (erro is AuthException) throw erro;
      if (erro is NetworkException || e.response == null) throw const NetworkException();
      throw ServerException(
        code: 'HTTP_${e.response?.statusCode}',
        statusCode: e.response?.statusCode,
        message: 'Erro ao baixar o relatório.',
      );
    }
  }

  /// PDF do relatorio de fechamento do lote.
  Future<ArquivoRelatorio> baixarFechamentoPdf(String loteId) => _baixar(
        '/lotes/$loteId/relatorio/fechamento',
        {'format': 'pdf'},
        'fechamento_${loteId.substring(0, loteId.length < 8 ? loteId.length : 8)}.pdf',
        'application/pdf',
      );

  /// PDF "Ficha do lote" de 4 páginas, espelho da ficha da integradora (D134).
  Future<ArquivoRelatorio> baixarFichaPdf(String loteId) => _baixar(
        '/lotes/$loteId/ficha.pdf',
        null,
        'ficha-lote-${loteId.substring(0, loteId.length < 8 ? loteId.length : 8)}.pdf',
        'application/pdf',
      );

  /// PDF da GTA emitida (endpoint do P2-E).
  Future<ArquivoRelatorio> baixarGtaPdf(String loteId, String gtaId) => _baixar(
        '/lotes/$loteId/gta/$gtaId/pdf',
        null,
        'gta_${gtaId.substring(0, gtaId.length < 8 ? gtaId.length : 8)}.pdf',
        'application/pdf',
      );

  /// CSV com os dados brutos do lote.
  Future<ArquivoRelatorio> baixarCsv(String loteId) => _baixar(
        '/lotes/$loteId/exportar/csv',
        null,
        'lote_${loteId.substring(0, loteId.length < 8 ? loteId.length : 8)}.csv',
        'text/csv',
      );

  /// CSV da grade semanal de mortalidade da ficha (D111).
  Future<ArquivoRelatorio> baixarMortalidadeSemanalCsv(String loteId) => _baixar(
        '/lotes/$loteId/relatorio/mortalidade-semanal',
        {'formato': 'csv'},
        'ficha_mortalidade_${loteId.substring(0, loteId.length < 8 ? loteId.length : 8)}.csv',
        'text/csv',
      );

  Future<void> compartilhar(ArquivoRelatorio arquivo, {String? texto}) => _compartilhar(arquivo, texto: texto);
}

final relatorioArquivoServiceProvider = Provider.autoDispose<RelatorioArquivoService>(
  (ref) => RelatorioArquivoService(ref.watch(apiClientProvider)),
);
