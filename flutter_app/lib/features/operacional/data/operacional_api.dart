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
