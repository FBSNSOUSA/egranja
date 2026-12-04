import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:egranja_flutter/features/notifications/domain/entities/notificacao.dart';

/// Evento de push recebido do ntfy.
class PushRecebido {
  final String titulo;
  final String corpo;
  final int prioridade;
  final String? click;

  const PushRecebido({required this.titulo, required this.corpo, this.prioridade = 3, this.click});
}

/// Assina o tópico do usuário no ntfy pelo WebSocket do próprio ntfy
/// (`/<topico>/ws?auth=`), com o token só-leitura emitido pelo backend.
/// Reconecta com backoff enquanto ativo.
class NtfySubscriber {
  final WebSocketChannel Function(Uri) _connector;
  WebSocketChannel? _ch;
  StreamSubscription<dynamic>? _sub;
  Timer? _retry;
  int _tentativas = 0;
  bool _ativo = false;

  NtfySubscriber({WebSocketChannel Function(Uri)? connector})
      : _connector = connector ?? WebSocketChannel.connect;

  /// URL de assinatura (função pura, testável). O ntfy aceita o header
  /// Authorization em `?auth=` como base64url sem padding.
  static Uri buildUri(AssinaturaPush a) {
    final base = Uri.parse(a.servidorUrl);
    final scheme = base.scheme == 'https' ? 'wss' : 'ws';
    final auth = base64Url.encode(utf8.encode('Bearer ${a.token}')).replaceAll('=', '');
    final path = '${base.path.endsWith('/') ? base.path.substring(0, base.path.length - 1) : base.path}/${a.topico}/ws';
    return base.replace(scheme: scheme, path: path, queryParameters: {'auth': auth});
  }

  /// Converte um evento do ntfy; `null` se não for mensagem.
  static PushRecebido? parse(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map<String, dynamic> || j['event'] != 'message') return null;
      return PushRecebido(
        titulo: j['title'] as String? ?? 'eGranja',
        corpo: j['message'] as String? ?? '',
        prioridade: (j['priority'] as num?)?.toInt() ?? 3,
        click: j['click'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  void iniciar(AssinaturaPush a, void Function(PushRecebido) aoReceber) {
    parar();
    _ativo = true;
    void conectar() {
      if (!_ativo) return;
      try {
        final ch = _connector(buildUri(a));
        _ch = ch;
        _sub = ch.stream.listen(
          (raw) {
            _tentativas = 0;
            if (raw is String) {
              final p = parse(raw);
              if (p != null) aoReceber(p);
            }
          },
          onError: (Object e) => debugPrint('[ntfy] erro: $e'),
          onDone: () {
            if (!_ativo) return;
            final espera = Duration(seconds: (1 << (_tentativas < 5 ? _tentativas : 5)));
            _tentativas++;
            _retry = Timer(espera, conectar);
          },
        );
      } catch (e) {
        debugPrint('[ntfy] falha ao assinar: $e');
      }
    }

    conectar();
  }

  void parar() {
    _ativo = false;
    _retry?.cancel();
    _sub?.cancel();
    try {
      _ch?.sink.close();
    } catch (_) {}
    _ch = null;
    _sub = null;
  }
}
