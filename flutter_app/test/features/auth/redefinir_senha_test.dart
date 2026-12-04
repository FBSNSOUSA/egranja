import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/router/route_guard.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/auth/presentation/screens/redefinir_senha_screen.dart';

class _MockAuthService extends Mock implements AuthService {}

/// Redefinir senha pelo link do e-mail (rota publica com token).
void main() {
  group('RouteGuard', () {
    for (final status in [AuthStatus.checking, AuthStatus.unauthenticated, AuthStatus.authenticated]) {
      test('/redefinir-senha abre com status $status, sem perder o token', () {
        final uri = Uri.parse('/redefinir-senha?token=abc');
        expect(RouteGuard.redirect(auth: AuthState(status: status), location: uri.path, uri: uri), isNull);
      });
    }
  });

  group('RedefinirSenhaScreen', () {
    late _MockAuthService auth;

    Future<void> abrir(WidgetTester tester, String token) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [authServiceProvider.overrideWithValue(auth)],
        child: MaterialApp(home: RedefinirSenhaScreen(token: token)),
      ));
    }

    setUp(() => auth = _MockAuthService());

    testWidgets('sem token mostra link invalido', (tester) async {
      await abrir(tester, '');
      expect(find.textContaining('Link inválido'), findsOneWidget);
      expect(find.byKey(const Key('reset_salvar')), findsNothing);
    });

    testWidgets('valida tamanho e confirmacao antes de enviar', (tester) async {
      await abrir(tester, 'tok');
      await tester.enterText(find.byKey(const Key('reset_senha')), 'curta');
      await tester.tap(find.byKey(const Key('reset_salvar')));
      await tester.pump();
      expect(find.text('A senha precisa de pelo menos 8 caracteres.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('reset_senha')), 'NovaSenha@2026');
      await tester.enterText(find.byKey(const Key('reset_confirma')), 'Outra@2026');
      await tester.tap(find.byKey(const Key('reset_salvar')));
      await tester.pump();
      expect(find.text('As senhas não conferem.'), findsOneWidget);
      verifyNever(() => auth.resetPassword(any(), any()));
    });

    testWidgets('token expirado mostra a mensagem do servidor', (tester) async {
      when(() => auth.resetPassword('tok', 'NovaSenha@2026')).thenThrow(
          const ServerException(message: 'Token de redefinicao invalido ou expirado.', statusCode: 400));
      await abrir(tester, 'tok');
      await tester.enterText(find.byKey(const Key('reset_senha')), 'NovaSenha@2026');
      await tester.enterText(find.byKey(const Key('reset_confirma')), 'NovaSenha@2026');
      await tester.tap(find.byKey(const Key('reset_salvar')));
      await tester.pumpAndSettle();
      verify(() => auth.resetPassword('tok', 'NovaSenha@2026')).called(1);
      expect(find.text('Token de redefinicao invalido ou expirado.'), findsOneWidget);
    });
  });
}
