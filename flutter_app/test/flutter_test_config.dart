import 'dart:async';

import 'package:egranja_flutter/core/di/provider_cache.dart';

/// Configuração global dos testes (carregada automaticamente pelo
/// `flutter test`).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Sem cache de providers de tela: evita timers pendentes ao fim dos
  // widget tests. O cache é testado em provider_cache_test.dart.
  ProviderCacheConfig.screenCache = Duration.zero;
  await testMain();
}
