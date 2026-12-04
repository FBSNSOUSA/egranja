import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/iot/domain/entities/sensor_data.dart';
import 'package:egranja_flutter/features/iot/presentation/providers/iot_dashboard_provider.dart';

class MockApiClient extends Mock implements ApiClient {}

class MockAuthRepository extends Mock implements AuthRepository {}

int _builds = 0;
final _screenProvider = StateProvider.autoDispose<int>((ref) {
  ref.cacheForScreen();
  _builds++;
  return 0;
});

void main() {
  tearDown(() {
    ProviderCacheConfig.screenCache = Duration.zero;
    _builds = 0;
  });

  group('cacheForScreen [FLT-006]', () {
    testWidgets('mantem o estado pelo tempo do cache e depois descarta',
        (tester) async {
      ProviderCacheConfig.screenCache = const Duration(seconds: 120);
      final container = ProviderContainer(overrides: [
        authNotifierProvider.overrideWith(
            (_) => AuthNotifier(repository: MockAuthRepository())),
      ]);
      addTearDown(container.dispose);

      final sub = container.listen(_screenProvider, (_, _) {});
      container.read(_screenProvider.notifier).state = 7;
      sub.close();

      await tester.pump(const Duration(seconds: 60));
      expect(container.read(_screenProvider), 7, reason: 'ainda em cache');
      expect(_builds, 1);

      // Sem ouvintes de novo: o timer recomeça e vence.
      await tester.pump(const Duration(seconds: 121));
      expect(container.read(_screenProvider), 0, reason: 'recriado');
      expect(_builds, 2);
    });

    testWidgets('troca de usuario recria o estado', (tester) async {
      ProviderCacheConfig.screenCache = const Duration(minutes: 5);
      final container = ProviderContainer(overrides: [
        authNotifierProvider.overrideWith(
            (_) => AuthNotifier(repository: MockAuthRepository())),
      ]);
      addTearDown(container.dispose);

      final sub = container.listen(_screenProvider, (_, _) {});
      container.read(_screenProvider.notifier).state = 7;

      container.read(authNotifierProvider.notifier).state = const AuthState(
        status: AuthStatus.authenticated,
        user: User(id: 'outro', nome: 'B', tipo: 'produtor'),
      );
      await tester.pump();

      expect(container.read(_screenProvider), 0);
      sub.close();
      container.dispose();
      await tester.pump(const Duration(minutes: 6));
    });
  });

  // P2-C: o dashboard usa WebSocket; sem ele (aqui o ticket falha), consulta a
  // API a cada 60 s. Ao sair da tela, tudo para.
  testWidgets('fallback do IoT sem WebSocket para quando a tela sai [FLT-006]',
      (tester) async {
    final api = MockApiClient();
    when(() => api.apiGet<IoTLatestResponse>(any(),
            fromJson: any(named: 'fromJson')))
        .thenThrow(const NetworkException());
    when(() => api.apiPost<Map<String, dynamic>>(any(),
            fromJson: any(named: 'fromJson')))
        .thenThrow(const NetworkException());

    final container = ProviderContainer(overrides: [
      apiClientProvider.overrideWithValue(api),
      authNotifierProvider.overrideWith(
          (_) => AuthNotifier(repository: MockAuthRepository())),
    ]);
    addTearDown(container.dispose);

    final sub = container.listen(iotDashboardProvider('g1'), (_, _) {});
    final notifier = container.read(iotDashboardProvider('g1').notifier);
    notifier.startAutoRefresh();

    await tester.pump(const Duration(seconds: 61));
    verify(() => api.apiGet<IoTLatestResponse>(any(),
        fromJson: any(named: 'fromJson'))).called(1);

    // Usuario sai da tela.
    sub.close();
    await tester.pump(const Duration(seconds: 1));
    expect(container.exists(iotDashboardProvider('g1')), isFalse);
    expect(notifier.mounted, isFalse);

    await tester.pump(const Duration(minutes: 5));
    verifyNever(() => api.apiGet<IoTLatestResponse>(any(),
        fromJson: any(named: 'fromJson')));
  });
}
