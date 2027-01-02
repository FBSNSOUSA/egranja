import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/lote_detail_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/lote_detail_screen.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_provider.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Telas do produtor com a fonte no teto do app (1,6) e as fontes reais da
/// marca (a fonte de teste, Ahem, é bem mais larga e quebraria todos os
/// nomes): mortalidade com respiro acima do Salvar e a data sem rolar; lote
/// com as 3 ações do dia inteiras sem rolar.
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

  testWidgets('fonte 1.6: lote do produtor com cabeçalho curto e as 3 ações inteiras sem rolar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          loteDetailProvider.overrideWith((ref, id) => _Detalhe()),
          papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
          authNotifierProvider.overrideWith((ref) => _Auth()),
          predicaoPesoProvider.overrideWith((ref, p) async => const PredicaoResposta(motivo: '-')),
          anomaliasLoteProvider.overrideWith((ref, p) async => const AnomaliasResposta(anomalias: [])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            appBar: AppBar(title: const Text('Lote')),
            body: const LoteDetailScreen(loteId: 'l1'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final cab = tester.getSize(find.byKey(const Key('lote_detalhe_cabecalho_simples')));
    expect(cab.height, lessThan(140), reason: 'nome + números em no máximo 3 linhas');
    for (final k in ['racao', 'pesagem', 'mortalidade']) {
      final r = tester.getRect(find.byKey(Key('acao_registrar_$k')));
      expect(r.bottom, lessThanOrEqualTo(844 - 48), reason: '$k inteira sem rolar, acima da barra');
    }
    expect(find.byTooltip('Ações rápidas'), findsNothing, reason: 'o + não cobre os cartões do Resumo');
  });
}

class _MockApi extends Mock implements ApiClient {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _Auth extends AuthNotifier {
  _Auth() : super(repository: _MockAuthRepo()) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: User(id: 'u1', login: 'p', nome: 'João', tipo: 'produtor'),
    );
  }
}

class _Detalhe extends LoteDetailNotifier {
  _Detalhe() : super(api: _MockApi(), loteId: 'l1') {
    state = LoteDetailState(
      lote: Lote.fromJson({
        'id': 'l1',
        'galpao_id': 'g1',
        'galpao_nome': 'Galpão 1 · Sítio Bicudos',
        'data_alojamento': '2026-12-13',
        'data_prevista_abate': '2027-01-24',
        'quantidade': 20000,
        'tipo': 'Misto',
        'linhagem': 'Cobb 500',
        'status': 'ativo',
        'created_at': '2026-12-13T00:00:00Z',
        'updated_at': '2026-12-13T00:00:00Z',
      }),
      indicadores: Indicadores.fromJson({
        'lote_id': 'l1',
        'dias_de_vida': 20,
        'aves_vivas': 19770,
        'aves_alojadas': 20000,
        'mortalidade_total': 230,
        'mortes_hoje': 9,
        'mortalidade_pct': 1.15,
        'viabilidade': 98.85,
        'ultimo_peso_medio': 900.0,
        'peso_padrao_g': 948.0,
      }),
    );
  }

  @override
  Future<void> fetchIndicadores({bool forceRefresh = false}) async {}
  @override
  Future<void> fetchDadosGraficoPeso() async {}
  @override
  Future<void> fetchDadosGraficoMortalidade() async {}
}
