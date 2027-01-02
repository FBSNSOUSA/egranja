/// Prints do "Preencher com foto" (D144) nos formulários de pesagem,
/// mortalidade e recebimento de ração, no celular (390 x 844) com a barra de
/// navegação do Android desenhada embaixo (48 dp), em fonte normal e 1,6.
///
/// Não roda na suíte normal. Para gerar:
///
/// ```
/// cd flutter_app
/// flutter test --no-pub --dart-define=SCREENSHOTS=true --update-goldens test/screenshots/foto_nos_formularios_screenshots_test.dart
/// ```
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagem_padrao_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_recebimento_screen.dart';
import 'package:egranja_flutter/features/operacional/data/operacional_api.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/foto_anotacao_screen.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../helpers/offline_test_helpers.dart';

const _gerar = bool.fromEnvironment('SCREENSHOTS');
const _destino = '../../../docs/refatoracao/telas-granjex/foto-nos-formularios';
const _barra = 48.0;
const _celular = Size(390, 844);

class _PadraoEmMemoria extends PesagemPadraoStore {
  PesagemPadrao valor = PesagemPadrao.vazio;

  @override
  Future<PesagemPadrao> ler() async => valor;

  @override
  Future<void> salvar(PesagemPadrao p) async => valor = p;
}

class _Api implements OperacionalApi {
  _Api(this.resposta);

  /// Leitura, exceção ou null (fica "lendo" para sempre).
  final Object? resposta;

  @override
  Future<Map<String, dynamic>> lerFotoAnotacao(String loteId,
      {required Uint8List bytes,
      String contentType = 'image/jpeg',
      String nome = 'anotacao.jpg',
      String? data,
      String? tipoEsperado}) async {
    final r = resposta;
    if (r == null) return Completer<Map<String, dynamic>>().future;
    if (r is Map<String, dynamic>) return r;
    throw r;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Seletor implements SeletorFoto {
  @override
  Future<FotoEscolhida?> escolher({required bool camera}) async =>
      FotoEscolhida(bytes: Uint8List.fromList([137, 80, 78, 71]), mime: 'image/png', nome: 'folha.png');
}

class _MockPriv extends Mock implements PrivacidadeApi {}

const _causas = [
  CausaMortalidade(codigo: 'Natural', nome: 'Natural'),
  CausaMortalidade(codigo: 'Ascite', nome: 'Ascite'),
  CausaMortalidade(codigo: 'Refugo', nome: 'Refugo', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
];

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
final _hoje = _iso(DateTime.now());
final _ontem = _iso(DateTime.now().subtract(const Duration(days: 1)));

Map<String, dynamic> _base(String tipo) => {
      'tipo': tipo,
      'tipo_esperado': tipo,
      'tipo_diferente': false,
      'legivel': true,
      'data': _hoje,
      'pesagem': {'data': _hoje, 'pesos_g': [], 'pesos_confira': [], 'grupos': [], 'confira': []},
      'mortalidades': [],
      'recebimentos': [],
      'midia_id': 'm1',
    };

final _pesagem = _base('pesagem')
  ..['pesagem'] = {
    'data': _hoje,
    'pesos_g': [],
    'pesos_confira': [],
    'tara_g': 1200,
    'aves_por_grupo': 10,
    'grupos': [
      for (final (i, t) in [25400, 25100, 24800, 25900, 26200, 24500, 25800, 25600, 25000, 24900, 25300, 25700].indexed)
        {'quantidade': 10, 'peso_total_g': t, 'peso_medio_g': (t - 1200) / 10, 'confira': i == 6},
    ],
    'confira': [],
  };

final _mortalidade = _base('mortalidade')
  ..['mortalidades'] = [
    {'data': _hoje, 'quantidade': 3, 'causa': 'Ascite', 'grupo': 'natural', 'tipo_baixa': 'natural', 'confira': ['quantidade']},
    {'data': _hoje, 'quantidade': 2, 'causa': 'Refugo', 'grupo': 'refugo_caquetico', 'tipo_baixa': 'eliminado', 'confira': []},
    {'data': _ontem, 'quantidade': 4, 'causa': 'Natural', 'grupo': 'natural', 'tipo_baixa': 'natural', 'confira': []},
  ];

final _racao = _base('recebimento_racao')
  ..['recebimentos'] = [
    {
      'data_recebimento': _hoje,
      'quantidade_kg': 12000,
      'tipo_racao_nome': 'Crescimento',
      'fornecedor': 'Fábrica da integradora',
      'lote_racao': 'R-778',
      'numero_nota': '004512',
      'confira': ['lote_racao'],
    },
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
  late _MockPriv priv;
  const raiz = Key('screenshot_root');

  setUpAll(() async {
    if (_gerar) await _carregarFontes();
  });
  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    priv = _MockPriv();
    when(() => priv.fetchStatus()).thenAnswer((_) async => const PrivacidadeStatus(
          versaoAtual: '1',
          versaoAceita: '1',
          aceiteVigente: true,
          consentimentos: [
            Consentimento(tipo: TipoConsentimento.audioImagem, descricao: '', concedido: true),
            Consentimento(tipo: TipoConsentimento.iaExterna, descricao: '', concedido: true),
          ],
        ));
  });
  tearDown(() => db.close());

  Future<void> gravarLote(WidgetTester t) async {
    final aloj = DateTime.now().subtract(const Duration(days: 28));
    await t.runAsync(() async {
      await store.applyServerRecord('u1', SyncEntity.galpao, {'id': 'g-1', 'granja_id': 'gr-1', 'nome': 'Galpão 1 · Sítio Bicudos'});
      await store.applyServerRecord('u1', SyncEntity.lote, {
        'id': 'lote-1',
        'galpao_id': 'g-1',
        'data_alojamento': _iso(aloj),
        'quantidade': 20000,
        'tipo': 'Misto',
        'linhagem': 'Cobb 500',
        'status': 'ativo',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });
    });
  }

  Future<void> esperar(WidgetTester t) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
  }

