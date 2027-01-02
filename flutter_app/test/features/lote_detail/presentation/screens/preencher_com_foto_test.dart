import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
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

import '../../../../helpers/offline_test_helpers.dart';

class _PadraoEmMemoria extends PesagemPadraoStore {
  PesagemPadrao valor = PesagemPadrao.vazio;

  @override
  Future<PesagemPadrao> ler() async => valor;

  @override
  Future<void> salvar(PesagemPadrao p) async => valor = p;
}

class FakeApi implements OperacionalApi {
  Map<String, dynamic> leitura = {};
  Object? erro;
  String? tipoPedido;

  @override
  Future<Map<String, dynamic>> lerFotoAnotacao(String loteId,
      {required Uint8List bytes,
      String contentType = 'image/jpeg',
      String nome = 'anotacao.jpg',
      String? data,
      String? tipoEsperado}) async {
    tipoPedido = tipoEsperado;
    if (erro != null) throw erro!;
    return leitura;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSeletor implements SeletorFoto {
  bool? camera;

  @override
  Future<FotoEscolhida?> escolher({required bool camera}) async {
    this.camera = camera;
    return FotoEscolhida(bytes: Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]), mime: 'image/png', nome: 'folha.png');
  }
}

class MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

const _causas = [
  CausaMortalidade(codigo: 'Natural', nome: 'Natural'),
  CausaMortalidade(codigo: 'Ascite', nome: 'Ascite'),
  CausaMortalidade(codigo: 'Refugo', nome: 'Refugo', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
];

const _celular = Size(390, 844);
const _barra = 48.0;

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
final _hoje = _iso(DateTime.now());
final _ontem = _iso(DateTime.now().subtract(const Duration(days: 1)));

Map<String, dynamic> leituraBase(String tipo, {bool legivel = true, bool tipoDiferente = false}) => {
      'tipo': tipo,
      'tipo_esperado': tipo,
      'tipo_diferente': tipoDiferente,
      'tipo_confira': false,
      'legivel': legivel,
      'texto_lido': '',
      'data': _hoje,
      'pesagem': {'data': _hoje, 'pesos_g': [], 'pesos_confira': [], 'grupos': [], 'confira': []},
      'mortalidades': [],
      'recebimentos': [],
      'midia_id': 'm1',
      'aviso': '',
    };

/// Folha de pesagem em caixas: 12 caixas de 10 aves, tara 1,2 kg, a 7ª borrada.
Map<String, dynamic> leituraPesagemCaixas() => leituraBase('pesagem')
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

void main() {
  late AppDatabase db;
  late LocalStore store;
  late FakeApi api;
  late FakeSeletor seletor;
  late MockPrivacidadeApi priv;
  late _PadraoEmMemoria padrao;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    api = FakeApi();
    seletor = FakeSeletor();
    priv = MockPrivacidadeApi();
    padrao = _PadraoEmMemoria();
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

  Future<void> gravarLote(WidgetTester tester) async {
    final aloj = DateTime.now().subtract(const Duration(days: 35));
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'galpao', {'id': 'g-1', 'granja_id': 'gr-1', 'nome': 'Galpão 3'});
      await store.applyServerRecord('u1', 'lote', {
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

  Future<void> abrir(WidgetTester tester, Widget tela, {double escala = 1.0}) async {
    await gravarLote(tester);
    tester.view.physicalSize = _celular;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: _barra);
    tester.view.viewPadding = const FakeViewPadding(bottom: _barra);
    tester.platformDispatcher.textScaleFactorTestValue = escala;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('inicio'))),
      GoRoute(
        path: '/form',
        builder: (_, _) => Scaffold(appBar: AppBar(title: const Text('Registro')), body: tela),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...offlineOverrides(store),
        databaseProvider.overrideWithValue(db),
        pesagemPadraoStoreProvider.overrideWithValue(padrao),
        causasMortalidadeProvider.overrideWith((ref) async => _causas),
        papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
        operacionalApiProvider.overrideWithValue(api),
        seletorFotoProvider.overrideWithValue(seletor),
        privacidadeApiProvider.overrideWithValue(priv),
      ],
      child: MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
    ));
    router.push('/form');
    await tester.pumpAndSettle();
  }

  Future<void> fechar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  /// Toca em "Preencher com foto" e escolhe a galeria.
  Future<void> preencher(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('preencher_foto')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preencher_foto_galeria')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  String texto(WidgetTester tester, String chave) {
    final campo = find.descendant(of: find.byKey(Key(chave)), matching: find.byType(EditableText));
    return tester.widget<EditableText>(campo.first).controller.text;
  }

  Future<void> mostrar(WidgetTester tester, String chave) async {
    final alvo = find.byKey(Key(chave));
    if (alvo.evaluate().isEmpty) {
      await tester.scrollUntilVisible(alvo, 150, scrollable: find.byType(Scrollable).first);
    }
    await tester.pumpAndSettle();
  }

  Future<String> contador(WidgetTester tester, String grupo) async {
    await mostrar(tester, 'contador_${grupo}_valor');
    return tester.widget<Text>(find.byKey(Key('contador_${grupo}_valor'))).data!;
  }

  void acimaDaBarra(WidgetTester tester, String chave) {
    final f = find.byKey(Key(chave));
    expect(f.hitTestable(), findsOneWidget, reason: '$chave precisa receber o toque');
    expect(tester.getRect(f).bottom, lessThanOrEqualTo(_celular.height - _barra));
  }

  group('botão no topo dos 3 formulários', () {
    for (final (nome, tela) in [
      ('pesagem', const NovaPesagemScreen(loteId: 'lote-1')),
      ('mortalidade', const NovaMortalidadeScreen(loteId: 'lote-1')),
      ('ração', const NovoRecebimentoScreen(loteId: 'lote-1')),
    ]) {
      testWidgets(nome, (tester) async {
        await abrir(tester, tela);
        final botao = find.byKey(const Key('preencher_foto'));
        expect(botao.hitTestable(), findsOneWidget);
        expect(find.text('Preencher com foto'), findsOneWidget);
        expect(tester.getRect(botao).top, lessThan(200), reason: 'no topo, logo abaixo da faixa do lote');
        await fechar(tester);
      });
    }
  });

  testWidgets('ração: a nota preenche quilos, tipo, data, NF e fornecedor; dúvida em laranja', (tester) async {
    api.leitura = leituraBase('recebimento_racao')
      ..['recebimentos'] = [
        {
          'data_recebimento': _ontem,
          'quantidade_kg': 5000,
          'tipo_racao_nome': 'Inicial',
          'fornecedor': 'Rações Boa Safra',
          'lote_racao': 'R-778',
          'numero_nota': '4521',
          'confira': ['lote_racao'],
        },
        {'data_recebimento': '2026-01-01', 'quantidade_kg': 3000, 'tipo_racao_nome': 'Inicial', 'confira': []},
      ];
    await abrir(tester, const NovoRecebimentoScreen(loteId: 'lote-1'));
    await preencher(tester);

    expect(api.tipoPedido, 'recebimento_racao');
    expect(seletor.camera, isFalse);
    expect(texto(tester, 'recebimento_quantidade'), '5.000');
    expect(find.text('Inicial (8 a 21 dias)'), findsOneWidget);
    expect(find.byKey(const Key('foto_lido_recebimento_quantidade')), findsOneWidget);
    expect(find.byKey(const Key('foto_lido_recebimento_tipo')), findsOneWidget);
    expect(find.text('Confira os números antes de salvar.'), findsOneWidget);
    expect(find.byKey(const Key('aviso_foto_outros')), findsOneWidget);
    expect(find.textContaining('mais 1 nota'), findsOneWidget);
    await mostrar(tester, 'foto_lido_recebimento_data');
    expect(find.byKey(const Key('foto_lido_recebimento_data')), findsOneWidget);
    // "Mais detalhes" abre com a NF lida.
    await tester.scrollUntilVisible(find.byKey(const Key('recebimento_lote_racao')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(texto(tester, 'recebimento_nf_numero'), '4521');
    expect(texto(tester, 'recebimento_fornecedor'), 'Rações Boa Safra');
    expect(find.byKey(const Key('foto_confira_recebimento_lote')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await fechar(tester);
  });

  testWidgets('mortalidade: soma o dia da foto nos 4 contadores e avisa dos outros dias', (tester) async {
    api.leitura = leituraBase('mortalidade')
      ..['mortalidades'] = [
        {'data': _hoje, 'quantidade': 3, 'causa': 'Ascite', 'grupo': 'natural', 'tipo_baixa': 'natural', 'confira': ['quantidade']},
        {'data': _hoje, 'quantidade': 2, 'causa': 'Refugo', 'grupo': 'refugo_caquetico', 'tipo_baixa': 'eliminado', 'confira': []},
        {'data': _hoje, 'quantidade': 1, 'causa': 'Indefinida', 'tipo_baixa': 'eliminado', 'confira': []},
        {'data': _ontem, 'quantidade': 4, 'causa': 'Natural', 'grupo': 'natural', 'tipo_baixa': 'natural', 'confira': []},
      ];
    await abrir(tester, const NovaMortalidadeScreen(loteId: 'lote-1'));
    await preencher(tester);

    expect(api.tipoPedido, 'mortalidade');
    expect(find.textContaining('6 aves lidas · hoje'), findsOneWidget);
    expect(find.textContaining('mais 1 dia'), findsOneWidget);
    expect(find.byKey(const Key('aviso_foto_ver_todos')), findsOneWidget);
    expect(find.byKey(const Key('aviso_foto_duvidas')), findsOneWidget);
    expect(await contador(tester, 'natural'), '3');
    expect(find.byKey(const Key('foto_confira_mortalidade_natural')), findsOneWidget);
    expect(await contador(tester, 'locomotor'), '0');
    expect(find.byKey(const Key('foto_lido_mortalidade_locomotor')), findsNothing);
    expect(await contador(tester, 'refugo_caquetico'), '2');
    expect(find.byKey(const Key('foto_lido_mortalidade_refugo_caquetico')), findsOneWidget);
    expect(await contador(tester, 'outros'), '1', reason: 'eliminado sem grupo vai para "outros"');
    expect(tester.takeException(), isNull);
    await fechar(tester);
  });

  testWidgets('pesagem em caixas: as 12 pesagens da folha entram na lista, com a tara da folha', (tester) async {
    api.leitura = leituraPesagemCaixas();
    await abrir(tester, const NovaPesagemScreen(loteId: 'lote-1'));
    await preencher(tester);

    expect(api.tipoPedido, 'pesagem');
    expect(find.text('12 pesagens lidas.'), findsOneWidget);
    expect(texto(tester, 'pesagem_grupo_0_peso'), '25.400');
    expect(texto(tester, 'pesagem_grupo_0_quantidade'), '10');
    expect(find.byKey(const Key('foto_lido_pesagem_grupo_0')), findsOneWidget);
    expect(find.text('Lido da foto'), findsNothing, reason: 'lista longa: só a faixa verde');
    expect(padrao.valor.taraG, 1200, reason: 'a tara escrita na folha vale para as próximas');
    expect(padrao.valor.avesPorPesagem, 10);
    // A última caixa e a duvidosa também estão na lista.
    await tester.scrollUntilVisible(find.byKey(const Key('pesagem_grupo_11_peso')), 300,
        scrollable: find.byType(Scrollable).first);
    expect(texto(tester, 'pesagem_grupo_11_peso'), '25.700');
    await tester.scrollUntilVisible(find.byKey(const Key('foto_confira_pesagem_grupo_6')), -300,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('foto_confira_pesagem_grupo_6')), findsOneWidget);
    // O Salvar conta as 120 aves (peso líquido, sem a tara).
    expect(find.textContaining('120 aves'), findsOneWidget);
    await fechar(tester);
  });

  testWidgets('pesagem sem tara nem aves na folha: mantém o padrão do aparelho', (tester) async {
    padrao.valor = const PesagemPadrao(taraG: 800, avesPorPesagem: 5);
    api.leitura = leituraBase('pesagem')
      ..['pesagem'] = {
        'data': _hoje,
        'pesos_g': [],
        'pesos_confira': [],
        'grupos': [
          {'quantidade': 0, 'peso_total_g': 12800, 'peso_medio_g': 0, 'confira': false},
          {'quantidade': 0, 'peso_total_g': 13300, 'peso_medio_g': 0, 'confira': false},
        ],
        'confira': [],
      };
    await abrir(tester, const NovaPesagemScreen(loteId: 'lote-1'));
    await preencher(tester);
    expect(texto(tester, 'pesagem_grupo_0_peso'), '12.800');
    expect(texto(tester, 'pesagem_grupo_0_quantidade'), '5', reason: 'as aves por pesagem do aparelho');
    expect(texto(tester, 'pesagem_grupo_1_peso'), '13.300');
    expect(padrao.valor.taraG, 800);
    expect(find.text('2 pesagens lidas.'), findsOneWidget);
    await fechar(tester);
  });

  testWidgets('pesagem ave a ave: todos os pesos entram, o duvidoso marcado', (tester) async {
    api.leitura = leituraBase('pesagem')
      ..['pesagem'] = {
        'data': _hoje,
        'pesos_g': [2450, 2380, 2510, 2290, 2620, 2405, 1850, 2470],
        'pesos_confira': [6],
        'grupos': [],
        'confira': [],
      };
    await abrir(tester, const NovaPesagemScreen(loteId: 'lote-1'));
    await preencher(tester);
    expect(find.text('8 pesagens lidas (ave a ave).'), findsOneWidget);
    await mostrar(tester, 'pesagem_ave_resumo');
    expect(find.textContaining('8 aves pesadas'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('foto_confira_pesagem_ave_6')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('foto_confira_pesagem_ave_6')), findsOneWidget);
    expect(find.byKey(const Key('foto_confira_pesagem_ave_5')), findsNothing);
    await fechar(tester);
  });

  testWidgets('fonte 1,6: pesagem preenchida sem vazar e Salvar acima da barra', (tester) async {
    api.leitura = leituraPesagemCaixas();
    await abrir(tester, const NovaPesagemScreen(loteId: 'lote-1'), escala: 1.6);
    acimaDaBarra(tester, 'preencher_foto');
    await tester.tap(find.byKey(const Key('preencher_foto')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Câmera ou Galeria cabe na fonte 1,6');
    await tester.tap(find.byKey(const Key('preencher_foto_galeria')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('aviso_foto')), findsOneWidget);
    acimaDaBarra(tester, 'pesagem_salvar');
    await fechar(tester);
  });

  group('erros deixam o formulário como estava', () {
    testWidgets('sem internet', (tester) async {
      api.erro = const NetworkException();
      await abrir(tester, const NovoRecebimentoScreen(loteId: 'lote-1'));
      await tester.enterText(find.byKey(const Key('recebimento_quantidade')), '1.000');
      await preencher(tester);
      expect(find.byKey(const Key('preencher_foto_erro')), findsOneWidget);
      expect(find.textContaining('Sem internet'), findsOneWidget);
      expect(find.textContaining('continua funcionando'), findsOneWidget);
      await tester.tap(find.byKey(const Key('preencher_foto_erro_ok')));
      await tester.pumpAndSettle();
      expect(texto(tester, 'recebimento_quantidade'), '1.000');
      expect(find.byKey(const Key('aviso_foto')), findsNothing);
      await fechar(tester);
    });

    testWidgets('sem internet já na verificação de autorização', (tester) async {
      when(() => priv.fetchStatus()).thenThrow(const NetworkException());
      await abrir(tester, const NovaMortalidadeScreen(loteId: 'lote-1'));
      await preencher(tester);
      expect(find.textContaining('Sem internet'), findsOneWidget);
      expect(seletor.camera, isNull, reason: 'nem abre a câmera');
      await fechar(tester);
    });

    testWidgets('foto de outro tipo', (tester) async {
      api.leitura = leituraBase('mortalidade', legivel: false, tipoDiferente: true);
      await abrir(tester, const NovaMortalidadeScreen(loteId: 'lote-1'));
      await tester.tap(find.byKey(const Key('contador_natural_mais')));
      await tester.pumpAndSettle();
      await preencher(tester);
      expect(find.textContaining('não parece ser de mortalidade'), findsOneWidget);
      await tester.tap(find.byKey(const Key('preencher_foto_erro_ok')));
      await tester.pumpAndSettle();
      expect(await contador(tester, 'natural'), '1');
      expect(find.byKey(const Key('aviso_foto')), findsNothing);
      await fechar(tester);
    });

    testWidgets('foto ilegível', (tester) async {
      api.leitura = leituraBase('pesagem', legivel: false);
      await abrir(tester, const NovaPesagemScreen(loteId: 'lote-1'));
      await preencher(tester);
      expect(find.textContaining('Não consegui ler a foto'), findsOneWidget);
      await tester.tap(find.byKey(const Key('preencher_foto_erro_ok')));
      await tester.pumpAndSettle();
      expect(texto(tester, 'pesagem_grupo_0_peso'), '');
      expect(find.byKey(const Key('aviso_foto')), findsNothing);
      await fechar(tester);
    });
  });
}
