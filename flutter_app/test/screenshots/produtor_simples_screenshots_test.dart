/// Prints dos formulários do dia a dia do produtor no celular (390 x 844),
/// com a barra de navegação do Android desenhada embaixo (48 dp) e também com
/// a fonte grande (1,6, o teto do app — D142).
///
/// Alternativa leve ao e2e (o build web não cabe na memória da máquina de
/// desenvolvimento). Não roda na suíte normal. Para gerar:
///
/// ```
/// cd flutter_app
/// flutter test --no-pub --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/produtor_simples_screenshots_test.dart
/// ```
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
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
import 'package:egranja_flutter/features/home/domain/entities/lote.dart' as inicio;
import 'package:egranja_flutter/features/home/domain/repositories/home_repository.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/home/presentation/screens/home_screen.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/lote_detail_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagem_padrao_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_recebimento_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/lote_detail_screen.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_provider.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../helpers/offline_test_helpers.dart';

const _gerar = bool.fromEnvironment('SCREENSHOTS');
const _destino = '../../../docs/refatoracao/telas-granjex/produtor-simples';
const _barra = 48.0;
const _celular = Size(390, 844);

class _PadraoEmMemoria extends PesagemPadraoStore {
  PesagemPadrao valor = PesagemPadrao.vazio;

  @override
  Future<PesagemPadrao> ler() async => valor;

  @override
  Future<void> salvar(PesagemPadrao p) async => valor = p;
}

