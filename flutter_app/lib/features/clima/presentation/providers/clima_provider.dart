import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/features/clima/domain/entities/previsao.dart';

// ===================================================================
// ESTADO
// ===================================================================

/// Estado imutavel da tela de Clima / Previsao do Tempo.
class ClimaState {
  final PrevisaoResponse? previsao;
  final List<AlertaClimatico> alertas;
  final bool isLoading;
  final String? errorMessage;

  const ClimaState({
    this.previsao,
    this.alertas = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  ClimaState copyWith({
    PrevisaoResponse? previsao,
    List<AlertaClimatico>? alertas,
    bool? isLoading,
    String? errorMessage,
  }) {
    return ClimaState(
      previsao: previsao ?? this.previsao,
      alertas: alertas ?? this.alertas,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}

// ===================================================================
// NOTIFIER
// ===================================================================

/// Gerenciador de estado da tela de Clima.
///
/// Carrega previsao do tempo e alertas climaticos para o galpao selecionado.
/// Se o backend falhar, nunca inventa previsao (MET-001): mostra o ultimo
/// dado real marcado como antigo, ou o erro.
class ClimaNotifier extends StateNotifier<ClimaState> {
  final ApiClient _api;
  final String _galpaoId;

  ClimaNotifier({
    required ApiClient api,
    required String galpaoId,
  })  : _api = api,
        _galpaoId = galpaoId,
        super(const ClimaState());

  /// Busca previsao e alertas. Se a previsao falhar, nao ha dado simulado.
  /// Alertas sao buscados separadamente e nao bloqueiam a previsao.
  Future<void> fetch() async {
    if (_galpaoId.isEmpty) return;

    state = state.copyWith(isLoading: true, errorMessage: null);

    PrevisaoResponse? previsao;
    List<AlertaClimatico> alertas = [];

    // Buscar previsao. MET-001: nunca inventar dado. Em falha, mantém a
    // última previsão REAL desta sessão marcada como antiga ("dados de HH:MM")
    // ou mostra o erro.
    try {
      previsao = await _fetchPrevisao();
    } catch (e) {
      debugPrint('[ClimaNotifier] Erro ao buscar previsao: $e');
      if (!mounted) return;
      final anterior = state.previsao;
      final msg = e is NetworkException
          ? 'Sem conexão. Tente novamente.'
          : 'Previsão do tempo indisponível no momento.';
      state = ClimaState(
        previsao: anterior?.comoAntiga(),
        alertas: state.alertas,
        isLoading: false,
        errorMessage: msg,
      );
      return;
    }

    // Buscar alertas (nao bloqueia se falhar)
    try {
      alertas = await _fetchAlertas();
    } catch (e) {
      debugPrint('[ClimaNotifier] Erro ao buscar alertas: $e');
      // Alertas vazio e ok -- a tela funciona sem eles
    }

    if (!mounted) return;
    state = state.copyWith(
      isLoading: false,
      previsao: previsao,
      alertas: alertas,
    );
  }

  /// Busca a previsao do tempo do galpao.
  ///
  /// Backend endpoint: GET /galpoes/{id}/clima/previsao
  /// Backend DTO: PrevisaoTempoResponse
  Future<PrevisaoResponse> _fetchPrevisao() async {
    final response = await _api.apiGet<PrevisaoResponse>(
      '/galpoes/$_galpaoId/clima/previsao',
      fromJson: (json) =>
          PrevisaoResponse.fromJson(json as Map<String, dynamic>),
    );
    return response.data;
  }

  /// Busca alertas climaticos do galpao.
  ///
  /// Backend endpoint: GET /galpoes/{id}/clima/alertas
  /// Backend DTO: AlertasClimaListResponse { "galpao_id", "alertas": [] }
  Future<List<AlertaClimatico>> _fetchAlertas() async {
    final response = await _api.apiGet<List<AlertaClimatico>>(
      '/galpoes/$_galpaoId/clima/alertas',
      fromJson: (json) {
        final map = json as Map<String, dynamic>;
        final list = map['alertas'] as List<dynamic>? ?? [];
        return list
            .map((e) => AlertaClimatico.fromJson(e as Map<String, dynamic>))
            .toList();
      },
    );
    return response.data;
  }

  /// Limpa mensagens de erro.
  void clearMessages() {
    state = state.copyWith(errorMessage: null);
  }
}

// ===================================================================
// PROVIDER
// ===================================================================

/// Provider family do [ClimaNotifier], parametrizado por galpaoId.
///
/// Cada galpao possui seu proprio estado de clima independente.
final climaProvider =
    StateNotifierProvider.autoDispose.family<ClimaNotifier, ClimaState, String>(
  (ref, galpaoId) {
    ref.cacheForScreen();
    final api = ref.watch(apiClientProvider);
    return ClimaNotifier(api: api, galpaoId: galpaoId);
  },
);
