import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/websocket/websocket_message.dart';
import 'package:egranja_flutter/features/notifications/data/push/ntfy_subscriber.dart';
import 'package:egranja_flutter/features/notifications/data/repositories/notificacoes_repository.dart';
import 'package:egranja_flutter/features/notifications/domain/entities/notificacao.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/notificacoes_provider.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/preferencias_provider.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/push_provider.dart';

class MockRepo extends Mock implements NotificacoesRepository {}

class MemFlag implements PushFlagStore {
  bool v = false;
  @override
  Future<bool> ativo() async => v;
  @override
  Future<void> salvar(bool ativo) async => v = ativo;
}

class FakeSub extends NtfySubscriber {
  AssinaturaPush? assinada;
  bool parado = false;
  @override
  void iniciar(AssinaturaPush a, void Function(PushRecebido) aoReceber) => assinada = a;
  @override
  void parar() => parado = true;
}

Map<String, dynamic> notifJson(String id, {String? lida}) => {
      'id': id,
      'tipo': 'alerta_iot',
      'prioridade': 'critica',
      'titulo': 'Temperatura alta',
      'corpo': '35 C',
      'dados': {'rota': '/iot/g1'},
      'created_at': '2026-12-03T12:00:00Z',
      'lida_em': lida,
    };

void main() {
  setUpAll(() => registerFallbackValue(<PreferenciaNotificacao>[]));

  group('central de notificacoes', () {
    test('carrega, recebe ao vivo pelo WebSocket e marca como lida', () async {
      final repo = MockRepo();
      when(() => repo.listar(page: 1)).thenAnswer((_) async => ([Notificacao.fromJson(notifJson('a'))], false));
      when(() => repo.contarNaoLidas()).thenAnswer((_) async => 1);
      when(() => repo.marcarLida(any())).thenAnswer((_) async {});
      final n = NotificacoesNotifier(repository: repo);
      await n.carregar();
      expect(n.state.itens, hasLength(1));
      expect(n.state.naoLidas, 1);
      expect(n.state.itens.first.rota, '/iot/g1');

      n.receber(WSMessage(type: WSTipo.notificacao, data: notifJson('b')));
      n.receber(WSMessage(type: WSTipo.notificacao, data: notifJson('b'))); // repetida
      n.receber(const WSMessage(type: WSTipo.message, data: {'id': 'x'})); // outro tipo
      expect(n.state.itens.map((e) => e.id), ['b', 'a']);
      expect(n.state.naoLidas, 2);

      await n.marcarLida(n.state.itens.first);
      expect(n.state.naoLidas, 1);
      expect(n.state.itens.first.lida, isTrue);
      verify(() => repo.marcarLida('b')).called(1);
    });
  });

  group('preferencias', () {
    test('salva a mudanca e volta ao valor anterior se o servidor recusar', () async {
      final repo = MockRepo();
      const base = PreferenciasResposta(
        preferencias: [PreferenciaNotificacao(tipo: 'alerta_iot', rotulo: 'Sensores', push: true, email: false)],
        pushDisponivel: true,
        emailDisponivel: true,
      );
      when(() => repo.preferencias()).thenAnswer((_) async => base);
      when(() => repo.salvarPreferencias(any())).thenThrow(const ServerException(message: 'x'));
      final p = PreferenciasNotifier(repo);
      await p.carregar();
      await p.alterar('alerta_iot', email: true);
      expect(p.state.preferencias.single.email, isFalse);
      expect(p.state.erro, isNotNull);
    });
  });

  group('push ntfy', () {
    test('URL de assinatura usa auth base64url sem padding e wss', () {
      final u = NtfySubscriber.buildUri(AssinaturaPush(
        servidorUrl: 'https://push.egranja.com.br',
        topico: 'egr-abc',
        token: 'tk_1',
        expiraEm: DateTime(2027),
      ));
      expect(u.scheme, 'wss');
      expect(u.path, '/egr-abc/ws');
      expect(u.queryParameters['auth'], 'QmVhcmVyIHRrXzE');
    });

    test('parse so aceita eventos de mensagem', () {
      expect(NtfySubscriber.parse('{"event":"open"}'), isNull);
      final p = NtfySubscriber.parse('{"event":"message","title":"T","message":"M","priority":5}');
      expect(p!.titulo, 'T');
      expect(p.prioridade, 5);
    });

    test('ativar assina e lembra; desativar revoga; 501 vira mensagem clara', () async {
      final repo = MockRepo();
      final flag = MemFlag();
      final sub = FakeSub();
      final a = AssinaturaPush(servidorUrl: 'http://n', topico: 'egr-x', token: 'tk', expiraEm: DateTime(2027));
      when(() => repo.assinarPush()).thenAnswer((_) async => a);
      when(() => repo.revogarPush()).thenAnswer((_) async {});
      final n = PushAparelhoNotifier(repository: repo, flag: flag, subscriber: sub, aoReceber: (_) {});
      await n.ativar(pedirPermissao: false);
      expect(n.state.ativo, isTrue);
      expect(sub.assinada?.topico, 'egr-x');
      expect(flag.v, isTrue);

      await n.desativar();
      expect(n.state.ativo, isFalse);
      expect(sub.parado, isTrue);
      expect(flag.v, isFalse);
      verify(() => repo.revogarPush()).called(1);

      when(() => repo.assinarPush())
          .thenThrow(const ServerException(statusCode: 501, message: 'x', code: 'PUSH_INDISPONIVEL'));
      await n.ativar(pedirPermissao: false);
      expect(n.state.erro, contains('não está configurado'));
    });
  });
}
