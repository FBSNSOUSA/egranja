import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/home/domain/repositories/home_repository.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos_screen.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/home/presentation/screens/home_screen.dart';
import 'package:egranja_flutter/features/home/presentation/screens/novo_lote_screen.dart';

import '../../helpers/offline_test_helpers.dart';

class _MockHomeRepo extends Mock implements HomeRepository {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _Auth extends AuthNotifier {
  _Auth(String tipo) : super(repository: _MockAuthRepo()) {
    state = AuthState(
      status: AuthStatus.authenticated,
      user: User(id: 'u1', login: 'p', nome: 'João Bicudo', tipo: tipo),
    );
  }
}

class _HomeVazia extends HomeNotifier {
  _HomeVazia() : super(repository: _MockHomeRepo()) {
    state = const HomeState();
  }

  @override
  Future<void> fetchLotes() async {}
  @override
  Future<void> refresh() async {}
  @override
  Future<void> loadMore() async {}
}

/// D143: assistente "Vamos começar", primeiros passos e o aviso de "sem
/// galpão" no alojamento.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> granja(WidgetTester t) => t.runAsync(
    () => store.applyServerRecord('u1', SyncEntity.granja, {'id': 'G1', 'nome': 'Sítio Bicudos', 'updated_at': 'v'}),
  );
  Future<void> galpao(WidgetTester t) => t.runAsync(
    () => store.applyServerRecord('u1', SyncEntity.galpao, {
      'id': 'P1',
      'granja_id': 'G1',
      'nome': 'Galpão 1',
      'updated_at': 'v',
    }),
  );

  /// Espera o banco (I/O real) e redesenha.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
  }

  group('progresso do primeiro uso', () {
    test('próximo passo pula o que já existe', () {
      const vazio = ProgressoPrimeiroUso(granjas: {}, galpoes: {}, temLote: false);
      expect(vazio.proximo, PassoInicial.granja);
      const soGranja = ProgressoPrimeiroUso(granjas: {'G1': 'A'}, galpoes: {}, temLote: false);
      expect(soGranja.proximo, PassoInicial.galpao);
      const convidado = ProgressoPrimeiroUso(granjas: {'G1': 'A'}, galpoes: {'P1': 'B'}, temLote: false);
      expect(convidado.proximo, PassoInicial.lote);
      expect(convidado.feito(PassoInicial.granja), isTrue);
      const pronto = ProgressoPrimeiroUso(granjas: {'G1': 'A'}, galpoes: {'P1': 'B'}, temLote: true);
      expect(pronto.completo, isTrue);
      // Colaborador vê o galpão mas não a granja: granja conta como feita.
      const soGalpao = ProgressoPrimeiroUso(granjas: {}, galpoes: {'P1': 'B'}, temLote: false);
      expect(soGalpao.proximo, PassoInicial.lote);
    });
  });

  group('cartão "Vamos começar" no início', () {
    Future<void> abrirInicio(WidgetTester t, {List<String?> papeis = const ['proprietario']}) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ...offlineOverrides(store),
            homeProvider.overrideWith((ref) => _HomeVazia()),
            authNotifierProvider.overrideWith((ref) => _Auth('produtor')),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
            papeisNasGranjasProvider.overrideWith((ref) async => papeis),
            primeiroUsoStoreProvider.overrideWithValue(PrimeiroUsoEmMemoria({MarcaPrimeiroUso.tour})),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: HomeScreen()),
          ),
        ),
      );
      await settle(t);
    }

    testWidgets('produtor novo: 3 passos por fazer e o botão da granja', (t) async {
      await abrirInicio(t);
      expect(find.text('Vamos começar'), findsOneWidget);
      expect(find.byKey(const Key('passo_granja_falta')), findsOneWidget);
      expect(find.byKey(const Key('passo_galpao_falta')), findsOneWidget);
      expect(find.byKey(const Key('passo_lote_falta')), findsOneWidget);
      expect(find.text('Cadastrar minha granja'), findsOneWidget);
      expect(find.text('Nenhum lote ativo'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('convidado pelo técnico (granja e galpão prontos): só falta o lote', (t) async {
      await granja(t);
      await galpao(t);
      await abrirInicio(t);
      expect(find.byKey(const Key('passo_granja_feito')), findsOneWidget);
      expect(find.byKey(const Key('passo_galpao_feito')), findsOneWidget);
      expect(find.byKey(const Key('passo_lote_falta')), findsOneWidget);
      expect(find.text('Colocar o primeiro lote'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('quem só consulta não vê o assistente', (t) async {
      await abrirInicio(t, papeis: const ['visualizador']);
      expect(find.text('Vamos começar'), findsNothing);
      expect(find.text('Nenhum lote ativo'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('primeiro acesso do produtor abre o tour uma vez', (t) async {
      final uso = PrimeiroUsoEmMemoria();
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ...offlineOverrides(store),
            homeProvider.overrideWith((ref) => _HomeVazia()),
            authNotifierProvider.overrideWith((ref) => _Auth('produtor')),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
            papeisNasGranjasProvider.overrideWith((ref) async => const ['proprietario']),
            primeiroUsoStoreProvider.overrideWithValue(uso),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: HomeScreen()),
          ),
        ),
      );
      await settle(t);
      expect(find.byKey(const Key('tour')), findsOneWidget);
      await t.tap(find.byKey(const Key('tour_pular')));
      await settle(t);
      expect(find.byKey(const Key('tour')), findsNothing);
      expect(uso.vistos, contains(MarcaPrimeiroUso.tour));
      await t.pumpWidget(const SizedBox());
    });
  });

  group('primeiros passos (uma pergunta por tela)', () {
    Future<GoRouter> abrir(WidgetTester t, {double escala = 1}) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = escala;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            name: RouteNames.home,
            builder: (_, _) => const Scaffold(body: Text('Início')),
          ),
          GoRoute(
            path: '/pp',
            builder: (_, _) => PrimeirosPassosScreen(verificarVazio: (_, _, _) async => null),
          ),
        ],
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            ...offlineOverrides(store),
            homeProvider.overrideWith((ref) => _HomeVazia()),
            connectivityProvider.overrideWith((ref) => Stream.value(false)),
          ],
          child: MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
        ),
      );
      router.push('/pp');
      await settle(t);
      return router;
    }

    testWidgets('sem granja: pergunta o nome e avisa que precisa de internet', (t) async {
      await abrir(t);
      expect(find.text('Passo 1 de 3 · Sua granja'), findsOneWidget);
      expect(find.text('Qual o nome da sua granja?'), findsOneWidget);
      expect(find.byKey(const Key('pp_sem_internet')), findsOneWidget);
      await t.tap(find.byKey(const Key('pp_continuar')));
      await t.pumpAndSettle();
      expect(find.text('Escreva o nome da granja.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('pp_nome_granja')), 'Sítio Boa Vista');
      await t.tap(find.byKey(const Key('pp_continuar')));
      await t.pumpAndSettle();
      expect(find.text('Em que cidade ela fica?'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('com galpão: aloja o primeiro lote sem internet, na fila do sync', (t) async {
      await granja(t);
      await galpao(t);
      await abrir(t, escala: 1.6);
      expect(find.text('Passo 3 de 3 · Primeiro lote'), findsOneWidget);
      expect(find.byKey(const Key('pp_sem_internet')), findsNothing, reason: 'o lote funciona sem sinal');
      await t.tap(find.byKey(const Key('pp_data_ontem')));
      await t.tap(find.byKey(const Key('pp_continuar')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('pp_aves')), '18000');
      await t.tap(find.byKey(const Key('pp_continuar')));
      await settle(t);
      expect(t.takeException(), isNull);

      final ops = (await t.runAsync(() => store.outbox('u1')))!;
      expect(ops.map((o) => o.entity), [SyncEntity.lote]);
      final payload = jsonDecode(ops.single.payloadJson!) as Map<String, dynamic>;
      expect(payload['galpao_id'], 'P1');
      expect(payload['quantidade'], 18000);
      final ontem = DateTime.now().subtract(const Duration(days: 1));
      expect(payload['data_alojamento'], startsWith('${ontem.year}-'));
      expect(find.byKey(const Key('pp_pronto')), findsOneWidget);
      expect(find.text('Tudo pronto!'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('alojamento sem galpão', () {
    Future<void> abrirNovoLote(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [...offlineOverrides(store), connectivityProvider.overrideWith((ref) => Stream.value(true))],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: NovoLoteScreen(verificarVazio: (_, _, _) async => null)),
          ),
        ),
      );
      await settle(t);
    }

    testWidgets('sem granja: mensagem clara e "Cadastrar granja" no lugar da lista vazia', (t) async {
      await abrirNovoLote(t);
      expect(find.byKey(const Key('aloj_sem_galpao')), findsOneWidget);
      expect(find.text('Você ainda não tem granja nem galpão'), findsOneWidget);
      expect(find.byKey(const Key('aloj_cadastrar_granja')), findsOneWidget);
      expect(find.text('Selecione o galpão'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('com granja e sem galpão: "Cadastrar galpão"', (t) async {
      await granja(t);
      await abrirNovoLote(t);
      expect(find.text('Você ainda não tem galpão cadastrado'), findsOneWidget);
      expect(find.byKey(const Key('aloj_cadastrar_galpao')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  });
}
