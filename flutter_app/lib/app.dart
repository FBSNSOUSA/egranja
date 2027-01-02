import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_config.dart';
import 'core/router/app_router.dart';
import 'core/sync/sync_state.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/providers/auth_provider.dart';

/// Widget raiz da Granjex.
///
/// No boot verifica a sessão salva ([AuthNotifier.checkAuth]); enquanto isso
/// o router mostra o splash, inclusive no reload e em deep links da web.
/// [FLT-004]
class EGranjaApp extends ConsumerStatefulWidget {
  const EGranjaApp({super.key});

  @override
  ConsumerState<EGranjaApp> createState() => _EGranjaAppState();
}

class _EGranjaAppState extends ConsumerState<EGranjaApp> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final notifier = ref.read(authNotifierProvider.notifier);
      if (ref.read(authNotifierProvider).status == AuthStatus.initial) {
        notifier.checkAuth();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Instância estável: mudanças de auth só reavaliam o redirect
    // (refreshListenable), sem recriar o router.
    final router = ref.read(goRouterProvider);
    // Mantém o sync vivo desde o boot: sem isso o primeiro pull só acontecia ao abrir
    // a tela inicial, e um link direto ou F5 numa tela offline-first (galpões,
    // cloro, ciclo...) mostrava a lista vazia.
    ref.listen(syncProvider, (_, _) {});
    return MaterialApp.router(
      title: 'Granjex',
      theme: AppTheme.lightTheme,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        var mq = MediaQuery.of(context);
        if (AppConfig.disableAnimations) mq = mq.copyWith(disableAnimations: true);
        // Fonte do sistema: respeitada (nunca travada em 1.0), com teto em
        // [kEscalaTextoMaxima]. Acima disso, num celular de 360–390 dp, os
        // números grandes e os botões de uma linha perdem mais do que ganham.
        // As telas do produtor são testadas também em 2.0 (sem o teto).
        final escala = AppConfig.escalaTextoDebug;
        if (escala != null) mq = mq.copyWith(textScaler: TextScaler.linear(escala));
        return MediaQuery(
          data: mq,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: kEscalaTextoMaxima,
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
