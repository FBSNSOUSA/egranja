import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/features/admin_ia/domain/admin_ia_entities.dart';

/// Acesso a `/api/v1/admin/ai/*` (só admin; o backend é a autoridade).
/// Nenhuma chave é guardada no aparelho.
class AdminIARepository {
  final ApiClient _api;

  AdminIARepository(this._api);

  static const _base = '/admin/ai';

  Map<String, dynamic> _map(dynamic j) => j as Map<String, dynamic>;

  Future<List<AdaptadorIA>> adaptadores() async {
    final r = await _api.apiGet<List<AdaptadorIA>>('$_base/adaptadores',
        fromJson: (j) => (j as List? ?? const [])
            .map((e) => AdaptadorIA.fromJson(_map(e)))
            .toList());
    return r.data;
  }

  Future<List<ProvedorIA>> provedores() async {
    final r = await _api.apiGet<List<ProvedorIA>>('$_base/provedores',
        fromJson: (j) => (j as List? ?? const [])
            .map((e) => ProvedorIA.fromJson(_map(e)))
            .toList());
    return r.data;
  }

  Future<ProvedorIA> criar(ProvedorInput input) async {
    final r = await _api.apiPost<ProvedorIA>('$_base/provedores',
        data: input.toJson(), fromJson: (j) => ProvedorIA.fromJson(_map(j)));
    return r.data;
  }

  Future<ProvedorIA> atualizar(String id, ProvedorInput input) async {
    final r = await _api.apiPut<ProvedorIA>('$_base/provedores/$id',
        data: input.toJson(), fromJson: (j) => ProvedorIA.fromJson(_map(j)));
    return r.data;
  }

  Future<ProvedorIA> definirAtivo(String id, bool ativo) async {
    final r = await _api.apiPatch<ProvedorIA>('$_base/provedores/$id/ativo',
        data: {'ativo': ativo}, fromJson: (j) => ProvedorIA.fromJson(_map(j)));
    return r.data;
  }

  Future<void> remover(String id, {bool forcar = false}) async {
    await _api.apiDelete<void>('$_base/provedores/$id',
        queryParams: forcar ? {'forcar': 'true'} : null, fromJson: (_) {});
  }

  Future<TesteConexao> testar(String id) async {
    final r = await _api.apiPost<TesteConexao>('$_base/provedores/$id/testar',
        fromJson: (j) => TesteConexao.fromJson(_map(j)));
    return r.data;
  }

  /// Testa os dados do formulário antes de salvar. Com [providerId] e sem
  /// chave no formulário, o servidor usa a chave já salva.
  Future<TesteConexao> testarRascunho(ProvedorInput input,
      {String? providerId}) async {
    final path = providerId == null
        ? '$_base/provedores/testar'
        : '$_base/provedores/testar?provider_id=$providerId';
    final r = await _api.apiPost<TesteConexao>(path,
        data: input.toJson(), fromJson: (j) => TesteConexao.fromJson(_map(j)));
    return r.data;
  }

  Future<void> resetarBreaker(String id) async {
    await _api.apiPost<void>('$_base/provedores/$id/breaker/reset',
        fromJson: (_) {});
  }

  Future<OrdemIA> ordem() async {
    final r = await _api.apiGet<OrdemIA>('$_base/ordem',
        queryParams: {'escopo': 'global'},
        fromJson: (j) => OrdemIA.fromJson(_map(j)));
    return r.data;
  }

  Future<OrdemIA> salvarOrdem(String capacidade, List<String> ids) async {
    final r = await _api.apiPut<OrdemIA>('$_base/ordem',
        data: {
          'escopo_tipo': 'global',
          'capacidade': capacidade,
          'provider_ids': ids,
        },
        fromJson: (j) => OrdemIA.fromJson(_map(j)));
    return r.data;
  }

  Future<UsoIA> uso({String? mes}) async {
    final r = await _api.apiGet<UsoIA>('$_base/uso',
        queryParams: mes == null ? null : {'mes': mes},
        fromJson: (j) => UsoIA.fromJson(_map(j)));
    return r.data;
  }

  Future<SuccessResponse<List<AuditoriaIA>>> auditoria({int page = 1}) {
    return _api.apiGet<List<AuditoriaIA>>('$_base/auditoria',
        queryParams: {'page': page, 'page_size': 50},
        fromJson: (j) => (j as List? ?? const [])
            .map((e) => AuditoriaIA.fromJson(_map(e)))
            .toList());
  }

  Future<int> limiteDiario() async {
    final r = await _api.apiGet<int>('$_base/config',
        fromJson: (j) => (_map(j)['limite_diario_usuario'] as num).toInt());
    return r.data;
  }

  Future<int> salvarLimiteDiario(int limite) async {
    final r = await _api.apiPut<int>('$_base/config',
        data: {'limite_diario_usuario': limite},
        fromJson: (j) => (_map(j)['limite_diario_usuario'] as num).toInt());
    return r.data;
  }
}
