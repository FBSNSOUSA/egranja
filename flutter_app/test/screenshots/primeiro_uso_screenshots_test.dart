/// Prints do primeiro uso (D143) no celular (390 x 844), com a barra de
/// navegação do Android desenhada embaixo (48 dp) e também com a fonte
/// grande (1,6): "Vamos começar", primeiros passos, alojamento sem galpão,
/// Ajuda, tour, manual e as dicas de primeira vez nos formulários.
///
/// Não roda na suíte normal. Para gerar:
///
/// ```
/// cd flutter_app
/// flutter test --no-pub --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/primeiro_uso_screenshots_test.dart
/// ```
library;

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
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/ajuda/domain/manual.dart';
import 'package:egranja_flutter/features/ajuda/presentation/ajuda_screen.dart';
import 'package:egranja_flutter/features/ajuda/presentation/manual_screen.dart';
import 'package:egranja_flutter/features/ajuda/presentation/tour_screen.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/home/domain/repositories/home_repository.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos_screen.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/home/presentation/screens/home_screen.dart';
import 'package:egranja_flutter/features/home/presentation/screens/novo_lote_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagem_padrao_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_recebimento_screen.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../helpers/offline_test_helpers.dart';

const _gerar = bool.fromEnvironment('SCREENSHOTS');
const _destino = '../../../docs/refatoracao/telas-granjex/primeiro-uso';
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

