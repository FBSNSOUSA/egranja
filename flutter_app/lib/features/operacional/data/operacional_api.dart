import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';

typedef Json = Map<String, dynamic>;

/// Cliente das rotas REST do P3-D (financeiro e consultas que não passam pelo
/// sync). Tudo que é registro de campo (cloro, caixa d'água, pragas, tarefas e
/// romaneio) grava pelo Drift + sync, não por aqui.
class OperacionalApi {
  final ApiClient _api;

  OperacionalApi(this._api);

  static Json _map(dynamic j) => (j as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  static List<Json> _list(dynamic j) =>
      ((j as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
  static Json _vazio(dynamic _) => <String, dynamic>{};

  // ── Água ──
  Future<Json> resumoAgua(String galpaoId) async =>
      (await _api.apiGet<Json>('/galpoes/$galpaoId/agua/resumo', fromJson: _map)).data;

  // ── Pragas ──
  Future<Json> resumoPragas(String galpaoId) async =>
      (await _api.apiGet<Json>('/galpoes/$galpaoId/pragas/resumo', fromJson: _map)).data;

  // ── Simulador ──
  Future<Json> simular(String loteId, Json premissas) async =>
      (await _api.apiPost<Json>('/lotes/$loteId/simulacao', data: premissas, fromJson: _map)).data;

  Future<Json> salvarSimulacao(String loteId, Json premissas) async =>
      (await _api.apiPost<Json>('/lotes/$loteId/simulacoes', data: premissas, fromJson: _map)).data;

  Future<List<Json>> simulacoes(String loteId) async =>
      (await _api.apiGet<List<Json>>('/lotes/$loteId/simulacoes', fromJson: _list)).data;

  // ── Linha do tempo ──
  Future<List<Json>> linhaDoTempo(String loteId, {int page = 1, String? tipo}) async =>
      (await _api.apiGet<List<Json>>('/lotes/$loteId/linha-do-tempo',
              queryParams: {'page': page, 'page_size': 30, 'tipo': ?tipo}, fromJson: _list))
          .data;

  // ── Caixa ──
  Future<List<Json>> caixa(String granjaId, {String? mes}) async =>
      (await _api.apiGet<List<Json>>('/granjas/$granjaId/caixa',
              queryParams: {'page_size': 200, 'mes': ?mes}, fromJson: _list))
          .data;

  Future<Json> resumoCaixa(String granjaId, String mes) async =>
      (await _api.apiGet<Json>('/granjas/$granjaId/caixa/resumo', queryParams: {'mes': mes}, fromJson: _map)).data;

  Future<Json> criarCaixa(String granjaId, Json corpo) async =>
      (await _api.apiPost<Json>('/granjas/$granjaId/caixa', data: corpo, fromJson: _map)).data;

  Future<void> excluirCaixa(String id) async {
    await _api.apiDelete<Json>('/caixa/$id', fromJson: _vazio);
  }

  Future<Json> anexarCaixa(String id, String midiaId) async =>
      (await _api.apiPost<Json>('/caixa/$id/anexo', data: {'midia_id': midiaId}, fromJson: _map)).data;

  // ── NF-e ──
  Future<Json> importarXml(String granjaId, String xml) async =>
      (await _api.apiPost<Json>('/granjas/$granjaId/notas/importar-xml', data: {'xml': xml}, fromJson: _map)).data;

  Future<Json> notaPorChave(String granjaId, String chave) async =>
      (await _api.apiPost<Json>('/granjas/$granjaId/notas/por-chave', data: {'chave': chave}, fromJson: _map)).data;

  Future<List<Json>> notas(String granjaId) async =>
      (await _api.apiGet<List<Json>>('/granjas/$granjaId/notas', queryParams: {'page_size': 100}, fromJson: _list))
          .data;

  Future<Json> confirmarNota(String id, Json corpo) async =>
      (await _api.apiPost<Json>('/notas/$id/confirmar', data: corpo, fromJson: _map)).data;

  // ── Romaneio ──
  Future<Json> resumoRomaneios(String loteId) async =>
      (await _api.apiGet<Json>('/lotes/$loteId/romaneios/resumo', fromJson: _map)).data;

  // ── Equipe (colaboradores) ──
  Future<List<Json>> colaboradores(String granjaId) async =>
      (await _api.apiGet<List<Json>>('/granjas/$granjaId/colaboradores', fromJson: _list)).data;

  Future<Json> adicionarColaborador(String granjaId, String usuarioId, String permissao) async =>
      (await _api.apiPost<Json>('/granjas/$granjaId/colaboradores',
              data: {'usuario_id': usuarioId, 'permissao': permissao}, fromJson: _map))
          .data;

  Future<void> removerColaborador(String granjaId, String usuarioId) async {
    await _api.apiDelete<Json>('/granjas/$granjaId/colaboradores/$usuarioId', fromJson: _vazio);
  }

  // ── Ciclo do galpão (I1) ──
  Future<Json> ciclo(String galpaoId) async =>
      (await _api.apiGet<Json>('/galpoes/$galpaoId/ciclo', fromJson: _map)).data;

  Future<Json> registrarEtapa(String galpaoId, Json corpo) async =>
      (await _api.apiPost<Json>('/galpoes/$galpaoId/ciclo/etapas', data: corpo, fromJson: _map)).data;

  Future<void> configurarVazio(String granjaId, int dias) async {
    await _api.apiPatch<Json>('/granjas/$granjaId/vazio-sanitario', data: {'dias': dias}, fromJson: _map);
  }

  // ── Registro por voz (I3) ──
  /// Envia o áudio e recebe a proposta de registros, sem gravar nada.
  ///
  /// Manda o áudio (campo `audio`) ou, sem áudio, o texto da fala (`texto`).
  Future<Json> propostaPorVoz(String loteId, {Uint8List? bytes, String contentType = 'audio/mp4', String nome = 'voz.m4a', String? texto}) async {
    try {
      final r = await _api.dio.post<dynamic>(
        '/lotes/$loteId/voz/propostas',
        data: FormData.fromMap({
          if (bytes != null) 'audio': MultipartFile.fromBytes(bytes, filename: nome, contentType: DioMediaType.parse(contentType)),
          if (bytes == null && texto != null) 'texto': texto,
        }),
        options: Options(contentType: 'multipart/form-data', sendTimeout: const Duration(seconds: 60), receiveTimeout: const Duration(seconds: 60)),
      );
      final body = r.data;
      return _map(body is Map ? body['data'] : null);
    } on DioException catch (e) {
      final erro = e.error;
      if (erro is AuthException) throw erro;
      final corpo = e.response?.data;
      if (corpo is Map && corpo['error'] is Map) {
        final err = (corpo['error'] as Map).cast<String, dynamic>();
        throw ServerException(
          code: '${err['code'] ?? 'SERVER_ERROR'}',
          message: '${err['message'] ?? 'Não foi possível processar o áudio.'}',
          statusCode: e.response?.statusCode,
          details: ((err['details'] as Map?) ?? const {}).cast<String, dynamic>(),
        );
      }
      if (e.response == null) throw const NetworkException();
      throw const ServerException(message: 'Não foi possível processar o áudio.');
    }
  }

  // ── Foto de anotação (D101) ──

  /// Envia a foto de uma anotação ou ficha e devolve a leitura da IA. Não
  /// grava registros: a foto fica como mídia pendente até [confirmarMidia].
  Future<Json> lerFotoAnotacao(String loteId,
      {required Uint8List bytes,
      String contentType = 'image/jpeg',
      String nome = 'anotacao.jpg',
      String? data,
      String? tipoEsperado}) async {
    try {
      final r = await _api.dio.post<dynamic>(
        '/lotes/$loteId/foto-anotacao/propostas',
        data: FormData.fromMap({
          'imagem': MultipartFile.fromBytes(bytes, filename: nome, contentType: DioMediaType.parse(contentType)),
          'data': ?data,
          // D144: o formulário pede só o tipo dele (pesagem, mortalidade ou ração).
          'tipo_esperado': ?tipoEsperado,
        }),
        options: Options(contentType: 'multipart/form-data', sendTimeout: const Duration(seconds: 90), receiveTimeout: const Duration(seconds: 90)),
      );
      final body = r.data;
      return _map(body is Map ? body['data'] : null);
    } on DioException catch (e) {
      throw _erroDio(e, 'Não foi possível ler a foto.');
    }
  }

  /// Ativa a mídia pendente (a foto vira evidência do lote).
  Future<void> confirmarMidia(String midiaId) async {
    try {
      await _api.dio.post<dynamic>('/midias/$midiaId/confirmar');
    } on DioException catch (e) {
      throw _erroDio(e, 'Não foi possível guardar a foto.');
    }
  }

  static Object _erroDio(DioException e, String padrao) {
    final erro = e.error;
    if (erro is AuthException) return erro;
    final corpo = e.response?.data;
    if (corpo is Map && corpo['error'] is Map) {
      final err = (corpo['error'] as Map).cast<String, dynamic>();
      return ServerException(
        code: '${err['code'] ?? 'SERVER_ERROR'}',
        message: '${err['message'] ?? padrao}',
        statusCode: e.response?.statusCode,
        details: ((err['details'] as Map?) ?? const {}).cast<String, dynamic>(),
      );
    }
    if (e.response == null) return const NetworkException();
    return ServerException(message: padrao, statusCode: e.response?.statusCode);
  }

  // ── Terminal (L7): administração ──
  Future<List<Json>> operadoresComPin(String granjaId) async =>
      (await _api.apiGet<List<Json>>('/granjas/$granjaId/operadores', fromJson: _list)).data;

  Future<void> definirPin(String granjaId, String usuarioId, String pin) async {
    await _api.apiPut<Json>('/granjas/$granjaId/operadores/$usuarioId/pin', data: {'pin': pin}, fromJson: _map);
  }

  Future<void> removerPin(String granjaId, String usuarioId) async {
    await _api.apiDelete<Json>('/granjas/$granjaId/operadores/$usuarioId/pin', fromJson: _vazio);
  }

  Future<List<Json>> terminais(String galpaoId) async =>
      (await _api.apiGet<List<Json>>('/galpoes/$galpaoId/terminais', fromJson: _list)).data;

  /// A resposta traz a `chave` uma única vez.
  Future<Json> criarTerminal(String galpaoId, String nome) async =>
      (await _api.apiPost<Json>('/galpoes/$galpaoId/terminais', data: {'nome': nome}, fromJson: _map)).data;

  Future<void> revogarTerminal(String id) async {
    await _api.apiDelete<Json>('/terminais/$id', fromJson: _vazio);
  }

  // ── Arquivos ──
  Future<Uint8List> baixarPdf(String path) async {
    try {
      final r = await _api.dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes));
      final d = r.data;
      if (d == null || d.isEmpty) {
        throw const ServerException(code: 'ARQUIVO_VAZIO', message: 'O servidor devolveu um arquivo vazio.');
      }
      return Uint8List.fromList(d);
    } on DioException catch (e) {
      final erro = e.error;
      if (erro is AuthException) throw erro;
      if (erro is NetworkException || e.response == null) throw const NetworkException();
      throw const ServerException(code: 'ARQUIVO_INDISPONIVEL', message: 'Não foi possível gerar o arquivo.');
    }
  }
}

/// Mensagem pt-BR de um erro de API para o usuário.
String mensagemErro(Object e) {
  if (e is ServerException) return e.message;
  if (e is NetworkException) return e.message;
  return 'Erro inesperado. Tente novamente.';
}
