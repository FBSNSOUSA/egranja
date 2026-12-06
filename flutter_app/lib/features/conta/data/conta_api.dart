import 'package:dio/dio.dart';

import 'package:egranja_flutter/core/network/api_client.dart';

import '../domain/conta_models.dart';

List<T> _lista<T>(Object? j, T Function(Map<String, dynamic>) f) =>
    (j is List ? j : const []).whereType<Map>().map((e) => f(e.cast<String, dynamic>())).toList();

Map<String, dynamic> _mapa(Object? j) => j is Map ? j.cast<String, dynamic>() : <String, dynamic>{};

/// Acesso aos endpoints de contas, cooperados, organizações e cobrança.
///
/// Um único ponto (fácil de trocar por um mock nos testes). As rotas
/// públicas (planos, termo de uso, cadastro e convite) funcionam sem login.
class ContaApi {
  final ApiClient _api;

  ContaApi(this._api);

  // ── Públicas ─────────────────────────────────────────────────────────

  Future<List<Plano>> planosPublicos() async =>
      (await _api.apiGet('/planos', fromJson: (j) => _lista(j, Plano.fromJson))).data;

  Future<TermoUso> termoUso() async =>
      (await _api.apiGet('/termos/uso', fromJson: (j) => TermoUso.fromJson(_mapa(j)))).data;

  /// Cadastro público com escolha de perfil. Devolve a mensagem do servidor.
  Future<String> registrar({
    required String nome,
    required String email,
    required String telefone,
    required String senha,
    required String perfil,
    required String aceitePrivacidadeVersao,
    required String aceiteTermoUsoVersao,
    String? planoId,
  }) async {
    final r = await _api.apiPost<String>(
      '/auth/register',
      data: {
        'nome': nome,
        'email': email,
        'telefone': telefone,
        'senha': senha,
        'perfil': perfil,
        'aceite_privacidade_versao': aceitePrivacidadeVersao,
        'aceite_termo_uso_versao': aceiteTermoUsoVersao,
        'plano_id': ?planoId,
      },
      fromJson: (j) => (_mapa(j)['message'] as String?) ?? 'Conta criada com sucesso!',
    );
    return r.data;
  }

  Future<ConviteInfo> convite(String token) async => (await _api.apiGet(
        '/convites/${Uri.encodeComponent(token)}',
        fromJson: (j) => ConviteInfo.fromJson(_mapa(j)),
      ))
          .data;

  /// Aceita o convite e devolve a resposta de login (tokens + usuario).
  Future<Map<String, dynamic>> aceitarConvite(
    String token, {
    required String senha,
    required String aceitePrivacidadeVersao,
    required String aceiteTermoUsoVersao,
  }) async =>
      (await _api.apiPost(
        '/convites/${Uri.encodeComponent(token)}/aceitar',
        data: {
          'senha': senha,
          'aceite_privacidade_versao': aceitePrivacidadeVersao,
          'aceite_termo_uso_versao': aceiteTermoUsoVersao,
        },
        fromJson: _mapa,
      ))
          .data;

  // ── Conta do usuário ─────────────────────────────────────────────────

  Future<PerfilConta> perfil() async =>
      (await _api.apiGet('/auth/profile', fromJson: (j) => PerfilConta.fromJson(_mapa(j)))).data;

  Future<EstadoConta> estadoConta() async =>
      (await _api.apiGet('/conta/plano', fromJson: (j) => EstadoConta.fromJson(_mapa(j)))).data;

  Future<EstadoConta> assinar({required String planoId, required String formaPagamento, String? cpfCnpj}) async =>
      (await _api.apiPost(
        '/conta/plano/assinar',
        data: {
          'plano_id': planoId,
          'forma_pagamento': formaPagamento,
          if (cpfCnpj != null && cpfCnpj.isNotEmpty) 'cpf_cnpj': cpfCnpj,
        },
        fromJson: (j) => EstadoConta.fromJson(_mapa(j)),
      ))
          .data;

  Future<EstadoConta> trocarPlano(String planoId) async => (await _api.apiPatch(
        '/conta/plano',
        data: {'plano_id': planoId},
        fromJson: (j) => EstadoConta.fromJson(_mapa(j)),
      ))
          .data;

