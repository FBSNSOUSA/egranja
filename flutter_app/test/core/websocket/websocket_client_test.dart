import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:egranja_flutter/core/websocket/websocket_client.dart';
import 'package:egranja_flutter/core/websocket/websocket_message.dart';

/// Canal falso: o teste empurra frames do "servidor" e lê o que o cliente enviou.
class FakeChannel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  final servidor = StreamController<dynamic>();
  final enviados = <dynamic>[];
  late final _sink = _FakeSink(this);
  int? _closeCode;

  @override
  Stream<dynamic> get stream => servidor.stream;
  @override
  WebSocketSink get sink => _sink;
  @override
  Future<void> get ready => Future.value();
  @override
  int? get closeCode => _closeCode;
  @override
  String? get closeReason => null;
  @override
  String? get protocol => null;

  void fecharPeloServidor(int code) {
    _closeCode = code;
    servidor.close();
  }
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this.ch);
  final FakeChannel ch;
  @override
  void add(dynamic data) => ch.enviados.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future addStream(Stream stream) async {}
  @override
  Future close([int? closeCode, String? closeReason]) async {}
  @override
  Future get done => Future.value();
}

void main() {
  test('URL leva o ticket, nunca o JWT (IOT-003)', () {
    final u = WebSocketClient.buildUri('ws://h:18000/ws', '/lotes/abc', 't 1');
    expect(u.toString(), 'ws://h:18000/ws/lotes/abc?ticket=t+1');
    expect(u.queryParameters.containsKey('token'), isFalse);
  });

  test('pede um ticket novo a cada conexao e entrega um frame por mensagem (IOT-004)', () async {
    var tickets = 0;
    final canais = <FakeChannel>[];
    final uris = <Uri>[];
    final ws = WebSocketClient(
      obterTicket: () async => 'tk${++tickets}',
      baseUrl: 'ws://h/ws',
      connector: (u) {
        uris.add(u);
        final c = FakeChannel();
        canais.add(c);
        return c;
      },
    );
    final recebidas = <WSMessage>[];
    ws.onMessage(recebidas.add);
    await ws.connect('/usuario');
    expect(ws.isConnected, isTrue);
    expect(uris.single.queryParameters['ticket'], 'tk1');

    canais.first.servidor.add(jsonEncode({'type': 'notificacao', 'data': {'id': '1'}}));
    canais.first.servidor.add('{"type":"a"}\n{"type":"b"}'); // dois JSON num frame: descartado
    canais.first.servidor.add(jsonEncode({'type': 'heartbeat'}));
    await Future<void>.delayed(Duration.zero);
    expect(recebidas.map((m) => m.type), ['notificacao']);
    expect(recebidas.first.data['id'], '1');

    expect(ws.send(WSMessage.texto('oi')), isTrue);
    expect(jsonDecode(canais.first.enviados.single as String),
        {'type': 'message', 'data': {'tipo': 'texto', 'conteudo': 'oi'}});
    ws.dispose();
  });

  test('acesso revogado (4403) nao reconecta', () async {
    var conexoes = 0;
    late FakeChannel ch;
    final ws = WebSocketClient(
      obterTicket: () async => 'tk',
      baseUrl: 'ws://h/ws',
      connector: (_) {
        conexoes++;
        return ch = FakeChannel();
      },
    );
    await ws.connect('/lotes/x');
    ch.fecharPeloServidor(wsCloseForbidden);
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(conexoes, 1);
    expect(ws.isConnected, isFalse);
    ws.dispose();
  });

  test('backoff exponencial ate 30 s', () {
    expect(WebSocketClient.backoff(0), const Duration(seconds: 1));
    expect(WebSocketClient.backoff(3), const Duration(seconds: 8));
    expect(WebSocketClient.backoff(10), const Duration(seconds: 30));
  });

  test('WSMessage valida o envelope', () {
    expect(() => WSMessage.fromJson({'data': {}}), throwsFormatException);
    final m = WSMessage.midia(tipo: 'foto', midiaId: 'm1');
    expect(m.toJson(), {'type': 'message', 'data': {'tipo': 'foto', 'midia_id': 'm1'}});
  });
}
