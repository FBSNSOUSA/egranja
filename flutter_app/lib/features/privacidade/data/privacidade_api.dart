import 'dart:convert';

import 'package:egranja_flutter/core/network/api_client.dart';

import '../domain/privacidade_models.dart';

/// Acesso aos endpoints de privacidade e conta do titular.
class PrivacidadeApi {
  final ApiClient _api;

  PrivacidadeApi(this._api);

  /// Aviso vigente. Publico: funciona antes do login (cadastro).
  Future<AvisoPrivacidade> fetchAviso() async {
    final r = await _api.apiGet<AvisoPrivacidade>(
      '/privacidade/aviso',
      fromJson: (j) => AvisoPrivacidade.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  Future<PrivacidadeStatus> fetchStatus() async {
    final r = await _api.apiGet<PrivacidadeStatus>(
      '/privacidade/status',
      fromJson: (j) => PrivacidadeStatus.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  /// Aceita a [versao] do aviso lida pelo usuario.
  Future<void> aceitar(String versao) async {
    await _api.apiPost<dynamic>(
      '/privacidade/aceite',
      data: {'versao': versao},
      fromJson: (j) => j,
    );
  }

  /// Concede ou revoga um consentimento. Devolve a lista atualizada.
  Future<List<Consentimento>> definirConsentimento(
    String tipo,
    bool concedido,
  ) async {
    final r = await _api.apiPut<List<Consentimento>>(
      '/privacidade/consentimentos/$tipo',
      data: {'concedido': concedido},
      fromJson: (j) => ((j as List<dynamic>?) ?? const [])
          .map((e) => Consentimento.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return r.data;
  }

  /// Exporta os dados do titular (JSON). Devolve o texto formatado e o
  /// mapa decodificado.
  Future<ExportacaoDados> exportar() async {
    final r = await _api.apiGet<Map<String, dynamic>>(
      '/auth/account/export',
      fromJson: (j) => (j as Map<String, dynamic>?) ?? <String, dynamic>{},
    );
    return ExportacaoDados(r.data);
  }

  /// Exclui a conta (anonimizacao), reautenticando com a senha.
  Future<void> excluirConta(String senha) async {
    await _api.apiDeleteWithBody<dynamic>(
      '/auth/account',
      data: {'senha': senha},
      fromJson: (j) => j,
    );
  }
}

/// Resultado da exportacao de dados.
class ExportacaoDados {
  final Map<String, dynamic> dados;

  const ExportacaoDados(this.dados);

  /// JSON indentado, pronto para copiar ou salvar.
  String get json => const JsonEncoder.withIndent('  ').convert(dados);

  /// Quantos registros tem cada colecao (listas) do export.
  Map<String, int> get contagens => {
        for (final e in dados.entries)
          if (e.value is List) e.key: (e.value as List).length,
      };
}
