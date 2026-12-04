import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/features/iot/domain/entities/iot_gateway.dart';

/// Estado da tela de gateways e sensores de um galpão.
class IoTConfigState {
  final List<IoTGateway> gateways;
  final List<IoTSensorStatus> sensores;
  final bool isLoading;
  final bool isSaving;
  final String? errorMessage;

  const IoTConfigState({
    this.gateways = const [],
    this.sensores = const [],
    this.isLoading = false,
    this.isSaving = false,
    this.errorMessage,
  });

  IoTConfigState copyWith({
    List<IoTGateway>? gateways,
    List<IoTSensorStatus>? sensores,
    bool? isLoading,
    bool? isSaving,
    String? errorMessage,
  }) =>
      IoTConfigState(
        gateways: gateways ?? this.gateways,
        sensores: sensores ?? this.sensores,
        isLoading: isLoading ?? this.isLoading,
        isSaving: isSaving ?? this.isSaving,
        errorMessage: errorMessage,
      );
}

/// Cadastro de gateways (API key + usuário MQTT dinâmico) e status real dos
/// sensores do galpão (D45, IOT-010, IOT-011). Sem dados simulados.
class IoTConfigNotifier extends StateNotifier<IoTConfigState> {
  final ApiClient _api;
  final String galpaoId;

  IoTConfigNotifier({required ApiClient api, required this.galpaoId})
      : _api = api,
        super(const IoTConfigState());

  String _msg(Object e) => switch (e) {
        ServerException(:final message) => message,
        NetworkException() => 'Sem conexão. Tente novamente.',
        _ => 'Não foi possível concluir. Tente novamente.',
      };

  Future<void> fetch() async {
    if (galpaoId.isEmpty) return;
    state = state.copyWith(isLoading: true);
    try {
      final r = await _api.apiGet<Map<String, dynamic>>(
        '/iot/$galpaoId/status',
        fromJson: (json) => json as Map<String, dynamic>,
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        gateways: ((r.data['gateways'] as List<dynamic>?) ?? const [])
            .map((e) => IoTGateway.fromJson(e as Map<String, dynamic>))
            .toList(),
        sensores: ((r.data['sensores'] as List<dynamic>?) ?? const [])
            .map((e) => IoTSensorStatus.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: _msg(e));
    }
  }

  /// Cadastra o gateway e devolve as credenciais (mostradas uma única vez).
  Future<CredenciaisGateway?> criarGateway(String nome) async {
    state = state.copyWith(isSaving: true);
    try {
      final r = await _api.apiPost<CredenciaisGateway>(
        '/galpoes/$galpaoId/iot/gateways',
        data: {'nome': nome.trim()},
        fromJson: (json) => CredenciaisGateway.fromJson(json as Map<String, dynamic>),
      );
      if (!mounted) return null;
      state = state.copyWith(isSaving: false, gateways: [...state.gateways, r.data.gateway]);
      return r.data;
    } catch (e) {
      if (mounted) state = state.copyWith(isSaving: false, errorMessage: _msg(e));
      return null;
    }
  }

  Future<String?> rotacionarChave(String gatewayId) async {
    try {
      final r = await _api.apiPost<Map<String, dynamic>>(
        '/galpoes/$galpaoId/iot/gateways/$gatewayId/rotacionar',
        fromJson: (json) => json as Map<String, dynamic>,
      );
      return r.data['api_key'] as String?;
    } catch (e) {
      if (mounted) state = state.copyWith(errorMessage: _msg(e));
      return null;
    }
  }

  Future<bool> revogar(String gatewayId) async {
    try {
      await _api.apiDelete<void>('/galpoes/$galpaoId/iot/gateways/$gatewayId', fromJson: (_) {});
      await fetch();
      return true;
    } catch (e) {
      if (mounted) state = state.copyWith(errorMessage: _msg(e));
      return false;
    }
  }

  Future<bool> configurarIntervalo(String tipo, int segundos) async {
    try {
      await _api.apiPatch<Map<String, dynamic>>(
        '/galpoes/$galpaoId/iot/sensores/$tipo',
        data: {'intervalo_esperado_s': segundos},
        fromJson: (json) => json as Map<String, dynamic>,
      );
      await fetch();
      return true;
    } catch (e) {
      if (mounted) state = state.copyWith(errorMessage: _msg(e));
      return false;
    }
  }

  void clearMessages() => state = state.copyWith();
}

final iotConfigProvider =
    StateNotifierProvider.autoDispose.family<IoTConfigNotifier, IoTConfigState, String>((ref, galpaoId) {
  ref.scopeToUser();
  return IoTConfigNotifier(api: ref.watch(apiClientProvider), galpaoId: galpaoId);
});
