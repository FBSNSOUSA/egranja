import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../constants/api_constants.dart';
import '../di/providers.dart';
import 'websocket_message.dart';

/// Obtém um ticket de uso único (30 s) em `POST /api/v1/ws/ticket`.
typedef WSTicketFetcher = Future<String?> Function();

/// Abre o canal (substituível nos testes).
typedef WSConnector = WebSocketChannel Function(Uri uri);

/// Callback de frame recebido.
typedef WSMessageHandler = void Function(WSMessage message);

/// Callback de mudança de estado da conexão.
typedef WSConnectionHandler = void Function(bool connected);

/// Código de fechamento do backend quando o acesso foi revogado.
const int wsCloseForbidden = 4403;

/// Cliente WebSocket do eGranja.
///
/// - Autenticação por **ticket** de uso único: `?ticket=` (IOT-003). O JWT
///   nunca vai na URL; cada (re)conexão pede um ticket novo.
/// - Salas: `/lotes/{id}` (chat), `/usuario` (notificações) e
///   `/galpoes/{id}` (IoT ao vivo).
/// - Um JSON por frame (IOT-004); frame inválido é descartado sem derrubar.
/// - Reconexão com backoff exponencial (1 s … 30 s); não reconecta depois de
///   [disconnect] nem quando o servidor fecha com 4403 (acesso revogado).
class WebSocketClient {
  final WSTicketFetcher _obterTicket;
  final WSConnector _connector;
  final String _baseUrl;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;

  int _reconnectAttempts = 0;
  bool _connecting = false;
  bool _connected = false;
  bool _intentionalClose = false;
  String? _path;

  final Set<WSMessageHandler> _messageHandlers = {};
  final Set<WSConnectionHandler> _connectionHandlers = {};

  static const Duration heartbeatInterval = Duration(seconds: 30);
  static const int maxReconnectAttempts = 10;
  static const int _initialBackoffMs = 1000;
  static const int _maxBackoffMs = 30000;

  WebSocketClient({
    required WSTicketFetcher obterTicket,
    WSConnector? connector,
    String? baseUrl,
  })  : _obterTicket = obterTicket,
        _connector = connector ?? WebSocketChannel.connect,
        _baseUrl = baseUrl ?? ApiConstants.wsUrl;

  bool get isConnected => _connected;

  /// Sala atual (ex.: `/lotes/abc`).
  String? get path => _path;

  /// Monta a URL da sala com o ticket (função pura, testável).
  @visibleForTesting
  static Uri buildUri(String baseUrl, String path, String ticket) {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final p = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$base$p').replace(queryParameters: {'ticket': ticket});
  }

  /// Conecta à sala [path] (`/lotes/{id}`, `/usuario` ou `/galpoes/{id}`).
  Future<void> connect(String path) async {
    if (_connecting) return;
    _closeChannel();
    _path = path;
    _intentionalClose = false;
    _connecting = true;
    try {
      final ticket = await _obterTicket();
      if (ticket == null || ticket.isEmpty) {
        _connecting = false;
        _scheduleReconnect();
        return;
      }
      final channel = _connector(buildUri(_baseUrl, path, ticket));
      _channel = channel;
      _subscription = channel.stream.listen(
        _onData,
        onError: (Object e) => debugPrint('[WS] erro: $e'),
        onDone: () => _onDone(channel),
      );
      await channel.ready;
      if (!identical(_channel, channel)) return;
      _connecting = false;
      _connected = true;
      _reconnectAttempts = 0;
      _startHeartbeat();
      _notifyConnection(true);
    } catch (e) {
      debugPrint('[WS] falha ao conectar: $e');
      _connecting = false;
      _connected = false;
      _scheduleReconnect();
    }
  }

  void _onData(dynamic raw) {
    if (raw is! String) return;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return;
      final msg = WSMessage.fromJson(json);
      if (msg.type == WSTipo.heartbeat) return;
      for (final h in List.of(_messageHandlers)) {
        h(msg);
      }
    } catch (e) {
      debugPrint('[WS] frame ignorado: $e');
    }
  }

  void _onDone(WebSocketChannel channel) {
    if (!identical(_channel, channel)) return;
    final code = channel.closeCode;
    _connected = false;
    _connecting = false;
    _stopHeartbeat();
    _notifyConnection(false);
    if (_intentionalClose || code == wsCloseForbidden) return;
    _scheduleReconnect();
  }

  /// Envia um frame. Devolve `false` se não estiver conectado.
  bool send(WSMessage message) {
    final ch = _channel;
    if (ch == null || !_connected) return false;
    try {
      ch.sink.add(jsonEncode(message.toJson()));
      return true;
    } catch (_) {
      return false;
    }
  }

  void sendTyping() => send(const WSMessage(type: WSTipo.typing));

  /// Desconecta e não tenta reconectar.
  void disconnect() {
    _intentionalClose = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    final wasConnected = _connected;
    _closeChannel();
    if (wasConnected) _notifyConnection(false);
  }

  void _closeChannel() {
    _stopHeartbeat();
    _subscription?.cancel();
    _subscription = null;
    final ch = _channel;
    _channel = null;
    _connected = false;
    if (ch != null) {
      try {
        ch.sink.close(1000);
      } catch (_) {}
    }
  }

  void Function() onMessage(WSMessageHandler handler) {
    _messageHandlers.add(handler);
    return () => _messageHandlers.remove(handler);
  }

  void Function() onConnectionChange(WSConnectionHandler handler) {
    _connectionHandlers.add(handler);
    return () => _connectionHandlers.remove(handler);
  }

  void _notifyConnection(bool connected) {
    for (final h in List.of(_connectionHandlers)) {
      h(connected);
    }
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      send(const WSMessage(type: WSTipo.heartbeat));
    });
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  /// Atraso do backoff para a tentativa [attempt] (0, 1, 2…).
  @visibleForTesting
  static Duration backoff(int attempt) => Duration(
        milliseconds: min(_initialBackoffMs * pow(2, attempt).toInt(), _maxBackoffMs),
      );

  void _scheduleReconnect() {
    if (_intentionalClose || _path == null) return;
    if (_reconnectAttempts >= maxReconnectAttempts) return;
    _reconnectTimer?.cancel();
    final delay = backoff(_reconnectAttempts);
    _reconnectAttempts++;
    _reconnectTimer = Timer(delay, () {
      final p = _path;
      if (p != null && !_intentionalClose) connect(p);
    });
  }

  void dispose() {
    disconnect();
    _messageHandlers.clear();
    _connectionHandlers.clear();
  }
}

/// Busca o ticket de WebSocket com o access token (header), via ApiClient.
final wsTicketFetcherProvider = Provider<WSTicketFetcher>((ref) {
  final api = ref.watch(apiClientProvider);
  return () async {
    final r = await api.apiPost<Map<String, dynamic>>(
      '/ws/ticket',
      fromJson: (json) => (json as Map<String, dynamic>?) ?? const {},
    );
    return r.data['ticket'] as String?;
  };
});

/// Cria um cliente novo por tela/sala (quem cria chama dispose).
final webSocketClientFactoryProvider = Provider<WebSocketClient Function()>((ref) {
  final fetcher = ref.watch(wsTicketFetcherProvider);
  return () => WebSocketClient(obterTicket: fetcher);
});
