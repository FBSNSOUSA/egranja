import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/fab_menu.dart';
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
}) async {
  t.view.physicalSize = tamanho;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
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
    testWidgets('celular 390: saudação, resumo do dia e cartões em uma coluna', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes, sync: const SyncState(pendingCount: 2));
      expect(find.textContaining('Joao'), findsOneWidget);
      expect(find.text('lotes ativos'), findsOneWidget);
      expect(find.text('lote pede atenção'), findsOneWidget);
      expect(find.text('para enviar'), findsOneWidget);
      expect(find.byKey(const Key('resumo_para_enviar')), findsOneWidget);
      final card = t.getSize(find.byType(LoteCard).first);
      expect(card.width, greaterThan(340), reason: 'uma coluna no celular');
      expect(card.height, lessThan(320), reason: 'cartão compacto');
      expect(t.takeException(), isNull);
    });

    testWidgets('desktop 1280: lotes em 3 colunas sem esticar', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes, tamanho: const Size(1280, 900));
      final grade = t.getSize(find.byKey(const Key('grade_lotes')));
      expect(grade.width, lessThanOrEqualTo(GranjexEspaco.larguraConteudo));
      final ys = {for (final e in find.byType(LoteCard).evaluate()) t.getTopLeft(find.byWidget(e.widget)).dy};
      expect(ys.length, 1, reason: 'os 3 cartões na mesma linha');
      expect(t.getSize(find.byType(LoteCard).first).width, lessThan(380));
    });

    testWidgets('proprietário: atalhos de registro e menu de ações', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes);
      expect(find.byType(FABMenu), findsOneWidget);
      expect(find.bySemanticsLabel('Registrar pesagem'), findsWidgets);
    });

    testWidgets('visualizadora: somente leitura, sem atalhos nem menu de registro', (t) async {
      await _pump(t, const HomeScreen(), home: tresLotes, papeis: const ['visualizador']);
      expect(find.byType(FABMenu), findsNothing);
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
