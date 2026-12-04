import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/features/privacidade/presentation/screens/meus_dados_screen.dart';
import 'package:egranja_flutter/features/privacidade/presentation/screens/privacidade_screen.dart';

class MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

class MockAuthRepository extends Mock implements AuthRepository {}

const _aviso = AvisoPrivacidade(
  versao: '2026-12-03',
  titulo: 'Aviso de Privacidade do eGranja',
  secoes: [SecaoAviso(titulo: 'Quem somos', texto: 'Texto do aviso.')],
  encarregadoEmail: 'dpo@egranja.test',
);

PrivacidadeStatus _status({bool vigente = true, List<bool> consent = const [false, false, false]}) {
  const tipos = [TipoConsentimento.iaExterna, TipoConsentimento.audioImagem, TipoConsentimento.whatsapp];
  return PrivacidadeStatus(
    versaoAtual: '2026-12-03',
    versaoAceita: vigente ? '2026-12-03' : null,
    aceiteVigente: vigente,
    consentimentos: [
      for (var i = 0; i < 3; i++)
        Consentimento(tipo: tipos[i], descricao: 'Descricao ${tipos[i]}', concedido: consent[i]),
    ],
  );
}

Widget _app(Widget tela, MockPrivacidadeApi api, {MockAuthRepository? auth}) {
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => Scaffold(body: tela)),
    GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('TELA LOGIN'))),
    GoRoute(path: '/privacidade/dados', builder: (_, _) => const Scaffold(body: Text('TELA DADOS'))),
  ]);
  return ProviderScope(
    overrides: [
      privacidadeApiProvider.overrideWithValue(api),
      if (auth != null) authRepositoryProvider.overrideWithValue(auth),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  group('modelos', () {
    test('AvisoPrivacidade e PrivacidadeStatus leem o JSON da API', () {
      final aviso = AvisoPrivacidade.fromJson({
        'versao': '2026-12-03',
        'titulo': 'T',
        'secoes': [
          {'titulo': 'A', 'texto': 'B'}
        ],
        'encarregado_email': 'x@y.z',
      });
      expect(aviso.versao, '2026-12-03');
      expect(aviso.secoes.single.titulo, 'A');
      expect(aviso.encarregadoEmail, 'x@y.z');

      final st = PrivacidadeStatus.fromJson({
        'versao_atual': '2026-12-03',
        'aceite_vigente': false,
        'consentimentos': [
          {'tipo': 'whatsapp', 'descricao': 'd', 'concedido': true}
        ],
      });
      expect(st.aceiteVigente, isFalse);
      expect(st.versaoAceita, isNull);
      expect(st.consentimentos.single.concedido, isTrue);
    });

    test('ExportacaoDados conta as colecoes e gera JSON indentado', () {
      const e = ExportacaoDados({
        'perfil': {'nome': 'Joao'},
        'lotes': [1, 2, 3],
        'granjas': [],
      });
      expect(e.contagens, {'lotes': 3, 'granjas': 0});
      expect(e.json, contains('\n  "perfil"'));
    });
  });

  group('PrivacidadeScreen', () {
    late MockPrivacidadeApi api;

    setUp(() {
      api = MockPrivacidadeApi();
      when(() => api.fetchAviso()).thenAnswer((_) async => _aviso);
    });

    testWidgets('mostra os tres consentimentos e o aceite vigente', (tester) async {
      when(() => api.fetchStatus()).thenAnswer((_) async => _status(consent: [true, false, false]));
      await tester.pumpWidget(_app(const PrivacidadeScreen(), api));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('consent_ia_externa')), findsOneWidget);
      expect(find.byKey(const Key('consent_audio_imagem')), findsOneWidget);
      expect(find.byKey(const Key('consent_whatsapp')), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('consent_ia_externa'))).value, isTrue);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('consent_whatsapp'))).value, isFalse);
      expect(find.textContaining('Aviso de privacidade aceito'), findsOneWidget);
      expect(find.byKey(const Key('privacidade_aceitar')), findsNothing);
    });

    testWidgets('versao nova do aviso exige aceite e chama a API', (tester) async {
      var chamadas = 0;
      when(() => api.fetchStatus()).thenAnswer((_) async => chamadas++ == 0 ? _status(vigente: false) : _status());
      when(() => api.aceitar(any())).thenAnswer((_) async {});

      await tester.pumpWidget(_app(const PrivacidadeScreen(), api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('privacidade_aceitar')), findsOneWidget);

      await tester.tap(find.byKey(const Key('privacidade_aceitar')));
      await tester.pumpAndSettle();

      verify(() => api.aceitar('2026-12-03')).called(1);
      expect(find.byKey(const Key('privacidade_aceitar')), findsNothing, reason: 'o status foi recarregado');
      expect(find.textContaining('aceito (versao 2026-12-03)'), findsOneWidget);
    });

    testWidgets('alternar um consentimento grava e revoga na API', (tester) async {
      var concedido = false;
      when(() => api.fetchStatus()).thenAnswer((_) async => _status(consent: [concedido, false, false]));
      when(() => api.definirConsentimento(any(), any())).thenAnswer((inv) async {
        concedido = inv.positionalArguments[1] as bool;
        return _status(consent: [concedido, false, false]).consentimentos;
      });

      await tester.pumpWidget(_app(const PrivacidadeScreen(), api));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('consent_ia_externa')));
      await tester.pumpAndSettle();
      verify(() => api.definirConsentimento('ia_externa', true)).called(1);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('consent_ia_externa'))).value, isTrue);

      await tester.tap(find.byKey(const Key('consent_ia_externa')));
      await tester.pumpAndSettle();
      verify(() => api.definirConsentimento('ia_externa', false)).called(1);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('consent_ia_externa'))).value, isFalse);
    });

    testWidgets('erro ao gravar consentimento avisa e mantem o estado', (tester) async {
      when(() => api.fetchStatus()).thenAnswer((_) async => _status());
      when(() => api.definirConsentimento(any(), any())).thenThrow(const NetworkException());

      await tester.pumpWidget(_app(const PrivacidadeScreen(), api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('consent_whatsapp')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Sem conexão'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('consent_whatsapp'))).value, isFalse);
    });

    testWidgets('o aviso expande com as secoes e o encarregado', (tester) async {
      when(() => api.fetchStatus()).thenAnswer((_) async => _status());
      await tester.pumpWidget(_app(const PrivacidadeScreen(), api));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('privacidade_aviso')));
      await tester.tap(find.byKey(const Key('privacidade_aviso')));
      await tester.pumpAndSettle();
      expect(find.text('Quem somos'), findsOneWidget);
      expect(find.text('Encarregado: dpo@egranja.test'), findsOneWidget);
    });

    testWidgets('Meus dados leva a tela de exportar e excluir', (tester) async {
      when(() => api.fetchStatus()).thenAnswer((_) async => _status());
      await tester.pumpWidget(_app(const PrivacidadeScreen(), api));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('privacidade_meus_dados')));
      await tester.tap(find.byKey(const Key('privacidade_meus_dados')));
      await tester.pumpAndSettle();
      expect(find.text('TELA DADOS'), findsOneWidget);
    });
  });

  group('MeusDadosScreen', () {
    late MockPrivacidadeApi api;
    late MockAuthRepository auth;

    setUp(() {
      api = MockPrivacidadeApi();
      auth = MockAuthRepository();
      when(() => auth.isAuthenticated()).thenAnswer((_) async => false);
      when(() => auth.logout()).thenAnswer((_) async {});
    });

    testWidgets('exportar mostra o resumo e permite copiar o JSON', (tester) async {
      when(() => api.exportar()).thenAnswer((_) async => const ExportacaoDados({
            'perfil': {'nome': 'Joao'},
            'lotes': [1, 2],
            'pesagens': [1, 2, 3],
            'visitantes': [],
          }));
      await tester.pumpWidget(_app(const MeusDadosScreen(), api, auth: auth));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('exportar_pronto')), findsNothing);
      await tester.tap(find.byKey(const Key('exportar_dados')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('exportar_pronto')), findsOneWidget);
      expect(find.text('lotes: 2'), findsOneWidget);
      expect(find.text('pesagens: 3'), findsOneWidget);
      expect(find.textContaining('visitantes'), findsNothing, reason: 'colecao vazia nao aparece');
      expect(find.byKey(const Key('copiar_json')), findsOneWidget);
    });

    testWidgets('falha na exportacao mostra a mensagem', (tester) async {
      when(() => api.exportar()).thenThrow(const ServerException(message: 'Falhou feio.'));
      await tester.pumpWidget(_app(const MeusDadosScreen(), api, auth: auth));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exportar_dados')));
      await tester.pumpAndSettle();
      expect(find.text('Falhou feio.'), findsOneWidget);
      expect(find.byKey(const Key('exportar_pronto')), findsNothing);
    });

    testWidgets('excluir exige senha, trata senha errada e desloga no sucesso', (tester) async {
      when(() => api.excluirConta('errada')).thenThrow(const ServerException(code: 'SENHA_INCORRETA', message: 'Senha incorreta.', statusCode: 403));
      when(() => api.excluirConta('certa')).thenAnswer((_) async {});

      await tester.pumpWidget(_app(const MeusDadosScreen(), api, auth: auth));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('excluir_conta')));
      await tester.tap(find.byKey(const Key('excluir_conta')));
      await tester.pumpAndSettle();

      // Sem senha, o botao fica desabilitado.
      expect(tester.widget<FilledButton>(find.byKey(const Key('excluir_confirmar'))).onPressed, isNull);

      await tester.enterText(find.byKey(const Key('excluir_senha')), 'errada');
      await tester.pump();
      await tester.tap(find.byKey(const Key('excluir_confirmar')));
      await tester.pumpAndSettle();
      expect(find.text('Senha incorreta.'), findsOneWidget);
      expect(find.byKey(const Key('excluir_senha')), findsOneWidget, reason: 'o dialogo continua aberto');
      verifyNever(() => auth.logout());

      await tester.enterText(find.byKey(const Key('excluir_senha')), 'certa');
      await tester.pump();
      await tester.tap(find.byKey(const Key('excluir_confirmar')));
      await tester.pumpAndSettle();

      verify(() => api.excluirConta('certa')).called(1);
      verify(() => auth.logout()).called(1);
      expect(find.text('TELA LOGIN'), findsOneWidget);
    });

    testWidgets('cancelar a exclusao nao chama a API', (tester) async {
      await tester.pumpWidget(_app(const MeusDadosScreen(), api, auth: auth));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('excluir_conta')));
      await tester.tap(find.byKey(const Key('excluir_conta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('excluir_cancelar')));
      await tester.pumpAndSettle();
      verifyNever(() => api.excluirConta(any()));
      verifyNever(() => auth.logout());
      expect(find.byKey(const Key('excluir_senha')), findsNothing);
    });
  });
}