  /// Toca em "Preencher com foto" e, com [galeria], escolhe a galeria.
  Future<void> preencher(WidgetTester t, {bool galeria = true, bool settle = true}) async {
    await t.tap(find.byKey(const Key('preencher_foto')));
    await t.pumpAndSettle();
    if (!galeria) return;
    await t.tap(find.byKey(const Key('preencher_foto_galeria')));
    if (!settle) {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 100));
      }
      return;
    }
    await esperar(t);
  }

  Future<void> foto(
    WidgetTester t,
    String nome,
    String titulo,
    Widget tela, {
    Object? resposta,
    Future<void> Function(WidgetTester t)? acao,
    bool settle = true,
  }) async {
    for (final (sufixo, escala) in [('', 1.0), ('-fonte-grande', 1.6)]) {
      // Banco novo a cada fonte: o rascunho da pesagem não passa de um print ao outro.
      await t.runAsync(db.close);
      db = memoryDb();
      store = LocalStore(db);
      await gravarLote(t);
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = _celular * 2;
      t.view.padding = const FakeViewPadding(bottom: _barra * 2);
      t.view.viewPadding = const FakeViewPadding(bottom: _barra * 2);
      t.platformDispatcher.textScaleFactorTestValue = escala;
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('início'))),
        GoRoute(
          path: '/tela',
          builder: (_, _) => Scaffold(appBar: AppBar(title: Text(titulo)), body: SafeArea(top: false, child: tela)),
        ),
      ]);
      await t.pumpWidget(
        RepaintBoundary(
          key: raiz,
          child: ProviderScope(
            overrides: [
              ...offlineOverrides(store),
              databaseProvider.overrideWithValue(db),
              connectivityProvider.overrideWith((ref) => Stream.value(true)),
              papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
              pesagemPadraoStoreProvider.overrideWithValue(_PadraoEmMemoria()),
              causasMortalidadeProvider.overrideWith((ref) async => _causas),
              // Dicas de primeira vez já vistas: o print mostra o dia a dia.
              primeiroUsoStoreProvider.overrideWithValue(PrimeiroUsoEmMemoria({
                MarcaPrimeiroUso.tour,
                MarcaPrimeiroUso.dicaRacao,
                MarcaPrimeiroUso.dicaPesagem,
                MarcaPrimeiroUso.dicaMortalidade,
              })),
              operacionalApiProvider.overrideWithValue(_Api(resposta)),
              seletorFotoProvider.overrideWithValue(_Seletor()),
              privacidadeApiProvider.overrideWithValue(priv),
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
      if (acao != null) await acao(t);
      await expectLater(find.byKey(raiz), matchesGoldenFile('$_destino/$nome$sufixo.png'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }
    t.view.reset();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  }

  Future<void> rolarAte(WidgetTester t, String chave, String lista) async {
    final alvo = find.byKey(Key(chave));
    for (var i = 0; i < 40 && alvo.evaluate().isEmpty; i++) {
      await t.drag(find.byKey(Key(lista)), const Offset(0, -150));
      await t.pumpAndSettle();
    }
    await t.ensureVisible(alvo);
    await t.pumpAndSettle();
  }

  group('prints do preencher com foto', skip: !_gerar, () {
    testWidgets('pesagem: botão no topo', (t) async {
      await foto(t, 'f01-pesagem-botao', 'Nova pesagem', const NovaPesagemScreen(loteId: 'lote-1'));
    });
    testWidgets('pesagem: câmera ou galeria', (t) async {
      await foto(t, 'f02-camera-ou-galeria', 'Nova pesagem', const NovaPesagemScreen(loteId: 'lote-1'),
          acao: (t) => preencher(t, galeria: false));
    });
    testWidgets('pesagem: lendo a anotação', (t) async {
      await foto(t, 'f03-lendo', 'Nova pesagem', const NovaPesagemScreen(loteId: 'lote-1'),
          acao: (t) => preencher(t, settle: false));
    });
    testWidgets('pesagem: 12 caixas preenchidas', (t) async {
      await foto(t, 'f04-pesagem-preenchida', 'Nova pesagem', const NovaPesagemScreen(loteId: 'lote-1'),
          resposta: _pesagem, acao: preencher);
    });
    testWidgets('pesagem: caixa com dúvida', (t) async {
      await foto(t, 'f05-pesagem-caixa-duvida', 'Nova pesagem', const NovaPesagemScreen(loteId: 'lote-1'),
          resposta: _pesagem, acao: (t) async {
        await preencher(t);
        await rolarAte(t, 'foto_confira_pesagem_grupo_6', 'pesagem_lista');
      });
    });
    testWidgets('mortalidade preenchida', (t) async {
      await foto(t, 'f06-mortalidade-preenchida', 'Mortalidade', const NovaMortalidadeScreen(loteId: 'lote-1'),
          resposta: _mortalidade, acao: preencher);
    });
    testWidgets('ração preenchida', (t) async {
      await foto(t, 'f07-racao-preenchida', 'Receber ração', const NovoRecebimentoScreen(loteId: 'lote-1'),
          resposta: _racao, acao: preencher);
    });
    testWidgets('ração: mais detalhes lidos', (t) async {
      await foto(t, 'f08-racao-detalhes', 'Receber ração', const NovoRecebimentoScreen(loteId: 'lote-1'),
          resposta: _racao, acao: (t) async {
        await preencher(t);
        await rolarAte(t, 'recebimento_lote_racao', 'registro_form_lista');
      });
    });
    testWidgets('sem internet', (t) async {
      await foto(t, 'f09-sem-internet', 'Mortalidade', const NovaMortalidadeScreen(loteId: 'lote-1'),
          resposta: const NetworkException(), acao: preencher);
    });
    testWidgets('foto de outro tipo', (t) async {
      await foto(t, 'f10-outro-tipo', 'Mortalidade', const NovaMortalidadeScreen(loteId: 'lote-1'),
          resposta: _base('mortalidade')
            ..['legivel'] = false
            ..['tipo_diferente'] = true,
          acao: preencher);
    });
  });
}
