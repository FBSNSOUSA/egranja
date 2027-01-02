import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/lote_card.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/home/domain/entities/lote.dart';
import 'package:egranja_flutter/features/home/domain/repositories/home_repository.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/home/presentation/screens/home_screen.dart';
import 'package:egranja_flutter/features/home/presentation/screens/home_tecnico_screen.dart';
import 'package:egranja_flutter/features/home/presentation/widgets/home_widgets.dart';

class _MockHomeRepo extends Mock implements HomeRepository {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _Auth extends AuthNotifier {
  _Auth(AuthState s) : super(repository: _MockAuthRepo()) {
    state = s;
  }
}

/// Último notifier criado pelo [_pump], para trocar o estado no meio do teste.
late _Home _home;

class _Home extends HomeNotifier {
  _Home(HomeState s) : super(repository: _MockHomeRepo()) {
    state = s;
    _home = this;
  }

  void definir(HomeState s) => state = s;

  @override
  Future<void> fetchLotes() async {}
  @override
  Future<void> refresh() async {}
  @override
  Future<void> loadMore() async {}
}

class _Sync extends SyncNotifier {
  _Sync(SyncState s) : super(null) {
    state = s;
  }
}

Lote _lote(String id, {String galpao = 'Galpão 1', int mortes = 200, double? peso = 1050}) => Lote(
  id: id,
  galpaoId: 'g-$id',
  galpaoNome: galpao,
  dataAlojamento: '2026-11-15',
  quantidade: 20000,
  tipo: 'Misto',
  linhagem: 'Cobb 500',
  pesoInicialG: 42,
  status: 'ativo',
  diasDeVida: 21,
  mortalidadeTotal: mortes,
  ultimoPesoMedio: peso,
  createdAt: '2026-11-15T00:00:00Z',
  updatedAt: '2026-11-15T00:00:00Z',
);

Future<void> _pump(
  WidgetTester t,
  Widget tela, {
  HomeState home = const HomeState(),
  List<String?> papeis = const ['proprietario'],
  SyncState sync = const SyncState(),
  String nome = 'Joao Silva',
  String tipo = 'produtor',
  Size tamanho = const Size(390, 844),
  bool settle = true,
  double escala = 1.0,
}) async {
  t.view.physicalSize = tamanho;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = escala;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        homeProvider.overrideWith((ref) => _Home(home)),
        authNotifierProvider.overrideWith(
          (ref) => _Auth(
            AuthState(
              status: AuthStatus.authenticated,
              user: User(id: 'u', login: 'u', nome: nome, tipo: tipo),
            ),
          ),
        ),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        syncProvider.overrideWith((ref) => _Sync(sync)),
        papeisNasGranjasProvider.overrideWith((ref) async => papeis),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: tela),
      ),
    ),
  );
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  // Lote 3 com 6% de mortalidade: fora do esperado.
  final tresLotes = HomeState(
    lotesAtivos: [
      _lote('1'),
      _lote('2', galpao: 'Galpão 2'),
      _lote('3', galpao: 'Galpão 3', mortes: 1200),
    ],
  );

  group('Início do produtor', () {
    testWidgets('celular 390: saudação, as 3 ações do dia no topo e cartões em uma coluna', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes, sync: const SyncState(pendingCount: 2));
      expect(find.textContaining('Joao'), findsOneWidget);
      // As três ações do dia, grandes, logo abaixo da saudação (sem rolar).
      for (final k in ['racao', 'pesagem', 'mortalidade']) {
        final r = t.getRect(find.byKey(Key('home_acao_$k')));
        expect(r.height, greaterThanOrEqualTo(72), reason: 'alvo grande para luva');
        expect(r.bottom, lessThan(844), reason: '$k visível sem rolar');
      }
      expect(find.text('Receber ração'), findsOneWidget);
      expect(find.text('Depois você escolhe o lote'), findsOneWidget);
      // Celular: sem o resumo de 3 números; só o aviso do que falta enviar.
      expect(find.byKey(const Key('resumo_lotes_ativos')), findsNothing);
      expect(find.byKey(const Key('home_para_enviar')), findsOneWidget);
      expect(find.text('2 registros para enviar quando houver sinal'), findsOneWidget);
      // Sem botão flutuante: nada atrás da barra de navegação do Android.
      expect(find.byType(FloatingActionButton), findsNothing);
      await t.scrollUntilVisible(find.byType(LoteCard).first, 300);
      final card = t.getSize(find.byType(LoteCard).first);
      expect(card.width, greaterThan(340), reason: 'uma coluna no celular');
      expect(card.height, lessThan(320), reason: 'cartão compacto');
      expect(t.takeException(), isNull);
    });

    testWidgets('celular sem pendências: nenhum aviso de envio', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes);
      expect(find.byKey(const Key('home_para_enviar')), findsNothing);
    });

    testWidgets('um lote só: as ações vão direto ao formulário do lote', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: HomeScreen())),
        for (final (nome, caminho) in [
          (RouteNames.novaPesagem, 'pesagem'),
          (RouteNames.novaMortalidade, 'mortalidade'),
          (RouteNames.novoRecebimento, 'recebimento'),
        ])
          GoRoute(
            path: '/lotes/:loteId/$caminho',
            name: nome,
            builder: (_, st) => Scaffold(body: Text('form $caminho ${st.pathParameters['loteId']}')),
          ),
      ]);
      await t.pumpWidget(ProviderScope(
        overrides: [
          homeProvider.overrideWith((ref) => _Home(HomeState(lotesAtivos: [_lote('7', galpao: 'Galpão 7')]))),
          authNotifierProvider.overrideWith((ref) => _Auth(const AuthState(
                status: AuthStatus.authenticated,
                user: User(id: 'u', login: 'u', nome: 'Joao', tipo: 'produtor'),
              ))),
          connectivityProvider.overrideWith((ref) => Stream.value(true)),
          syncProvider.overrideWith((ref) => _Sync(const SyncState())),
          papeisNasGranjasProvider.overrideWith((ref) async => ['proprietario']),
        ],
        child: MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
      ));
      await t.pumpAndSettle();
      expect(find.text('Galpão 7 · dia 21'), findsOneWidget, reason: 'diz de qual lote é');
      await t.tap(find.byKey(const Key('home_acao_pesagem')));
      await t.pumpAndSettle();
      expect(find.text('form pesagem 7'), findsOneWidget, reason: 'sem perguntar o lote');
      router.pop();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('home_acao_racao')));
      await t.pumpAndSettle();
      expect(find.text('form recebimento 7'), findsOneWidget);
    });

    testWidgets('vários lotes: a ação pergunta o lote', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes);
      await t.tap(find.byKey(const Key('home_acao_mortalidade')));
      await t.pumpAndSettle();
      expect(find.text('Escolha o lote'), findsOneWidget);
      expect(find.byKey(const Key('escolher_lote_2')), findsOneWidget);
    });

    for (final escala in [1.3, 1.5, 2.0]) {
      testWidgets('fonte $escala: saudação, ações e cartões sem embolar', (t) async {
        await _pump(t, const HomeScreen(), home: tresLotes, escala: escala, sync: const SyncState(pendingCount: 3));
        expect(t.takeException(), isNull);
        // A fonte de teste (Ahem) é bem mais larga que a Inter: em 2.0 a
        // saudação ocupa várias linhas e pode empurrar os botões para baixo.
        if (escala < 2) expect(find.byKey(const Key('home_acao_racao')).hitTestable(), findsOneWidget);
        await t.scrollUntilVisible(find.byKey(const Key('home_novo_lote')), 300);
        expect(t.takeException(), isNull);
        // Escolher o lote com fonte grande também cabe.
        await t.scrollUntilVisible(find.byKey(const Key('home_acao_pesagem')), -300);
        await t.tap(find.byKey(const Key('home_acao_pesagem')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Escolha o lote'), findsOneWidget);
      });
    }

    testWidgets('desktop 1280: resumo do dia e lotes em 3 colunas sem esticar', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes, tamanho: const Size(1280, 900));
      expect(find.text('lotes ativos'), findsOneWidget);
      expect(find.text('lote pede atenção'), findsOneWidget);
      expect(find.byKey(const Key('resumo_para_enviar')), findsOneWidget);
      final grade = t.getSize(find.byKey(const Key('grade_lotes')));
      expect(grade.width, lessThanOrEqualTo(GranjexEspaco.larguraConteudo));
      final ys = {for (final e in find.byType(LoteCard).evaluate()) t.getTopLeft(find.byWidget(e.widget)).dy};
      expect(ys.length, 1, reason: 'os 3 cartões na mesma linha');
      expect(t.getSize(find.byType(LoteCard).first).width, lessThan(380));
    });

    testWidgets('proprietário: ações do dia e novo lote no fim da lista', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes);
      expect(find.bySemanticsLabel('Registrar pesagem'), findsOneWidget);
      expect(find.bySemanticsLabel('Receber ração'), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('home_novo_lote')), 300);
      expect(find.byKey(const Key('home_novo_lote')), findsOneWidget);
    });

    testWidgets('visualizadora: somente leitura, sem atalhos nem menu de registro', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes, papeis: const ['visualizador']);
      expect(find.byKey(const Key('home_acao')), findsNothing);
      expect(find.byKey(const Key('home_novo_lote')), findsNothing);
      expect(find.bySemanticsLabel('Registrar pesagem'), findsNothing);
      expect(find.bySemanticsLabel('Registrar mortalidade'), findsNothing);
      expect(find.byType(LoteCard), findsNWidgets(3));
    });

    testWidgets('estado do lote com ícone e texto no cartão', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes);
      expect(find.text('Fora do esperado'), findsOneWidget);
      expect(find.text('No esperado'), findsNWidgets(2));
    });

    testWidgets('carregando sem dados: esqueleto do painel e mensagem curta', (t) async {
      await _pump(t, const HomeScreen(), home: const HomeState(isLoading: true), settle: false);
      expect(find.byKey(const Key('skeleton_dashboard')), findsOneWidget);
      expect(find.text('Carregando seus lotes…'), findsOneWidget);
      expect(find.textContaining('Joao'), findsOneWidget, reason: 'saudação já aparece');
    });

    testWidgets('sincronizando sem dados: mostra o progresso', (t) async {
      await _pump(
        t,
        const HomeScreen(),
        home: const HomeState(isLoading: true),
        sync: const SyncState(isSyncing: true, pendingCount: 8),
        settle: false,
      );
      expect(find.text('Sincronizando dados… 1 de 8'), findsWidgets);
    });

    testWidgets('atualizando com dados do aparelho: lista visível e faixa fina', (t) async {
      await _pump(t, const HomeScreen(), home: HomeState(isLoading: true, lotesAtivos: [_lote('1')]), settle: false);
      expect(find.byKey(const Key('skeleton_dashboard')), findsNothing);
      expect(find.byKey(const Key('faixa_atualizando')), findsOneWidget);
      expect(find.byType(LoteCard), findsOneWidget);
    });

    testWidgets('1º sync sem dados: esqueleto, sinal fraco só após 6 s e lista assim que os lotes chegam', (t) async {
      await _pump(t, const HomeScreen(), sync: const SyncState(isSyncing: true, pendingCount: 8), settle: false);
      expect(find.byKey(const Key('skeleton_dashboard')), findsOneWidget, reason: 'nada a mostrar ainda');
      expect(find.textContaining('Sinal fraco'), findsNothing);
      await t.pump(const Duration(seconds: 5));
      expect(find.textContaining('Sinal fraco'), findsNothing, reason: 'antes de 6 s');
      await t.pump(const Duration(seconds: 2));
      expect(find.textContaining('Sinal fraco'), findsOneWidget, reason: 'após 6 s e ainda sem dados');

      // Primeira página do sync gravada: a Home mostra a lista na hora,
      // mesmo com o sync ainda rodando.
      _home.definir(HomeState(lotesAtivos: [_lote('1')]));
      await t.pump();
      expect(find.byKey(const Key('skeleton_dashboard')), findsNothing);
      expect(find.textContaining('Sinal fraco'), findsNothing);
      expect(find.byType(LoteCard), findsOneWidget);
    });

    testWidgets('sync rodando com lotes no aparelho: nunca o esqueleto', (t) async {
      await _pump(
        t,
        const HomeTecnicoScreen(),
        home: tresLotes,
        tipo: 'tecnico',
        sync: const SyncState(isSyncing: true, pendingCount: 3),
        settle: false,
      );
      expect(find.byKey(const Key('skeleton_dashboard')), findsNothing);
      expect(find.byType(LoteCard), findsWidgets);
    });

    testWidgets('sem lotes e sem permissão de criar: sem botão de novo lote', (t) async {
      await _pump(t, const HomeScreen(), papeis: const ['visualizador']);
      expect(find.text('Nenhum lote ativo'), findsOneWidget);
      expect(find.text('Novo lote'), findsNothing);
    });
  });

  group('Início do técnico', () {
    testWidgets('sem atalhos de registro e com os lotes em alerta primeiro', (t) async {
      await _pump(t, const HomeTecnicoScreen(), home: tresLotes, nome: 'Dra. Ana Souza', tipo: 'tecnico');
      expect(find.textContaining('Dra. Ana'), findsOneWidget);
      expect(find.bySemanticsLabel('Registrar pesagem'), findsNothing);
      final cards = t.widgetList<LoteCard>(find.byType(LoteCard)).toList();
      expect(cards.first.data.galpaoNome, 'Galpão 3');
    });

    testWidgets('Registrar visita (D129): escolhe o lote, os em alerta primeiro', (t) async {
      await _pump(t, const HomeTecnicoScreen(), home: tresLotes, tipo: 'tecnico');
      await t.ensureVisible(find.byKey(const Key('home_registrar_visita')));
      await t.tap(find.byKey(const Key('home_registrar_visita')));
      await t.pumpAndSettle();
      expect(find.text('Visita em qual lote?'), findsOneWidget);
      expect(find.byKey(const Key('visita_lote_1')), findsOneWidget);
      expect(find.byKey(const Key('visita_lote_3')), findsOneWidget);
      final y3 = t.getTopLeft(find.byKey(const Key('visita_lote_3'))).dy;
      final y1 = t.getTopLeft(find.byKey(const Key('visita_lote_1'))).dy;
      expect(y3, lessThan(y1));
    });

    testWidgets('filtro com alertas mostra só o lote fora do esperado', (t) async {
      await _pump(t, const HomeTecnicoScreen(), home: tresLotes, tipo: 'tecnico');
      await t.tap(find.text('Com alertas'));
      await t.pumpAndSettle();
      expect(find.byType(LoteCard), findsOneWidget);
      await t.tap(find.text('Sem alertas'));
      await t.pumpAndSettle();
      expect(find.byType(LoteCard), findsNWidgets(2));
    });
  });

  group('Textos do início', () {
    test('nome curto, data por extenso e saudação', () {
      expect(nomeCurto('Joao Silva'), 'Joao');
      expect(nomeCurto('Dra. Ana Souza'), 'Dra. Ana');
      expect(nomeCurto(''), '');
      expect(dataPorExtenso(DateTime(2026, 12, 6)), 'domingo, 6 de dezembro');
      expect(saudacao(DateTime(2026, 1, 1, 9)), 'Bom dia');
      expect(saudacao(DateTime(2026, 1, 1, 15)), 'Boa tarde');
      expect(saudacao(DateTime(2026, 1, 1, 20)), 'Boa noite');
    });

    test('alerta pelo estado do lote', () {
      expect(loteComAlerta(_lote('a')), isFalse);
      expect(loteComAlerta(_lote('b', mortes: 700)), isTrue);
    });
  });
}