  Future<EstadoConta> cancelar() async => (await _api.apiPost(
        '/conta/plano/cancelar',
        fromJson: (j) => EstadoConta.fromJson(_mapa(j)),
      ))
          .data;

  Future<List<Fatura>> minhasFaturas() async =>
      (await _api.apiGet('/conta/faturas', fromJson: (j) => _lista(j, Fatura.fromJson))).data;

  Future<Fatura> fatura(String id) async =>
      (await _api.apiGet('/faturas/$id', fromJson: (j) => Fatura.fromJson(_mapa(j)))).data;

  Future<Fatura> segundaVia(String id) async =>
      (await _api.apiPost('/faturas/$id/segunda-via', fromJson: (j) => Fatura.fromJson(_mapa(j)))).data;

  /// Só em desenvolvimento (gateway simulado): marca a fatura como paga (204).
  Future<void> devPagarFatura(String id) async {
    await _api.apiPost<dynamic>('/cobranca/dev/faturas/$id/pagar', fromJson: (j) => j);
  }

  /// Bytes do PDF da fatura.
  Future<List<int>> faturaPdf(String id) async {
    final r = await _api.dio.get<List<int>>(
      '/faturas/$id/pdf',
      options: Options(responseType: ResponseType.bytes, headers: {'Accept': 'application/pdf'}),
    );
    return r.data ?? const [];
  }

  Future<List<TecnicoAcesso>> tecnicosComAcesso() async =>
      (await _api.apiGet('/conta/tecnicos', fromJson: (j) => _lista(j, TecnicoAcesso.fromJson))).data;

  Future<TecnicoAcesso> definirAcessoTecnico(String tecnicoId, String acesso) async => (await _api.apiPatch(
        '/conta/tecnicos/$tecnicoId',
        data: {'acesso': acesso},
        fromJson: (j) => TecnicoAcesso.fromJson(_mapa(j)),
      ))
          .data;

  Future<void> revogarTecnico(String tecnicoId) async {
    await _api.apiDelete<dynamic>('/conta/tecnicos/$tecnicoId', fromJson: (j) => j);
  }

  // ── Técnico: cooperados e convites ───────────────────────────────────

  Future<List<Cooperado>> cooperados() async =>
      (await _api.apiGet('/tecnico/cooperados', fromJson: (j) => _lista(j, Cooperado.fromJson))).data;

  Future<({Cooperado cooperado, ConviteLink convite})> criarCooperado(NovoCooperado novo) async {
    final r = await _api.apiPost('/tecnico/cooperados', data: novo.toJson(), fromJson: _mapa);
    return (
      cooperado: Cooperado.fromJson(_mapa(r.data['cooperado'])),
      convite: ConviteLink.fromJson(_mapa(r.data['convite'])),
    );
  }

  Future<ConviteLink> reenviarConvite(String produtorId) async => (await _api.apiPost(
        '/tecnico/cooperados/$produtorId/convite',
        fromJson: (j) => ConviteLink.fromJson(_mapa(j)),
      ))
          .data;

  Future<void> revogarConvite(String produtorId) async {
    await _api.apiDelete<dynamic>('/tecnico/cooperados/$produtorId/convite', fromJson: (j) => j);
  }

  // ── Patrocínios (técnico: /tecnico/patrocinios; organização: /organizacoes/:id/patrocinios)

  Future<ResumoPatrocinio> patrocinios(String base) async =>
      (await _api.apiGet(base, fromJson: (j) => ResumoPatrocinio.fromJson(_mapa(j)))).data;

  Future<ResumoPatrocinio> patrocinar(String base, List<String> produtorIds, {String? cpfCnpj}) async =>
      (await _api.apiPost(
        base,
        data: {'produtor_ids': produtorIds, if (cpfCnpj != null && cpfCnpj.isNotEmpty) 'cpf_cnpj': cpfCnpj},
        fromJson: (j) => ResumoPatrocinio.fromJson(_mapa(j)),
      ))
          .data;

  Future<ResumoPatrocinio> encerrarPatrocinio(String base, String produtorId) async =>
      (await _api.apiDelete('$base/$produtorId', fromJson: (j) => ResumoPatrocinio.fromJson(_mapa(j)))).data;

