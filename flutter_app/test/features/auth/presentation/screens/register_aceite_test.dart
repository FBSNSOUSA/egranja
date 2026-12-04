import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/auth/presentation/screens/register_screen.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

void main() {
  late MockAuthRepository repo;
  late MockPrivacidadeApi api;

  setUp(() {
    repo = MockAuthRepository();
    api = MockPrivacidadeApi();
    when(() => repo.isAuthenticated()).thenAnswer((_) async => false);
    when(() => api.fetchAviso()).thenAnswer((_) async => const AvisoPrivacidade(
          versao: '2026-12-03',
          titulo: 'Aviso',
          secoes: [SecaoAviso(titulo: 'Quem somos', texto: 'Texto.')],
          encarregadoEmail: 'dpo@egranja.test',
        ));
    when(() => repo.register(
          nome: any(named: 'nome'),
          email: any(named: 'email'),
          telefone: any(named: 'telefone'),
          senha: any(named: 'senha'),
          tipo: any(named: 'tipo'),
          aceitePrivacidadeVersao: any(named: 'aceitePrivacidadeVersao'),
        )).thenAnswer((_) async => 'Conta criada com sucesso!');
  });

  Widget app() => ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(repo),
          privacidadeApiProvider.overrideWithValue(api),
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(routes: [
            GoRoute(path: '/', builder: (_, _) => const RegisterScreen()),
            GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('TELA LOGIN'))),
          ]),
        ),
      );

  Future<void> preencher(WidgetTester tester) async {
    final campos = find.byType(TextFormField);
    await tester.enterText(campos.at(0), 'Maria Produtora');
    await tester.enterText(campos.at(1), 'maria@x.com');
    await tester.enterText(campos.at(2), '49999990000');
    await tester.enterText(campos.at(3), 'senha-forte-123');
    await tester.enterText(campos.at(4), 'senha-forte-123');
  }

  testWidgets('sem marcar o aceite, o cadastro nao e enviado', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await preencher(tester);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Criar Conta'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('register_erro_aceite')), findsOneWidget);
    verifyNever(() => repo.register(
          nome: any(named: 'nome'),
          email: any(named: 'email'),
          telefone: any(named: 'telefone'),
          senha: any(named: 'senha'),
          tipo: any(named: 'tipo'),
          aceitePrivacidadeVersao: any(named: 'aceitePrivacidadeVersao'),
        ));
  });

  testWidgets('aceitando, o cadastro envia a versao vigente do aviso', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await preencher(tester);
    await tester.tap(find.descendant(of: find.byKey(const Key('register_aceite_privacidade')), matching: find.byType(Checkbox)));
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Criar Conta'));
    await tester.pumpAndSettle();

    verify(() => repo.register(
          nome: 'Maria Produtora',
          email: 'maria@x.com',
          telefone: '49999990000',
          senha: 'senha-forte-123',
          tipo: 'produtor',
          aceitePrivacidadeVersao: '2026-12-03',
        )).called(1);
    expect(find.text('TELA LOGIN'), findsOneWidget);
  });

  testWidgets('o link abre o aviso de privacidade vigente', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('register_ler_aviso')));
    await tester.pumpAndSettle();

    expect(find.text('Quem somos'), findsOneWidget);
    expect(find.text('Encarregado: dpo@egranja.test'), findsOneWidget);
    await tester.tap(find.byKey(const Key('aviso_fechar')));
    await tester.pumpAndSettle();
    expect(find.text('Quem somos'), findsNothing);
  });
}
