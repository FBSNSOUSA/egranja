import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Mortalidade com a fonte no teto do app (1,6) e as fontes reais da marca
/// (a fonte de teste, Ahem, é bem mais larga e quebraria todos os nomes): os
/// 4 contadores têm respiro acima do Salvar e a data aparece sem rolar.
/// Arquivo separado porque as fontes carregadas valem para o arquivo todo.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUpAll(() async {
    Future<ByteData> asset(String f) async =>
        ByteData.sublistView(Uint8List.fromList(File('assets/fonts/$f').readAsBytesSync()));
    final barlow = FontLoader('Barlow');
    for (final f in ['Barlow-Medium.ttf', 'Barlow-SemiBold.ttf', 'Barlow-Bold.ttf']) {
      barlow.addFont(asset(f));
    }
    await barlow.load();
    final inter = FontLoader('Inter');
    for (final f in ['Inter-Regular.ttf', 'Inter-Medium.ttf', 'Inter-SemiBold.ttf', 'Inter-Bold.ttf']) {
      inter.addFont(asset(f));
    }
    await inter.load();
  });

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  testWidgets('fonte 1.6: os 4 contadores com respiro acima do rodapé e a data visível', (tester) async {
    final hoje = DateTime.now();
    final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(const Duration(days: 20));
    final iso = '${aloj.year}-${aloj.month.toString().padLeft(2, '0')}-${aloj.day.toString().padLeft(2, '0')}';
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'galpao', {
        'id': 'g-1',
        'granja_id': 'gr-1',
        'nome': 'Galpão 1 · Sítio Bicudos',
      });
      await store.applyServerRecord('u1', 'lote', {
        'id': 'lote-1',
        'galpao_id': 'g-1',
        'data_alojamento': iso,
        'quantidade': 20000,
        'tipo': 'Misto',
        'linhagem': 'Cobb 500',
        'status': 'ativo',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('inicio')),
        ),
        GoRoute(
          path: '/form',
          builder: (_, _) => Scaffold(
            appBar: AppBar(title: const Text('Mortalidade')),
            body: const NovaMortalidadeScreen(loteId: 'lote-1'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...offlineOverrides(store),
          databaseProvider.overrideWithValue(db),
          causasMortalidadeProvider.overrideWith(
            (ref) async => const [CausaMortalidade(codigo: 'Natural', nome: 'Natural')],
          ),
          papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
        ],
        child: MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
      ),
    );
    router.push('/form');
    await tester.pumpAndSettle();

    final rodape = tester.getRect(find.byKey(const Key('rodape_fixo')));
    final ultimo = tester.getRect(find.byKey(const Key('contador_outros')));
    expect(rodape.top - ultimo.bottom, greaterThanOrEqualTo(24), reason: 'o 4º contador não cola no rodapé');
    expect(find.byKey(const Key('contador_outros_mais')).hitTestable(), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const Key('mortalidade_data'))).top,
      lessThan(rodape.top),
      reason: 'a data aparece sem rolar',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