const _causas = [
  CausaMortalidade(codigo: 'Natural', nome: 'Natural'),
  CausaMortalidade(codigo: 'Refugo', nome: 'Refugo', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
];

Future<void> _carregarFontes() async {
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final dir = '${artifacts.path}/material_fonts';
  Future<ByteData> ler(String f) async => ByteData.sublistView(Uint8List.fromList(File('$dir/$f').readAsBytesSync()));
  final roboto = FontLoader('Roboto');
  for (final f in ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf']) {
    roboto.addFont(ler(f));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(ler('materialicons-regular.otf'))).load();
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
}

void main() {
  late AppDatabase db;
  late LocalStore store;
  const raiz = Key('screenshot_root');

  setUpAll(() async {
    if (_gerar) await _carregarFontes();
  });
  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> gravarLote(WidgetTester tester) async {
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
  }

  Future<void> foto(
    WidgetTester tester,
    String nome,
    String titulo,
    Widget tela, {
    Future<void> Function(WidgetTester t)? acao,
    List<Override> extras = const [],
  }) async {
    for (final (sufixo, escala) in [('', 1.0), ('-fonte-grande', 1.6)]) {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = _celular * 2;
      tester.view.padding = const FakeViewPadding(bottom: _barra * 2);
      tester.view.viewPadding = const FakeViewPadding(bottom: _barra * 2);
      tester.platformDispatcher.textScaleFactorTestValue = escala;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('início')),
          ),
          GoRoute(
            path: '/form',
            builder: (_, _) => Scaffold(
              appBar: AppBar(title: Text(titulo)),
              body: tela,
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: raiz,
          child: ProviderScope(
            overrides: [
              ...offlineOverrides(store),
              databaseProvider.overrideWithValue(db),
              pesagemPadraoStoreProvider.overrideWithValue(_PadraoEmMemoria()),
              causasMortalidadeProvider.overrideWith((ref) async => _causas),
              papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
              ...extras,
            ],
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.lightTheme,
              debugShowCheckedModeBanner: false,
              // Barra de navegação do Android (3 botões) desenhada por cima,
              // para conferir que nada fica atrás dela.
              builder: (context, child) => Stack(
                children: [
                  child!,
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: _barra,
                    child: ColoredBox(
                      color: Color(0xFF000000),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Icon(Icons.arrow_back_ios_new, color: Color(0xFFFFFFFF), size: 18),
                          Icon(Icons.circle_outlined, color: Color(0xFFFFFFFF), size: 20),
                          Icon(Icons.crop_square, color: Color(0xFFFFFFFF), size: 20),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      router.push('/form');
      await tester.pumpAndSettle();
      if (acao != null) {
        await acao(tester);
        await tester.pumpAndSettle();
      }
      await expectLater(find.byKey(raiz), matchesGoldenFile('$_destino/$nome$sufixo.png'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  }

  group('prints do produtor (formulários)', skip: !_gerar, () {
    testWidgets('pesagem', (t) async {
      await gravarLote(t);
      await foto(t, 'w04-pesagem', 'Pesagem', const NovaPesagemScreen(loteId: 'lote-1'));
    });
    testWidgets('pesagem com opções abertas', (t) async {
      await gravarLote(t);
      await foto(
        t,
        'w04b-pesagem-opcoes',
        'Pesagem',
        const NovaPesagemScreen(loteId: 'lote-1'),
        acao: (t) async {
          final alvo = find.byKey(const Key('pesagem_opcoes'));
          if (alvo.evaluate().isEmpty) await t.scrollUntilVisible(alvo, 200, scrollable: find.byType(Scrollable).first);
          await t.ensureVisible(alvo);
          await t.pumpAndSettle();
          await t.tap(alvo);
        },
      );
    });
    testWidgets('mortalidade', (t) async {
      await gravarLote(t);
      await foto(t, 'w05-mortalidade', 'Mortalidade', const NovaMortalidadeScreen(loteId: 'lote-1'));
    });
    testWidgets('receber ração', (t) async {
      await gravarLote(t);
      await foto(t, 'w06-receber-racao', 'Receber ração', const NovoRecebimentoScreen(loteId: 'lote-1'));
    });
  });

  group('prints do produtor (início e lote)', skip: !_gerar, () {
    testWidgets('início com um lote ativo', (t) async {
      await foto(
        t,
        'w01-inicio-um-lote',
        'Início',
        const HomeScreen(),
        extras: _inicio([_loteInicio('1', 'Galpão 1 · Sítio Bicudos')]),
      );
    });
    testWidgets('início com vários lotes', (t) async {
      await foto(
        t,
        'w01b-inicio-varios-lotes',
        'Início',
        const HomeScreen(),
        extras: _inicio([
          _loteInicio('1', 'Galpão 1 · Sítio Bicudos'),
          _loteInicio('2', 'Galpão 2 · Sítio Bicudos', mortes: 410, peso: 790),
        ]),
      );
    });
    testWidgets('detalhe do lote', (t) async {
      await foto(t, 'w02-lote-detalhe', 'Lote', const LoteDetailScreen(loteId: 'l1'), extras: _detalhe());
    });
    testWidgets('detalhe do lote com outros registros', (t) async {
      await foto(
        t,
        'w03-lote-outros-registros',
        'Lote',
        const LoteDetailScreen(loteId: 'l1'),
        extras: _detalhe(),
        acao: (t) async {
          final botao = find.byKey(const Key('acao_outros_registros'));
          await t.ensureVisible(botao);
          await t.pumpAndSettle();
          await t.tap(botao);
        },
      );
    });
  });
}

// ── Início e detalhe do lote (estado fixo, nada vai ao servidor) ─────────

class _MockHomeRepo extends Mock implements HomeRepository {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _MockApi extends Mock implements ApiClient {}

class _Auth extends AuthNotifier {
  _Auth() : super(repository: _MockAuthRepo()) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: User(id: 'u1', login: 'p', nome: 'João Bicudo', tipo: 'produtor'),
    );
  }
}

class _Home extends HomeNotifier {
  _Home(HomeState s) : super(repository: _MockHomeRepo()) {
    state = s;
  }

  @override
  Future<void> fetchLotes() async {}
  @override
  Future<void> refresh() async {}
  @override
  Future<void> loadMore() async {}
}

class _Detalhe extends LoteDetailNotifier {
  _Detalhe(LoteDetailState s) : super(api: _MockApi(), loteId: 'l1') {
    state = s;
  }

  @override
  Future<void> fetchIndicadores({bool forceRefresh = false}) async {}
  @override
  Future<void> fetchDadosGraficoPeso() async {}
  @override
  Future<void> fetchDadosGraficoMortalidade() async {}
}

inicio.Lote _loteInicio(String id, String galpao, {int mortes = 230, double? peso = 812}) => inicio.Lote(
  id: id,
  galpaoId: 'g-$id',
  galpaoNome: galpao,
  dataAlojamento: '2026-12-13',
  quantidade: 20000,
  tipo: 'Misto',
  linhagem: 'Cobb 500',
  pesoInicialG: 42,
  status: 'ativo',
  diasDeVida: 20,
  mortalidadeTotal: mortes,
  ultimoPesoMedio: peso,
  createdAt: '2026-12-13T00:00:00Z',
  updatedAt: '2026-12-13T00:00:00Z',
);

List<Override> _inicio(List<inicio.Lote> lotes) => [
  homeProvider.overrideWith((ref) => _Home(HomeState(lotesAtivos: lotes))),
  authNotifierProvider.overrideWith((ref) => _Auth()),
  connectivityProvider.overrideWith((ref) => Stream.value(true)),
  papeisNasGranjasProvider.overrideWith((ref) async => const ['proprietario']),
];

List<Override> _detalhe() => [
  loteDetailProvider.overrideWith(
    (ref, id) => _Detalhe(
      LoteDetailState(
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
          'semana_de_vida': 3,
          'aves_vivas': 19770,
          'aves_alojadas': 20000,
          'mortalidade_total': 230,
          'mortes_hoje': 9,
          'mortalidade_pct': 1.15,
          'mortalidade_aceitavel_pct': 2.0,
          'viabilidade': 98.85,
          'data_pesagem': '2027-01-01T00:00:00Z',
          'idade_pesagem': 19,
          'dias_desde_pesagem': 1,
          'ultimo_peso_medio': 900.0,
          'peso_padrao_g': 948.0,
          'desvio_peso_pct': -5.1,
          'cv_pct': 9.5,
          'uniformidade_pct': 82.0,
          'gpd': 43.0,
          'ica': 1.32,
          'consumo_agua_ml_ave': 120.0,
          'relacao_agua_racao': 1.8,
          'densidade_aves_m2': 13.0,
        }),
      ),
    ),
  ),
  authNotifierProvider.overrideWith((ref) => _Auth()),
  predicaoPesoProvider.overrideWith((ref, p) async => const PredicaoResposta(motivo: 'Registre mais pesagens.')),
  anomaliasLoteProvider.overrideWith((ref, p) async => const AnomaliasResposta(anomalias: [])),
];
