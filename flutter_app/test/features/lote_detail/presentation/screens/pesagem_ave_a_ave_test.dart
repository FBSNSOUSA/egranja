import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Pesagem ave a ave (D24) pela entrada rápida: poucos toques, vírgula
/// decimal, resumo ao vivo e envio como `pesos_g`.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {ThemeData? theme}) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('inicio'))),
      GoRoute(path: '/form', builder: (_, _) => const Scaffold(body: NovaPesagemScreen(loteId: 'lote-1'))),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: offlineOverrides(store),
      child: MaterialApp.router(routerConfig: router, theme: theme),
    ));
    router.push('/form');
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> adicionar(WidgetTester tester, String peso) async {
    await tester.enterText(find.byKey(const Key('pesagem_ave_peso')), peso);
    await tester.tap(find.byKey(const Key('pesagem_ave_adicionar')));
    await tester.pumpAndSettle();
  }

  testWidgets('adiciona aves, mostra média pt-BR e remove uma', (tester) async {
    await pump(tester);
    expect(find.text('Nenhuma ave pesada ainda.'), findsOneWidget);

    await adicionar(tester, '2350,5');
    await adicionar(tester, '2400');
    await adicionar(tester, '2300');

    expect(find.text('3 aves pesadas · média 2.350 g'), findsOneWidget);
    expect(find.text('Ave 1: 2.350,5 g'), findsOneWidget);
    expect(find.text('Ave 2: 2.400 g'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('pesagem_ave_peso'))).controller!.text, isEmpty,
        reason: 'campo limpo para a próxima ave');
    // Alvos de toque.
    expect(tester.getSize(find.byKey(const Key('pesagem_ave_adicionar'))).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(find.byKey(const Key('pesagem_ave_remover_1'))).height, greaterThanOrEqualTo(48));

    await tester.tap(find.byKey(const Key('pesagem_ave_remover_2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 aves pesadas'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('peso em kg por engano e peso vazio mostram a correção', (tester) async {
    await pump(tester);
    await adicionar(tester, '2,3');
    expect(find.textContaining('Digite em gramas'), findsOneWidget);
    expect(find.text('Nenhuma ave pesada ainda.'), findsOneWidget);

    await adicionar(tester, '');
    expect(find.textContaining('Informe o peso da ave'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Enter no teclado adiciona a ave', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('pesagem_ave_peso')), '1800');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 ave pesada'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('salvar envia pesos_g ave a ave para a fila', (tester) async {
    await pump(tester);
    await adicionar(tester, '2350');
    await adicionar(tester, '2400');
    await adicionar(tester, '2300');

    await tester.ensureVisible(find.byKey(const Key('pesagem_salvar')));
    await tester.tap(find.byKey(const Key('pesagem_salvar')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    final ops = await tester.runAsync(() => store.outbox('u1'));
    expect(ops, isNotEmpty);
    final p = jsonDecode(ops!.first.payloadJson!) as Map<String, dynamic>;
    expect(p['pesos_g'], [2350, 2400, 2300]);
    expect(p['metodo'], 'ave_a_ave');
    await finish(tester);
  });

  testWidgets('com o tema do app o campo de peso e o botao Adicionar tem largura propria', (tester) async {
    // O tema dos botoes tem largura minima infinita; sem largura propria o Row
    // nao se resolve e o card inteiro some da tela.
    await pump(tester, theme: AppTheme.lightTheme);
    final campo = tester.getSize(find.byKey(const Key('pesagem_ave_peso')));
    final botao = tester.getSize(find.byKey(const Key('pesagem_ave_adicionar')));
    expect(campo.width, greaterThan(100));
    expect(botao.width, lessThan(300));
    expect(tester.takeException(), isNull);
    await finish(tester);
  });
}
