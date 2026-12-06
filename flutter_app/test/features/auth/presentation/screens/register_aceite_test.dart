import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/auth/presentation/screens/register_screen.dart';
import 'package:egranja_flutter/features/conta/data/conta_api.dart';
import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

class MockContaApi extends Mock implements ContaApi {}

void main() {
  late MockAuthRepository repo;
  late MockPrivacidadeApi api;
  late MockContaApi conta;

  void registrarStub(Future<String> Function() resposta) {
    when(() => conta.registrar(
          nome: any(named: 'nome'),
          email: any(named: 'email'),
          telefone: any(named: 'telefone'),
          senha: any(named: 'senha'),
          perfil: any(named: 'perfil'),
          aceitePrivacidadeVersao: any(named: 'aceitePrivacidadeVersao'),
          aceiteTermoUsoVersao: any(named: 'aceiteTermoUsoVersao'),
          planoId: any(named: 'planoId'),
        )).thenAnswer((_) => resposta());
  }

  setUp(() {
    repo = MockAuthRepository();
    api = MockPrivacidadeApi();
    conta = MockContaApi();
    when(() => repo.isAuthenticated()).thenAnswer((_) async => false);
    when(() => api.fetchAviso()).thenAnswer((_) async => const AvisoPrivacidade(
          versao: '2026-12-03',
          titulo: 'Aviso',
          secoes: [SecaoAviso(titulo: 'Quem somos', texto: 'Texto.')],
          encarregadoEmail: 'dpo@egranja.test',
        ));
    when(() => conta.termoUso()).thenAnswer((_) async => const TermoUso(
          versao: '2026-12-05',
          titulo: 'Termo de Uso do Granjex',
          secoes: [SecaoTexto(titulo: 'Objeto', texto: 'Uso do serviço.')],
        ));
    when(() => conta.planosPublicos()).thenAnswer((_) async => const [
          Plano(id: 'p1', codigo: 'inicial', nome: 'Inicial', maxGalpoes: 2, precoCentavos: 4990, trialDias: 30),
        ]);
    registrarStub(() async => 'Conta criada com sucesso!');
  });

  Widget app() => ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          privacidadeApiProvider.overrideWithValue(api),
          contaApiProvider.overrideWithValue(conta),
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(routes: [
            GoRoute(path: '/', builder: (_, _) => const RegisterScreen()),
            GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('TELA LOGIN'))),
          ]),
        ),
      );

  Future<void> abrir(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  Future<void> preencher(WidgetTester tester) async {
    final campos = find.byType(TextFormField);
    await tester.enterText(campos.at(0), 'Maria Produtora');
    await tester.enterText(campos.at(1), 'maria@x.com');
    await tester.enterText(campos.at(2), '49999990000');
    await tester.enterText(campos.at(3), 'senha-forte-123');
    await tester.enterText(campos.at(4), 'senha-forte-123');
  }

  Future<void> marcarAceite(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byKey(const Key('register_aceite_privacidade')), matching: find.byType(Checkbox)));
    await tester.pump();
  }

  testWidgets('sem marcar o aceite, o cadastro nao e enviado', (tester) async {
    await abrir(tester);
    await preencher(tester);
    await tester.tap(find.byKey(const Key('register_criar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('register_erro_aceite')), findsOneWidget);
    verifyNever(() => conta.registrar(
          nome: any(named: 'nome'),
          email: any(named: 'email'),
          telefone: any(named: 'telefone'),
          senha: any(named: 'senha'),
          perfil: any(named: 'perfil'),
          aceitePrivacidadeVersao: any(named: 'aceitePrivacidadeVersao'),
          aceiteTermoUsoVersao: any(named: 'aceiteTermoUsoVersao'),
          planoId: any(named: 'planoId'),
        ));
  });

  testWidgets('produtor: envia perfil e as versoes vigentes do aviso e do termo', (tester) async {
    await abrir(tester);
    await preencher(tester);
    await marcarAceite(tester);
    await tester.tap(find.byKey(const Key('register_criar')));
    await tester.pumpAndSettle();

    verify(() => conta.registrar(
          nome: 'Maria Produtora',
          email: 'maria@x.com',
          telefone: '49999990000',
          senha: 'senha-forte-123',
          perfil: 'produtor',
          aceitePrivacidadeVersao: '2026-12-03',
          aceiteTermoUsoVersao: '2026-12-05',
        )).called(1);
    expect(find.text('TELA LOGIN'), findsOneWidget);
  });

  testWidgets('tecnico: o cartao "Sou tecnico" muda o perfil enviado', (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const Key('perfil_tecnico')));
    await tester.pump();
    expect(find.text('Criar conta de técnico'), findsOneWidget);
    expect(find.byKey(const Key('register_ver_planos')), findsNothing);
    await preencher(tester);
    await marcarAceite(tester);
    await tester.tap(find.byKey(const Key('register_criar')));
    await tester.pumpAndSettle();

    verify(() => conta.registrar(
          nome: any(named: 'nome'),
          email: any(named: 'email'),
          telefone: any(named: 'telefone'),
          senha: any(named: 'senha'),
          perfil: 'tecnico',
          aceitePrivacidadeVersao: '2026-12-03',
          aceiteTermoUsoVersao: '2026-12-05',
        )).called(1);
  });

  testWidgets('erro do servidor aparece na tela e nao navega', (tester) async {
    registrarStub(() async => throw const ServerException(code: 'EMAIL_EXISTS', message: 'x', statusCode: 409));
    await abrir(tester);
    await preencher(tester);
    await marcarAceite(tester);
    await tester.tap(find.byKey(const Key('register_criar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('register_erro_envio')), findsOneWidget);
    expect(find.text('TELA LOGIN'), findsNothing);
  });

  testWidgets('produtor ve os planos e precos sob demanda', (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const Key('register_ver_planos')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('register_planos')), findsOneWidget);
    expect(find.textContaining('49,90/mês'), findsOneWidget);
  });

  testWidgets('o link abre o aviso de privacidade vigente', (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const Key('register_ler_aviso')));
    await tester.pumpAndSettle();

    expect(find.text('Quem somos'), findsOneWidget);
    expect(find.text('Encarregado: dpo@egranja.test'), findsOneWidget);
    await tester.tap(find.byKey(const Key('aviso_fechar')));
    await tester.pumpAndSettle();
    expect(find.text('Quem somos'), findsNothing);
  });

  testWidgets('o link abre o termo de uso vigente', (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const Key('ler_termo')));
    await tester.pumpAndSettle();
    expect(find.text('Objeto'), findsOneWidget);
    await tester.tap(find.byKey(const Key('termo_fechar')));
    await tester.pumpAndSettle();
    expect(find.text('Objeto'), findsNothing);
  });
}