class _MockHomeRepo extends Mock implements HomeRepository {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _Auth extends AuthNotifier {
  _Auth() : super(repository: _MockAuthRepo()) {
    state = const AuthState(
      status: AuthStatus.authenticated,
      user: User(id: 'u1', login: 'p', nome: 'João Bicudo', tipo: 'produtor'),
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
  final manual = Manual.ler(File('assets/manual/manual_do_produtor.md').readAsStringSync());

  setUpAll(() async {
    if (_gerar) await _carregarFontes();
  });
  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> gravar(WidgetTester t, {bool granja = false, bool galpao = false, bool lote = false}) async {
    final hoje = DateTime.now();
    final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(const Duration(days: 3));
    final iso = '${aloj.year}-${aloj.month.toString().padLeft(2, '0')}-${aloj.day.toString().padLeft(2, '0')}';
    await t.runAsync(() async {
      if (granja) {
        await store.applyServerRecord('u1', SyncEntity.granja, {'id': 'gr-1', 'nome': 'Sítio Bicudos'});
      }
      if (galpao) {
        await store.applyServerRecord('u1', SyncEntity.galpao, {
          'id': 'g-1',
          'granja_id': 'gr-1',
          'nome': 'Galpão 1 · Sítio Bicudos',
        });
      }
      if (lote) {
        await store.applyServerRecord('u1', SyncEntity.lote, {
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
      }
    });
  }

  Future<void> esperar(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
  }

  /// [titulo] nulo: a tela já tem Scaffold e barra próprios.
  Future<void> foto(
    WidgetTester t,
    String nome,
    String? titulo,
    Widget tela, {
    Future<void> Function(WidgetTester t)? acao,
    bool online = true,
  }) async {
    for (final (sufixo, escala) in [('', 1.0), ('-fonte-grande', 1.6)]) {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = _celular * 2;
      t.view.padding = const FakeViewPadding(bottom: _barra * 2);
      t.view.viewPadding = const FakeViewPadding(bottom: _barra * 2);
      t.platformDispatcher.textScaleFactorTestValue = escala;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('início')),
          ),
          GoRoute(
            path: '/tela',
            builder: (_, _) => titulo == null
                ? tela
                : Scaffold(
                    appBar: AppBar(title: Text(titulo)),
                    body: SafeArea(top: false, child: tela),
                  ),
          ),
        ],
      );
      await t.pumpWidget(
        RepaintBoundary(
          key: raiz,
          child: ProviderScope(
            overrides: [
              ...offlineOverrides(store),
              databaseProvider.overrideWithValue(db),
              homeProvider.overrideWith((ref) => _HomeVazia()),
              authNotifierProvider.overrideWith((ref) => _Auth()),
              connectivityProvider.overrideWith((ref) => Stream.value(online)),
              papeisNasGranjasProvider.overrideWith((ref) async => const ['proprietario']),
              papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
              pesagemPadraoStoreProvider.overrideWithValue(_PadraoEmMemoria()),
              causasMortalidadeProvider.overrideWith((ref) async => _causas),
              // Tour já visto (senão cobre o início); dicas por ver.
              primeiroUsoStoreProvider.overrideWithValue(PrimeiroUsoEmMemoria({MarcaPrimeiroUso.tour})),
              manualProvider.overrideWith((ref) async => manual),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.lightTheme,
              debugShowCheckedModeBanner: false,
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
      router.push('/tela');
      await esperar(t);
      if (acao != null) {
        await acao(t);
        await esperar(t);
      }
      await expectLater(find.byKey(raiz), matchesGoldenFile('$_destino/$nome$sufixo.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }
    t.view.reset();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  }

  group('prints do primeiro uso', skip: !_gerar, () {
    testWidgets('início: vamos começar (produtor novo)', (t) async {
      await foto(t, 'p01-inicio-vamos-comecar', 'Início', const HomeScreen());
    });
    testWidgets('início: convidado pelo técnico', (t) async {
      await gravar(t, granja: true, galpao: true);
      await foto(t, 'p02-inicio-convidado', 'Início', const HomeScreen());
    });
    testWidgets('primeiros passos: nome da granja (sem internet)', (t) async {
      await foto(t, 'p03-passo-granja-nome', null, const PrimeirosPassosScreen(), online: false);
    });
    testWidgets('primeiros passos: capacidade do galpão', (t) async {
      await gravar(t, granja: true);
      await foto(
        t,
        'p04-passo-galpao-capacidade',
        null,
        const PrimeirosPassosScreen(),
        acao: (t) => t.tap(find.byKey(const Key('pp_continuar'))),
      );
    });
    testWidgets('primeiros passos: dia da chegada', (t) async {
      await gravar(t, granja: true, galpao: true);
      await foto(t, 'p05-passo-lote-data', null, const PrimeirosPassosScreen());
    });
    testWidgets('novo lote sem galpão', (t) async {
      await foto(t, 'p06-novo-lote-sem-galpao', 'Novo lote', const NovoLoteScreen());
    });
    testWidgets('ajuda', (t) async {
      await foto(t, 'p07-ajuda', null, const AjudaScreen());
    });
    testWidgets('tour', (t) async {
      await foto(t, 'p08-tour', null, const TourScreen());
    });
    testWidgets('manual: seções', (t) async {
      await foto(t, 'p09-manual', null, const ManualScreen());
    });
    testWidgets('manual: mortalidade', (t) async {
      await foto(t, 'p10-manual-mortalidade', null, ManualSecaoScreen(secao: manual.secoes[3]));
    });
    testWidgets('mortalidade com dica', (t) async {
      await gravar(t, granja: true, galpao: true, lote: true);
      await foto(t, 'p11-mortalidade-dica', 'Registrar mortalidade', const NovaMortalidadeScreen(loteId: 'lote-1'));
    });
    testWidgets('receber ração com dica', (t) async {
      await gravar(t, granja: true, galpao: true, lote: true);
      await foto(t, 'p12-racao-dica', 'Receber ração', const NovoRecebimentoScreen(loteId: 'lote-1'));
    });
    testWidgets('pesagem com dica', (t) async {
      await gravar(t, granja: true, galpao: true, lote: true);
      await foto(t, 'p13-pesagem-dica', 'Nova pesagem', const NovaPesagemScreen(loteId: 'lote-1'));
    });
  });
}
