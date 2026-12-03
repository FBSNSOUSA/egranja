import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

class MockAuthService extends Mock implements AuthService {}

const _user = User(id: 'u1', nome: 'Joao', tipo: 'produtor');

void main() {
  group('checkAuth no boot [FLT-004]', () {
    test('usa o status checking enquanto verifica', () async {
      final repo = MockAuthRepository();
      final completer = Completer<bool>();
      when(() => repo.isAuthenticated()).thenAnswer((_) => completer.future);
      when(() => repo.getCurrentUser()).thenAnswer((_) async => _user);
      final notifier = AuthNotifier(repository: repo);

      final future = notifier.checkAuth();
      expect(notifier.state.status, AuthStatus.checking);

      completer.complete(true);
      await future;
      expect(notifier.state.status, AuthStatus.authenticated);
      expect(notifier.state.user, _user);
    });
  });

  group('sessao expirada [FLT-002]', () {
    test('forceLogout volta para unauthenticated com aviso', () {
      final notifier = AuthNotifier(repository: MockAuthRepository());
      notifier.state =
          const AuthState(status: AuthStatus.authenticated, user: _user);

      notifier.forceLogout();

      expect(notifier.state.status, AuthStatus.unauthenticated);
      expect(notifier.state.user, isNull);
      expect(notifier.state.errorMessage, contains('expirou'));
    });

    test('evento sessionExpired do AuthService desloga o AuthNotifier',
        () async {
      final service = MockAuthService();
      final events = StreamController<AuthEvent>.broadcast();
      when(() => service.events).thenAnswer((_) => events.stream);

      final container = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(service),
        authRepositoryProvider.overrideWithValue(MockAuthRepository()),
      ]);
      addTearDown(container.dispose);

      final notifier = container.read(authNotifierProvider.notifier);
      notifier.state =
          const AuthState(status: AuthStatus.authenticated, user: _user);

      events.add(AuthEvent.sessionExpired);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(authNotifierProvider).status,
          AuthStatus.unauthenticated);
      await events.close();
    });
  });
}
