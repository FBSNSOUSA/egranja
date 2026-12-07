import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/router/route_guard.dart';
import 'package:egranja_flutter/core/widgets/splash_screen.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

const _produtor = User(id: 'p1', nome: 'Produtor', tipo: 'produtor');
const _tecnico = User(id: 't1', nome: 'Tecnico', tipo: 'tecnico');
const _admin = User(id: 'a1', nome: 'Admin', tipo: 'admin');

String? _redirect(AuthState auth, String uriString) {
  final uri = Uri.parse(uriString);
  return RouteGuard.redirect(auth: auth, location: uri.path, uri: uri);
}

void main() {
  group('RouteGuard.redirect [FLT-004]', () {
    test('verificando sessao: deep link vai para o splash com from', () {
      expect(
        _redirect(const AuthState(status: AuthStatus.checking), '/lotes/123'),
        '/splash?from=%2Flotes%2F123',
      );
      expect(_redirect(const AuthState(), '/'), '/splash');
    });

    test('verificando sessao: o proprio splash nao redireciona', () {
      expect(
        _redirect(const AuthState(status: AuthStatus.checking),
            '/splash?from=/lotes/1'),
        isNull,
      );
    });

    test('sem sessao: rota protegida vai para o login preservando o destino',
        () {
      expect(
        _redirect(const AuthState(status: AuthStatus.unauthenticated),
            '/lotes/123?aba=racao'),
        '/login?from=%2Flotes%2F123%3Faba%3Dracao',
      );
    });

    test('sem sessao: splash repassa o from para o login', () {
      expect(
        _redirect(const AuthState(status: AuthStatus.unauthenticated),
            '/splash?from=%2Flotes%2F9'),
        '/login?from=%2Flotes%2F9',
      );
    });

    test('sem sessao: rotas publicas ficam onde estao', () {
      const s = AuthState(status: AuthStatus.unauthenticated);
      expect(_redirect(s, '/login'), isNull);
      expect(_redirect(s, '/register'), isNull);
      expect(_redirect(s, '/forgot-password'), isNull);
      // Login em andamento (loading) nao tira o usuario da tela.
      expect(_redirect(const AuthState(status: AuthStatus.loading), '/login'),
          isNull);
    });

    test('autenticado: login/splash voltam ao destino original', () {
      const s = AuthState(status: AuthStatus.authenticated, user: _produtor);
      expect(_redirect(s, '/login?from=%2Flotes%2F123'), '/lotes/123');
      expect(_redirect(s, '/splash?from=%2Fchat'), '/chat');
      expect(_redirect(s, '/login'), '/');
    });

    test('autenticado: abrir /login ou /register leva ao início, não ao splash', () {
      for (final u in [_produtor, _tecnico]) {
        final s = AuthState(status: AuthStatus.authenticated, user: u);
        expect(_redirect(s, '/login'), '/');
        expect(_redirect(s, '/register'), '/');
        expect(_redirect(s, '/forgot-password'), '/');
      }
    });

    test('from externo ou de rota publica e ignorado (open redirect)', () {
      const s = AuthState(status: AuthStatus.authenticated, user: _produtor);
      expect(_redirect(s, '/login?from=https://malicioso.com'), '/');
      expect(_redirect(s, '/login?from=//malicioso.com'), '/');
      expect(_redirect(s, '/login?from=%2Flogin'), '/');
    });

    test('guard por perfil: produtor nao abre /produtores', () {
      expect(
        _redirect(
            const AuthState(status: AuthStatus.authenticated, user: _produtor),
            '/produtores'),
        '/',
      );
      expect(
        _redirect(
            const AuthState(status: AuthStatus.authenticated, user: _tecnico),
            '/produtores'),
        isNull,
      );
      // admin nao ve dados de granja: a tela dependeria de /tecnico/lotes (403)
      expect(
        _redirect(
            const AuthState(status: AuthStatus.authenticated, user: _admin),
            '/produtores'),
        '/',
      );
    });

    test('autenticado em rota comum segue', () {
      expect(
        _redirect(
            const AuthState(status: AuthStatus.authenticated, user: _produtor),
            '/lotes/1'),
        isNull,
      );
    });
  });

  group('reload/deep link com checkAuth (widget)', () {
    testWidgets('mostra o splash e depois abre o deep link autenticado',
        (tester) async {
      final auth = StateController<AuthState>(const AuthState());
      final router = GoRouter(
        initialLocation: '/lotes/42',
        refreshListenable: _Listenable(auth),
        redirect: (context, state) => RouteGuard.redirect(
            auth: auth.state, location: state.matchedLocation, uri: state.uri),
        routes: [
          GoRoute(
              path: '/splash', builder: (_, _) => const SplashScreen()),
          GoRoute(
              path: '/login',
              builder: (_, _) => const Text('LOGIN', key: Key('login'))),
          GoRoute(path: '/', builder: (_, _) => const Text('HOME')),
          GoRoute(
              path: '/lotes/:id',
              builder: (_, s) => Text('LOTE ${s.pathParameters['id']}')),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      expect(find.byKey(const Key('splash_screen')), findsOneWidget);

      auth.state = const AuthState(
          status: AuthStatus.authenticated, user: _produtor);
      await tester.pumpAndSettle();

      expect(find.text('LOTE 42'), findsOneWidget);
    });

    testWidgets('sem sessao vai para o login', (tester) async {
      final auth = StateController<AuthState>(const AuthState());
      final router = GoRouter(
        initialLocation: '/lotes/42',
        refreshListenable: _Listenable(auth),
        redirect: (context, state) => RouteGuard.redirect(
            auth: auth.state, location: state.matchedLocation, uri: state.uri),
        routes: [
          GoRoute(
              path: '/splash', builder: (_, _) => const SplashScreen()),
          GoRoute(
              path: '/login',
              builder: (_, _) => const Text('LOGIN', key: Key('login'))),
          GoRoute(
              path: '/lotes/:id',
              builder: (_, s) => Text('LOTE ${s.pathParameters['id']}')),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      auth.state = const AuthState(status: AuthStatus.unauthenticated);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('login')), findsOneWidget);
      expect(router.routerDelegate.currentConfiguration.uri.toString(),
          '/login?from=%2Flotes%2F42');
    });
  });
}

class _Listenable extends ChangeNotifier {
  _Listenable(StateController<AuthState> c) {
    c.addListener((_) => notifyListeners(), fireImmediately: false);
  }
}
