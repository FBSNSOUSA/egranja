import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/finalizar_lote_screen.dart';
import 'package:egranja_flutter/features/operacional/data/operacional_api.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';

import '../../helpers/offline_test_helpers.dart';

class _Api implements OperacionalApi {
  _Api(this.resumo);

  final Object resumo;

  @override
  Future<Map<String, dynamic>> resumoRomaneios(String loteId) async {
    if (resumo is Exception) throw resumo as Exception;
    return resumo as Map<String, dynamic>;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// I2 / D22: a tela de fechamento vem preenchida pelos romaneios do lote.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Object resumo) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [...offlineOverrides(store), operacionalApiProvider.overrideWithValue(_Api(resumo))],
      child: const MaterialApp(home: Scaffold(body: FinalizarLoteScreen(loteId: 'L1'))),
    ));
    await tester.pumpAndSettle();
  }

  String texto(WidgetTester tester, String key) =>
      tester.widget<TextFormField>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextFormField))).controller!.text;

  testWidgets('com romaneios, aves e peso entregues ja vem preenchidos', (tester) async {
    await pump(tester, {
      'totais': {'romaneios': 2, 'aves_entregues': 19950, 'peso_entregue_g': 52341500},
      'sugestao_fechamento': {'aves_entregues': 19950, 'peso_entregue_g': 52341500},
    });
    expect(texto(tester, 'finalizar_aves'), '19950');
    expect(texto(tester, 'finalizar_peso'), '52.341,5');
    expect(find.byKey(const Key('finalizar_romaneio_aviso')), findsOneWidget);
    expect(find.textContaining('2 romaneio(s)'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('sem romaneio, os campos ficam vazios', (tester) async {
    await pump(tester, {
      'totais': {'romaneios': 0, 'aves_entregues': 0, 'peso_entregue_g': 0},
      'sugestao_fechamento': {'aves_entregues': 0, 'peso_entregue_g': 0},
    });
    expect(texto(tester, 'finalizar_aves'), isEmpty);
    expect(texto(tester, 'finalizar_peso'), isEmpty);
    expect(find.byKey(const Key('finalizar_romaneio_aviso')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('offline: segue com a digitacao manual', (tester) async {
    await pump(tester, Exception('sem rede'));
    expect(texto(tester, 'finalizar_aves'), isEmpty);
    expect(find.byKey(const Key('finalizar_romaneio_aviso')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
