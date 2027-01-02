import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/ajuda/domain/manual.dart';
import 'package:egranja_flutter/features/ajuda/presentation/ajuda_screen.dart';
import 'package:egranja_flutter/features/ajuda/presentation/dica_primeira_vez.dart';
import 'package:egranja_flutter/features/ajuda/presentation/manual_screen.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/config/presentation/providers/whatsapp_config_provider.dart';

class _MockAuthRepo extends Mock implements AuthRepository {}

class _Auth extends AuthNotifier {
  _Auth() : super(repository: _MockAuthRepo()) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: User(id: 'u1', login: 'p', nome: 'João', tipo: 'produtor'),
    );
  }
}

class _WhatsApp extends WhatsAppConfigNotifier {
  _WhatsApp(String phone) {
    state = WhatsAppConfigState(phone: phone);
  }
}

/// D143: dicas de primeira vez, menu Ajuda com o tour e o manual.
void main() {
  group('dica de primeira vez', () {
    Widget app(PrimeiroUsoStore uso) => ProviderScope(
      overrides: [primeiroUsoStoreProvider.overrideWithValue(uso)],
      child: const MaterialApp(
        home: Scaffold(
          body: DicaPrimeiraVez(marca: MarcaPrimeiroUso.dicaMortalidade, texto: 'Conte as aves mortas de hoje.'),
        ),
      ),
    );

    testWidgets('aparece na primeira vez e some para sempre depois de "Entendi"', (t) async {
      final uso = PrimeiroUsoEmMemoria();
      await t.pumpWidget(app(uso));
      await t.pumpAndSettle();
      expect(find.text('Conte as aves mortas de hoje.'), findsOneWidget);

      await t.tap(find.text('Entendi'));
      await t.pumpAndSettle();
      expect(find.text('Conte as aves mortas de hoje.'), findsNothing);
      expect(uso.vistos, contains(MarcaPrimeiroUso.dicaMortalidade));

      // Abrir o formulário de novo: nada de dica.
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app(uso));
      await t.pumpAndSettle();
      expect(find.text('Conte as aves mortas de hoje.'), findsNothing);
    });

    testWidgets('sem acesso ao armazenamento não mostra (melhor que toda vez)', (t) async {
      await t.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: DicaPrimeiraVez(marca: MarcaPrimeiroUso.dicaPesagem, texto: 'Dica'),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Dica'), findsNothing);
    });
  });

  group('menu Ajuda', () {
    Future<GoRouter> abrir(WidgetTester t, PrimeiroUsoStore uso, {String whatsapp = '', double escala = 1}) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = escala;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('início')),
          ),
          GoRoute(path: '/ajuda', name: RouteNames.ajuda, builder: (_, _) => const AjudaScreen()),
          GoRoute(path: '/ajuda/manual', name: RouteNames.manual, builder: (_, _) => const ManualScreen()),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            primeiroUsoStoreProvider.overrideWithValue(uso),
            authNotifierProvider.overrideWith((ref) => _Auth()),
            whatsappConfigProvider.overrideWith((ref) => _WhatsApp(whatsapp)),
          ],
          child: MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
        ),
      );
      router.push('/ajuda');
      await t.pumpAndSettle();
      return router;
    }

    testWidgets('"Rever o tour" esquece as dicas e abre o tour de novo', (t) async {
      final uso = PrimeiroUsoEmMemoria({MarcaPrimeiroUso.tour, MarcaPrimeiroUso.dicaRacao});
      await abrir(t, uso);
      expect(find.text('Rever o tour'), findsOneWidget);
      expect(find.text('Manual de uso'), findsOneWidget);

      await t.tap(find.byKey(const Key('ajuda_tour')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('tour')), findsOneWidget);
      expect(find.text('As 3 ações do dia'), findsOneWidget);
      expect(uso.vistos, isEmpty, reason: 'dicas voltam a aparecer');

      // Passa pelos 4 cartões até "Começar".
      for (var i = 0; i < 3; i++) {
        await t.tap(find.byKey(const Key('tour_proximo')));
        await t.pumpAndSettle();
      }
      expect(find.text('Precisa de ajuda?'), findsOneWidget);
      expect(find.text('Começar'), findsOneWidget);
      await t.tap(find.byKey(const Key('tour_proximo')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('tour')), findsNothing);
      expect(find.byKey(const Key('ajuda')), findsOneWidget);
      expect(uso.vistos, contains(MarcaPrimeiroUso.tour));
    });

    testWidgets('sem número do técnico orienta a cadastrar; com número oferece o WhatsApp', (t) async {
      await abrir(t, PrimeiroUsoEmMemoria());
      expect(find.byKey(const Key('ajuda_whatsapp_cadastrar')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await abrir(t, PrimeiroUsoEmMemoria(), whatsapp: '5511999998888');
      expect(find.byKey(const Key('ajuda_whatsapp')), findsOneWidget);
    });

    testWidgets('fonte 1,6: itens da Ajuda sem estouro', (t) async {
      await abrir(t, PrimeiroUsoEmMemoria(), escala: 1.6);
      expect(t.takeException(), isNull);
      expect(find.text('Rever o tour'), findsOneWidget);
    });

    testWidgets('manual abre pela Ajuda e mostra as seções e os passos', (t) async {
      await abrir(t, PrimeiroUsoEmMemoria());
      await t.tap(find.byKey(const Key('ajuda_manual')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('manual')), findsOneWidget);
      expect(find.text('Primeiros passos'), findsOneWidget);
      expect(find.text('Mortalidade'), findsOneWidget);

      await t.tap(find.text('Primeiros passos'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('manual_secao_texto')), findsOneWidget);
      expect(find.textContaining('Vamos começar', findRichText: true), findsWidgets);
    });
  });

  group('manual', () {
    test('lê seções, passos, itens e dicas do Markdown', () {
      final m = Manual.ler('''
# Manual
Texto antes da primeira seção (fica fora do app).

## Mortalidade
Use todo dia.

1. Toque em **Mortalidade**.
2. Toque no +
   uma vez para cada ave.

- Item solto.

> Uma dica
> em duas linhas.

### Subtítulo
''');
      expect(m.titulo, 'Manual');
      expect(m.secoes.single.titulo, 'Mortalidade');
      final b = m.secoes.single.blocos;
      expect(b.map((x) => x.tipo), [
        TipoBloco.paragrafo,
        TipoBloco.passo,
        TipoBloco.passo,
        TipoBloco.item,
        TipoBloco.dica,
        TipoBloco.subtitulo,
      ]);
      expect(b[2].texto, 'Toque no + uma vez para cada ave.');
      expect(b[2].numero, 2);
      expect(b[4].texto, 'Uma dica em duas linhas.');
      expect(trechosComNegrito('Toque em **Salvar** agora'), [
        (texto: 'Toque em ', negrito: false),
        (texto: 'Salvar', negrito: true),
        (texto: ' agora', negrito: false),
      ]);
    });

    test('o manual do app é o mesmo de docs/manual e tem as seções pedidas', () {
      final app = File('assets/manual/manual_do_produtor.md').readAsStringSync();
      final docs = File('../docs/manual/MANUAL_DO_PRODUTOR.md').readAsStringSync();
      expect(app, docs, reason: 'copie docs/manual/MANUAL_DO_PRODUTOR.md para assets/manual/');
      final titulos = Manual.ler(app).secoes.map((s) => s.titulo).toList();
      expect(titulos, [
        'Primeiros passos',
        'Receber ração',
        'Pesagem',
        'Mortalidade',
        'Outros registros',
        'Trabalhar sem internet',
        'Fechar o lote e a ficha para a integradora',
        'Convites e técnico',
        'Dúvidas comuns',
      ]);
    });
  });
}
