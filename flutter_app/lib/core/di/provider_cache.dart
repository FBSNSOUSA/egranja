import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';

/// Id do usuário logado (ou `null`). Providers com dados do usuário
/// assistem a este provider e são recriados na troca de usuário, para nunca
/// mostrar dados de A para B no mesmo aparelho. [FLT-006]
final currentUserIdProvider = Provider<String?>((ref) {
  return ref.watch(authNotifierProvider.select((s) => s.user?.id));
});

/// Configuração do cache curto dos providers de tela.
class ProviderCacheConfig {
  ProviderCacheConfig._();

  /// Quanto tempo um provider de tela fica vivo depois que a última tela
  /// deixa de ouvi-lo. `Duration.zero` desliga o cache (usado nos testes,
  /// em `test/flutter_test_config.dart`, para não deixar timers pendentes).
  static Duration screenCache = const Duration(minutes: 2);
}

/// Política de vida dos providers de tela (`autoDispose`). [FLT-006]
extension ProviderCache on Ref<Object?> {
  /// Amarra o provider ao usuário logado: troca de usuário ou logout
  /// recriam o estado.
  void scopeToUser() {
    watch(currentUserIdProvider);
  }

  /// Para providers `autoDispose`: mantém o estado vivo por
  /// [ProviderCacheConfig.screenCache] depois que a última tela deixa de
  /// ouvir (ex.: trocar de aba e voltar sem refazer a busca). Depois disso o
  /// provider é descartado. Também amarra ao usuário ([scopeToUser]).
  ///
  /// Não use em providers com polling: eles devem parar assim que a tela
  /// sai (sem cache).
  void cacheForScreen() {
    scopeToUser();
    final duration = ProviderCacheConfig.screenCache;
    if (duration == Duration.zero) return;
    final link = keepAlive();
    Timer? timer;
    onCancel(() {
      timer?.cancel();
      timer = Timer(duration, link.close);
    });
    onResume(() => timer?.cancel());
    onDispose(() => timer?.cancel());
  }
}