  // ── Organizações ─────────────────────────────────────────────────────

  Future<List<OrganizacaoResumo>> minhasOrganizacoes() async =>
      (await _api.apiGet('/organizacoes', fromJson: (j) => _lista(j, OrganizacaoResumo.fromJson))).data;

  Future<OrganizacaoDetalhe> organizacao(String id) async =>
      (await _api.apiGet('/organizacoes/$id', fromJson: (j) => OrganizacaoDetalhe.fromJson(_mapa(j)))).data;

  Future<List<MembroOrganizacao>> membros(String orgId) async => (await _api.apiGet(
        '/organizacoes/$orgId/membros',
        fromJson: (j) => _lista(j, MembroOrganizacao.fromJson),
      ))
          .data;

  Future<MembroOrganizacao> adicionarMembro(String orgId, {required String email, required String papel}) async =>
      (await _api.apiPost(
        '/organizacoes/$orgId/membros',
        data: {'email': email, 'papel': papel},
        fromJson: (j) => MembroOrganizacao.fromJson(_mapa(j)),
      ))
          .data;

  Future<void> alterarPapel(String orgId, String usuarioId, String papel) async {
    await _api.apiPatch<dynamic>('/organizacoes/$orgId/membros/$usuarioId', data: {'papel': papel}, fromJson: (j) => j);
  }

  Future<void> removerMembro(String orgId, String usuarioId) async {
    await _api.apiDelete<dynamic>('/organizacoes/$orgId/membros/$usuarioId', fromJson: (j) => j);
  }

  Future<List<Fatura>> faturasOrganizacao(String orgId) async =>
      (await _api.apiGet('/organizacoes/$orgId/faturas', fromJson: (j) => _lista(j, Fatura.fromJson))).data;

  // ── Admin da plataforma ──────────────────────────────────────────────

  Future<List<Plano>> adminPlanos() async =>
      (await _api.apiGet('/admin/planos', fromJson: (j) => _lista(j, Plano.fromJson))).data;

  Future<Plano> adminCriarPlano(Plano p) async =>
      (await _api.apiPost('/admin/planos', data: p.toJson(), fromJson: (j) => Plano.fromJson(_mapa(j)))).data;

  Future<Plano> adminAtualizarPlano(String id, Map<String, dynamic> campos) async =>
      (await _api.apiPatch('/admin/planos/$id', data: campos, fromJson: (j) => Plano.fromJson(_mapa(j)))).data;

  Future<List<AssinaturaAdmin>> adminAssinaturas({String? q}) async => (await _api.apiGet(
        '/admin/assinaturas',
        queryParams: {if (q != null && q.isNotEmpty) 'q': q},
        fromJson: (j) => _lista(j, AssinaturaAdmin.fromJson),
      ))
          .data;

  Future<List<OrganizacaoAdmin>> adminOrganizacoes() async =>
      (await _api.apiGet('/admin/organizacoes', fromJson: (j) => _lista(j, OrganizacaoAdmin.fromJson))).data;

  Future<OrganizacaoAdmin> adminCriarOrganizacao(Map<String, dynamic> dados) async => (await _api.apiPost(
        '/admin/organizacoes',
        data: dados,
        fromJson: (j) => OrganizacaoAdmin.fromJson(_mapa(j)),
      ))
          .data;

  Future<OrganizacaoAdmin> adminAtualizarOrganizacao(String id, Map<String, dynamic> campos) async =>
      (await _api.apiPatch(
        '/admin/organizacoes/$id',
        data: campos,
        fromJson: (j) => OrganizacaoAdmin.fromJson(_mapa(j)),
      ))
          .data;

  Future<ParametrosCobranca> adminParametros() async => (await _api.apiGet(
        '/admin/cobranca/parametros',
        fromJson: (j) => ParametrosCobranca.fromJson(_mapa(j)),
      ))
          .data;

  Future<ParametrosCobranca> adminSalvarParametros(ParametrosCobranca p) async => (await _api.apiPatch(
        '/admin/cobranca/parametros',
        data: p.toJson(),
        fromJson: (j) => ParametrosCobranca.fromJson(_mapa(j)),
      ))
          .data;
}
