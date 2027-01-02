import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:egranja_flutter/core/widgets/app_shell.dart';

/// O menu (☰) sumia ao voltar para uma tela raiz: durante o build do shell
/// o Navigator interno ainda guardava a pilha antiga e `canPop()` dizia sim.
/// `AppShell.temTelaEmpilhada` lê o endereço atual, que já está certo.
void main() {
  testWidgets('ao voltar do lote para o início não há tela empilhada', (tester) async {
    final leituras = <String, bool>{};
    late GoRouter router;
    router = GoRouter(
      routes: [
        ShellRoute(
          builder: (context, state, child) {
            final nome = state.topRoute?.name ?? '';
            leituras[nome] = AppShell.temTelaEmpilhada(
                GoRouter.of(context).routerDelegate.currentConfiguration);
            return Scaffold(body: child);
          },
          routes: [
            GoRoute(path: '/', name: 'home', builder: (_, __) => const Text('início')),
            GoRoute(path: '/lotes/:id', name: 'lote', builder: (_, __) => const Text('lote')),
          ],
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    expect(leituras['home'], isFalse);

    router.push('/lotes/7');
    await tester.pumpAndSettle();
    expect(leituras['lote'], isTrue, reason: 'lote empilhado mostra a seta');

    leituras.clear();
    router.pop();
    await tester.pumpAndSettle();
    expect(leituras['home'], isFalse, reason: 'de volta ao início, fica o menu ☰');
  });
}
