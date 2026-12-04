import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/features/notifications/domain/entities/notificacao.dart';

/// Preferências mais a disponibilidade dos canais no servidor.
class PreferenciasResposta {
  final List<PreferenciaNotificacao> preferencias;
  final bool pushDisponivel;
  final bool emailDisponivel;

  const PreferenciasResposta({
    required this.preferencias,
    required this.pushDisponivel,
    required this.emailDisponivel,
  });

  factory PreferenciasResposta.fromJson(Map<String, dynamic> json) =>
      PreferenciasResposta(
        preferencias: ((json['preferencias'] as List<dynamic>?) ?? const [])
            .map((e) => PreferenciaNotificacao.fromJson(e as Map<String, dynamic>))
            .toList(),
        pushDisponivel: json['push_disponivel'] as bool? ?? false,
        emailDisponivel: json['email_disponivel'] as bool? ?? false,
      );
}

/// Acesso à central de notificações, preferências e assinatura push (D42).
class NotificacoesRepository {
  final ApiClient _api;
  static const pageSize = 30;

  NotificacoesRepository({required ApiClient apiClient}) : _api = apiClient;

  Future<(List<Notificacao>, bool hasMore)> listar({int page = 1, bool soNaoLidas = false}) async {
    final r = await _api.apiGet<List<Notificacao>>(
      '/notificacoes',
      queryParams: {'page': page, 'page_size': pageSize, if (soNaoLidas) 'nao_lidas': 'true'},
      fromJson: (json) => ((json as List<dynamic>?) ?? const [])
          .map((e) => Notificacao.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    final total = r.meta?.total;
    final hasMore = total != null ? page * pageSize < total : r.data.length >= pageSize;
    return (r.data, hasMore);
  }

  Future<int> contarNaoLidas() async {
    final r = await _api.apiGet<Map<String, dynamic>>(
      '/notificacoes/nao-lidas',
      fromJson: (json) => (json as Map<String, dynamic>?) ?? const {},
    );
    return (r.data['nao_lidas'] as num?)?.toInt() ?? 0;
  }

  Future<void> marcarLida(String id) => _api.apiPatch<void>(
        '/notificacoes/$id/lida',
        fromJson: (_) {},
      );

  Future<void> marcarTodas() => _api.apiPost<void>('/notificacoes/lidas', fromJson: (_) {});

  Future<PreferenciasResposta> preferencias() async {
    final r = await _api.apiGet<PreferenciasResposta>(
      '/notificacoes/preferencias',
      fromJson: (json) => PreferenciasResposta.fromJson(json as Map<String, dynamic>),
    );
    return r.data;
  }

  Future<PreferenciasResposta> salvarPreferencias(List<PreferenciaNotificacao> prefs) async {
    final r = await _api.apiPut<PreferenciasResposta>(
      '/notificacoes/preferencias',
      data: {'preferencias': prefs.map((p) => p.toJson()).toList()},
      fromJson: (json) => PreferenciasResposta.fromJson(json as Map<String, dynamic>),
    );
    return r.data;
  }

  Future<AssinaturaPush> assinarPush() async {
    final r = await _api.apiPost<AssinaturaPush>(
      '/notificacoes/push/assinatura',
      fromJson: (json) => AssinaturaPush.fromJson(json as Map<String, dynamic>),
    );
    return r.data;
  }

  Future<void> revogarPush() => _api.apiDelete<void>('/notificacoes/push/assinatura', fromJson: (_) {});
}
