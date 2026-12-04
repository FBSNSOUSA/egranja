import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_consumo_agua_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_consumo_screen.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Widget tests dos formularios de registro diario com virgula decimal
/// [UX-001] e gravacao offline-first [SYNC-001]: sem rede, o registro fica
/// no aparelho com o valor certo na fila de envio.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget form) async {
    // A tela fecha (context.pop) depois de salvar: precisa de um GoRouter.
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('inicio'))),
      GoRoute(path: '/form', builder: (_, _) => Scaffold(body: form)),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: offlineOverrides(store),
      child: MaterialApp.router(routerConfig: router),
    ));
    router.push('/form');
    await tester.pumpAndSettle();
  }

  // Desmonta a árvore e deixa o Drift encerrar os streams (timers internos).
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText?.startsWith(label) == true);

  Future<List<Map<String, dynamic>>> payloads(WidgetTester tester) async {
    final ops = await tester.runAsync(() => store.outbox('u1'));
    return ops!.map((o) => jsonDecode(o.payloadJson!) as Map<String, dynamic>).toList();
  }

  testWidgets('consumo de racao: "12,5" kg fica no aparelho como 12.5', (tester) async {
    await pump(tester, const NovoConsumoScreen(loteId: 'lote-1'));

    await tester.enterText(field('Quantidade'), '12,5');
    await tester.tap(find.text('Salvar Consumo'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    // Validacao aceitou a virgula (antes: "Quantidade invalida").
    expect(find.textContaining('inválid'), findsNothing);
    final sent = await payloads(tester);
    expect(sent.single['quantidade_kg'], 12.5);
    expect(sent.single['lote_id'], 'lote-1');
    // Nada de "nao salvou" nem de "sucesso" sem envio.
    expect(find.textContaining('NÃO foi salvo'), findsNothing);
    expect(find.textContaining('com sucesso'), findsNothing);
    expect(find.text('inicio'), findsOneWidget, reason: 'salvou e fechou');
    await finish(tester);
  });

  testWidgets('consumo de agua: ponto digitado vira virgula e 1500,75 L', (tester) async {
    await pump(tester, const NovoConsumoAguaScreen(loteId: 'lote-1'));

    await tester.enterText(field('Quantidade'), '1500.75');
    final text = tester.widget<TextField>(field('Quantidade')).controller!.text;
    expect(text, '1500,75');

    await tester.tap(find.textContaining('Salvar'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect((await payloads(tester)).single['quantidade_litros'], 1500.75);
    await finish(tester);
  });

  testWidgets('formato estrangeiro (1,234.5) nao e gravado', (tester) async {
    await pump(tester, const NovoConsumoScreen(loteId: 'lote-1'));

    // O formatador impede o segundo separador; o texto fica "1,234".
    await tester.enterText(field('Quantidade'), '1,234.5');
    await tester.tap(find.text('Salvar Consumo'));
    await tester.pumpAndSettle();

    expect(await payloads(tester), isEmpty);
    await finish(tester);
  });
}
