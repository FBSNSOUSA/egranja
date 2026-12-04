import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/websocket/websocket_client.dart';
import 'package:egranja_flutter/core/websocket/websocket_message.dart';
import 'package:egranja_flutter/features/iot/domain/entities/sensor_data.dart';

// ── Estado ──────────────────────────────────────────────────────────────

/// Estado imutavel do painel de sensores IoT.
class IoTDashboardState {
  final List<SensorData> sensores;
  final DateTime? ultimaLeitura;
  final bool isLoading;
  final String? errorMessage;

  /// Conectado ao WebSocket do galpao (leituras chegam na hora).
  final bool aoVivo;

  /// Alertas de sensor abertos recebidos ao vivo (sensor_tipo -> mensagem).
  final Map<String, String> alertas;

  const IoTDashboardState({
    this.sensores = const [],
    this.ultimaLeitura,
    this.isLoading = false,
    this.errorMessage,
    this.aoVivo = false,
    this.alertas = const {},
  });

  IoTDashboardState copyWith({
    List<SensorData>? sensores,
    DateTime? ultimaLeitura,
    bool? isLoading,
    String? errorMessage,
    bool? aoVivo,
    Map<String, String>? alertas,
  }) {
    return IoTDashboardState(
      sensores: sensores ?? this.sensores,
      ultimaLeitura: ultimaLeitura ?? this.ultimaLeitura,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      aoVivo: aoVivo ?? this.aoVivo,
      alertas: alertas ?? this.alertas,
    );
  }
}

// ── Notifier ────────────────────────────────────────────────────────────

/// Dashboard de sensores IoT (REQ-008, D45).
///
/// Carrega `/galpoes/{id}/iot/latest` uma vez e depois recebe as leituras
/// ao vivo pelo WebSocket `/ws/galpoes/{id}` (sem polling). Só se o
/// WebSocket cair, consulta a API a cada 60 s até reconectar.
class IoTDashboardNotifier extends StateNotifier<IoTDashboardState> {
  final ApiClient _api;
  final String _galpaoId;
  final WebSocketClient? _ws;
  final List<void Function()> _unsubs = [];
  Timer? _fallbackTimer;
  bool _iniciado = false;

  static const int maxHistorico = 288; // 24 h a cada 5 min

  IoTDashboardNotifier({
    required ApiClient api,
    required String galpaoId,
    WebSocketClient? ws,
  })  : _api = api,
        _galpaoId = galpaoId,
        _ws = ws,
        super(const IoTDashboardState());

  /// Liga o tempo real (WebSocket). Mantém o nome usado pela tela.
  void startAutoRefresh() {
    if (_iniciado || _galpaoId.isEmpty) return;
    _iniciado = true;
    _iniciarFallback(); // até o WebSocket conectar
    final ws = _ws;
    if (ws == null) return;
    _unsubs.add(ws.onMessage(aplicarFrame));
    _unsubs.add(ws.onConnectionChange((c) {
      if (!mounted) return;
      state = state.copyWith(aoVivo: c, errorMessage: state.errorMessage);
      if (c) {
        _fallbackTimer?.cancel();
        _fallbackTimer = null;
        fetch(); // recupera o que chegou enquanto estava desconectado
      } else {
        _iniciarFallback();
      }
    }));
    ws.connect('/galpoes/$_galpaoId');
  }

  /// Consulta a API a cada 60 s só enquanto o WebSocket está fora.
  void _iniciarFallback() {
    _fallbackTimer ??= Timer.periodic(fallbackIntervalo, (_) {
      if (mounted) fetch();
    });
  }

  static const Duration fallbackIntervalo = Duration(seconds: 60);

  /// Aplica um frame do WebSocket do galpão.
  @visibleForTesting
  void aplicarFrame(WSMessage msg) {
    if (!mounted) return;
    switch (msg.type) {
      case WSTipo.iotLeitura:
        final leituras = msg.data['leituras'];
        if (leituras is! List) return;
        var sensores = [...state.sensores];
        DateTime? ultima = state.ultimaLeitura;
        for (final l in leituras.whereType<Map<String, dynamic>>()) {
          final nova = SensorData.fromJson(l);
          final i = sensores.indexWhere((s) => s.tipo == nova.tipo);
          final hist = i >= 0 ? [...sensores[i].historico24h, nova.valor] : [nova.valor];
          final atualizado = SensorData(
            id: nova.id,
            tipo: nova.tipo,
            valor: nova.valor,
            unidade: nova.unidade,
            status: nova.status,
            historico24h: hist.length > maxHistorico ? hist.sublist(hist.length - maxHistorico) : hist,
            timestamp: nova.timestamp,
          );
          if (i >= 0) {
            sensores[i] = atualizado;
          } else {
            sensores = [...sensores, atualizado];
          }
          if (ultima == null || nova.timestamp.isAfter(ultima)) ultima = nova.timestamp;
        }
        state = state.copyWith(sensores: sensores, ultimaLeitura: ultima, isLoading: false);
      case WSTipo.iotAlerta:
        final tipo = msg.data['sensor_tipo'] as String?;
        if (tipo == null) return;
        final alertas = Map<String, String>.from(state.alertas);
        if (msg.data['aberto'] == true) {
          alertas[tipo] = msg.data['mensagem'] as String? ?? 'Alerta de sensor';
        } else {
          alertas.remove(tipo);
        }
        state = state.copyWith(alertas: alertas);
    }
  }

  /// Busca as leituras mais recentes dos sensores do galpão.
  Future<void> fetch() async {
    if (_galpaoId.isEmpty) return;
    state = state.copyWith(isLoading: state.sensores.isEmpty);
    try {
      final response = await _api.apiGet<IoTLatestResponse>(
        '/galpoes/$_galpaoId/iot/latest',
        fromJson: (json) => IoTLatestResponse.fromJson(json as Map<String, dynamic>),
      );
      if (!mounted) return;
      // Preserva o histórico acumulado ao vivo.
      final sensores = [
        for (final s in response.data.sensores)
          () {
            final antigo = state.sensores.where((x) => x.tipo == s.tipo);
            if (antigo.isEmpty || s.historico24h.isNotEmpty) return s;
            return SensorData(
              id: s.id,
              tipo: s.tipo,
              valor: s.valor,
              unidade: s.unidade,
              status: s.status,
              historico24h: antigo.first.historico24h,
              timestamp: s.timestamp,
            );
          }(),
      ];
      state = state.copyWith(sensores: sensores, ultimaLeitura: response.data.ultimaLeitura, isLoading: false, errorMessage: null);
    } on NetworkException {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: 'Sem conexao. Verifique sua internet e tente novamente.');
    } catch (e) {
      debugPrint('[IoTDashboardNotifier] Erro ao buscar sensores: $e');
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: 'Erro ao carregar sensores. Tente novamente.');
    }
  }

  void clearMessages() {
    state = state.copyWith(errorMessage: null);
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
    for (final u in _unsubs) {
      u();
    }
    _ws?.dispose();
    super.dispose();
  }
}

// ── Provider ────────────────────────────────────────────────────────────

/// Provider do [IoTDashboardNotifier] por galpão. Ao sair da tela o provider
/// é descartado e o WebSocket fecha.
final iotDashboardProvider = StateNotifierProvider.autoDispose.family<
    IoTDashboardNotifier, IoTDashboardState, String>(
  (ref, galpaoId) {
    ref.scopeToUser();
    final api = ref.watch(apiClientProvider);
    final ws = ref.watch(webSocketClientFactoryProvider)();
    return IoTDashboardNotifier(api: api, galpaoId: galpaoId, ws: ws);
  },
);
