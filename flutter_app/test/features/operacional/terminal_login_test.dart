import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/terminal/data/terminal_api.dart';
import 'package:egranja_flutter/features/terminal/presentation/providers/terminal_provider.dart';
import 'package:egranja_flutter/features/terminal/presentation/screens/terminal_screen.dart';

class _FakeTerminalApi implements TerminalApi {
  final chamadas = <List<String>>[];
  Object? erro;

  @override
  Future<List<OperadorTerminal>> operadores(String chave) async =>
      const [OperadorTerminal(usuarioId: 'u-maria', nome: 'Maria'), OperadorTerminal(usuarioId: 'u-jose', nome: 'José')];

  @override
  Future<LoginTerminal> login(String chave, String usuarioId, String pin) async {
    chamadas.add([chave, usuarioId, pin]);
    if (erro != null) throw erro!;
    return LoginTerminal(
      accessToken: 't',
      usuario: User(id: usuarioId, nome: 'Maria', tipo: 'terminal'),
      galpaoId: 'GP1',
      granjaId: 'G1',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthNotifier {
  _Auth() : super(repository: _NaoUsado());

  User? entrou;

  @override
  void entrarComoTerminal(User user) => entrou = user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NaoUsado extends Mock implements AuthRepository {}

void main() {
  late _FakeTerminalApi api;
  late _Auth auth;

  setUp(() {
    api = _FakeTerminalApi();
    auth = _Auth();
  });

  Future<void> pump(WidgetTester tester, {String? chave = 'chave-do-tablet-0123456789'}) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const TerminalScreen()),
      GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('login'))),
      GoRoute(path: '/terminal/registro', builder: (_, _) => const Scaffold(body: Text('registro'))),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        terminalApiProvider.overrideWithValue(api),
        terminalChaveProvider.overrideWith((ref) async => chave),
        authNotifierProvider.overrideWith((ref) => auth),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> pin(WidgetTester tester, String digitos) async {
    for (final d in digitos.split('')) {
      await tester.tap(find.byKey(Key('tecla_$d')));
      await tester.pump();
    }
  }

  testWidgets('tablet sem chave pede o cadastro', (tester) async {
    await pump(tester, chave: null);
    expect(find.byKey(const Key('terminal_chave')), findsOneWidget);
    expect(find.byKey(const Key('terminal_salvar_chave')), findsOneWidget);
  });

  testWidgets('escolhe o operador, digita o PIN e entra no registro', (tester) async {
    await pump(tester);
    expect(find.text('Maria'), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('terminal_operador_u-maria'))).height, greaterThanOrEqualTo(48));

    await tester.tap(find.byKey(const Key('terminal_operador_u-maria')));
    await tester.pumpAndSettle();
    // PIN curto demais nao habilita o botao
    await pin(tester, '12');
    expect(tester.widget<FilledButton>(find.byKey(const Key('pin_entrar'))).onPressed, isNull);
    await pin(tester, '34');
    await tester.tap(find.byKey(const Key('pin_entrar')));
    await tester.pumpAndSettle();

    expect(api.chamadas.single, ['chave-do-tablet-0123456789', 'u-maria', '1234']);
    expect(auth.entrou?.tipo, 'terminal');
    expect(find.text('registro'), findsOneWidget);
  });

  testWidgets('PIN errado mostra a mensagem e fica na tela', (tester) async {
    api.erro = const AuthException(code: 'PIN_INVALIDO', message: 'Operador ou PIN inválido.');
    await pump(tester);
    await tester.tap(find.byKey(const Key('terminal_operador_u-jose')));
    await tester.pumpAndSettle();
    await pin(tester, '9999');
    await tester.tap(find.byKey(const Key('pin_entrar')));
    await tester.pumpAndSettle();
    expect(find.text('Operador ou PIN inválido.'), findsOneWidget);
    expect(auth.entrou, isNull);
    expect(find.text('registro'), findsNothing);
  });

  testWidgets('PIN bloqueado mostra o aviso do servidor', (tester) async {
    api.erro = const ServerException(code: 'PIN_BLOQUEADO', message: 'PIN bloqueado por tentativas erradas. Tente de novo mais tarde.', statusCode: 429);
    await pump(tester);
    await tester.tap(find.byKey(const Key('terminal_operador_u-maria')));
    await tester.pumpAndSettle();
    await pin(tester, '0000');
    await tester.tap(find.byKey(const Key('pin_entrar')));
    await tester.pumpAndSettle();
    expect(find.textContaining('PIN bloqueado'), findsOneWidget);
  });

  testWidgets('sem internet explica que o PIN so e conferido online', (tester) async {
    api.erro = const NetworkException();
    await pump(tester);
    await tester.tap(find.byKey(const Key('terminal_operador_u-maria')));
    await tester.pumpAndSettle();
    await pin(tester, '1234');
    await tester.tap(find.byKey(const Key('pin_entrar')));
    await tester.pumpAndSettle();
    expect(find.textContaining('só é conferido com internet'), findsOneWidget);
  });
}
