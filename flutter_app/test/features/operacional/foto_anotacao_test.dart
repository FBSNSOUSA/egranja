import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagens_provider.dart';
import 'package:egranja_flutter/features/operacional/data/operacional_api.dart';
import 'package:egranja_flutter/features/operacional/domain/foto_anotacao.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/foto_anotacao_screen.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../../helpers/offline_test_helpers.dart';

class FakeApi implements OperacionalApi {
  Map<String, dynamic> leitura = {};
  Object? erro;
  int leituras = 0;
  final List<String> confirmadas = [];

  @override
  Future<Map<String, dynamic>> lerFotoAnotacao(String loteId,
      {required Uint8List bytes, String contentType = 'image/jpeg', String nome = 'anotacao.jpg', String? data, String? tipoEsperado}) async {
    leituras++;
    if (erro != null) throw erro!;
    return leitura;
  }

  @override
  Future<void> confirmarMidia(String midiaId) async => confirmadas.add(midiaId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSeletor implements SeletorFoto {
  int chamadas = 0;

  @override
  Future<FotoEscolhida?> escolher({required bool camera}) async {
    chamadas++;
    return FotoEscolhida(bytes: Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]), mime: 'image/png', nome: 'folha.png');
  }
}

class MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

PrivacidadeStatus _status({required bool consentido}) => PrivacidadeStatus(
      versaoAtual: '1',
      versaoAceita: '1',
      aceiteVigente: true,
      consentimentos: [
        for (final t in [TipoConsentimento.audioImagem, TipoConsentimento.iaExterna])
          Consentimento(tipo: t, descricao: '', concedido: consentido),
      ],
    );

String _hoje() {
  final d = DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String _ontem() {
  final d = DateTime.now().subtract(const Duration(days: 1));
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

const _pesos = [2450, 2380, 2510, 2290, 2620, 2405, 1850, 2470];

Map<String, dynamic> _base(String tipo, {bool legivel = true, bool tipoConfira = false}) => {
      'tipo': tipo,
      'tipo_confira': tipoConfira,
      'legivel': legivel,
      'texto_lido': '',
      'data': _hoje(),
      'pesagem': {'data': _hoje(), 'pesos_g': [], 'pesos_confira': [], 'grupos': [], 'confira': []},
      'mortalidades': [],
      'recebimentos': [],
      'midia_id': 'm1',
      'aviso': 'Nada foi gravado.',
    };

void main() {
  late AppDatabase db;
  late LocalStore store;
  late FakeApi api;
  late FakeSeletor seletor;
  late MockPrivacidadeApi priv;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    api = FakeApi();
    seletor = FakeSeletor();
    priv = MockPrivacidadeApi();
    when(() => priv.fetchStatus()).thenAnswer((_) async => _status(consentido: true));
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {Size tamanho = const Size(900, 2600), LeituraInicialFoto? inicial}) async {
    tester.view.physicalSize = tamanho;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...offlineOverrides(store),
        operacionalApiProvider.overrideWithValue(api),
        seletorFotoProvider.overrideWithValue(seletor),
        privacidadeApiProvider.overrideWithValue(priv),
        causasMortalidadeProvider.overrideWith((ref) async => const [
              CausaMortalidade(codigo: 'Indefinida', nome: 'Indefinida'),
              CausaMortalidade(codigo: 'Ascite', nome: 'Ascite'),
              CausaMortalidade(codigo: 'Refugo', nome: 'Refugo', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
            ]),
      ],
      child: MaterialApp(home: Scaffold(body: FotoAnotacaoConteudo(loteId: 'L1', inicial: inicial))),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<List<Map<String, dynamic>>> payloads(WidgetTester tester, String entity) async {
    final ops = await tester.runAsync(() => store.outbox('u1'));
    return ops!.where((o) => o.entity == entity).map((o) => jsonDecode(o.payloadJson!) as Map<String, dynamic>).toList();
  }

  Future<void> lerFoto(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('foto_galeria')));
    await settle(tester);
  }

  Future<void> confirmar(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('foto_confirmar')));
    await tester.tap(find.byKey(const Key('foto_confirmar')));
    await settle(tester);
  }

  testWidgets('pesagem: mostra a foto, os pesos com "confira" e o resumo do domínio; só grava ao confirmar', (tester) async {
    api.leitura = _base(TipoDocumento.pesagem)
      ..['pesagem'] = {'data': _hoje(), 'pesos_g': _pesos, 'pesos_confira': [6], 'grupos': [], 'confira': []};
    await pump(tester);
    await lerFoto(tester);

    expect(seletor.chamadas, 1);
    expect(api.leituras, 1);
    expect(find.byKey(const Key('foto_imagem')), findsOneWidget);
    for (var i = 0; i < _pesos.length; i++) {
      expect(find.byKey(Key('foto_peso_$i')), findsOneWidget);
    }
    expect(find.byKey(const Key('foto_peso_confira_6')), findsOneWidget);
    expect(find.byKey(const Key('foto_peso_confira_0')), findsNothing);

    // Resumo calculado pelo código de domínio (ResumoPesagem / estatisticaPesagem).
    final est = estatisticaPesagem([for (final p in _pesos) p.toDouble()]);
    expect(find.byKey(const Key('foto_resumo_pesagem')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('pesagem_painel_uniformidade'))).data,
        NumberUtils.formatPercentage(est.uniformidadePct!));
    expect(tester.widget<Text>(find.byKey(const Key('pesagem_painel_media'))).data, contains('2.372'),
        reason: 'média de 8 aves = 18.975 g / 8');
    expect(find.textContaining('Nada foi gravado ainda'), findsOneWidget);
    expect(await payloads(tester, SyncEntity.pesagem), isEmpty, reason: 'nada salvo antes de confirmar');

    // Tira o peso duvidoso (1.850 g) e confirma.
    await tester.tap(find.byKey(const Key('foto_peso_remover_6')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('foto_peso_7')), findsNothing);
    await confirmar(tester);

    final p = await payloads(tester, SyncEntity.pesagem);
    expect(p, hasLength(1));
    expect(p.single['metodo'], 'ave_a_ave');
    expect(p.single['pesos_g'], [2450, 2380, 2510, 2290, 2620, 2405, 2470]);
    expect(p.single['lote_id'], 'L1');
    expect(p.single['data'], _hoje());
    expect(api.confirmadas, ['m1'], reason: 'a foto vira comprovante ao salvar');
    await finish(tester);
  });

  // D144: "Conferir tudo na foto de anotação" no formulário abre a tela já
  // na conferência, com a leitura feita (não lê de novo).
  testWidgets('leitura vinda do formulário abre direto na conferência', (tester) async {
    final leitura = LeituraFoto.fromJson(_base(TipoDocumento.pesagem)
      ..['pesagem'] = {'data': _hoje(), 'pesos_g': _pesos, 'pesos_confira': [6], 'grupos': [], 'confira': []});
    await pump(tester,
        inicial: LeituraInicialFoto(
            foto: FotoEscolhida(bytes: Uint8List.fromList([137, 80, 78, 71]), mime: 'image/png', nome: 'f.png'),
            leitura: leitura));
    expect(api.leituras, 0);
    expect(seletor.chamadas, 0);
    expect(find.byKey(const Key('foto_peso_7')), findsOneWidget);
    expect(find.byKey(const Key('foto_peso_confira_6')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('mortalidade: troca o tipo, volta, tira uma linha e salva com a causa', (tester) async {
    api.leitura = _base(TipoDocumento.mortalidade)
      ..['mortalidades'] = [
        {'data': _ontem(), 'quantidade': 3, 'causa': 'Ascite', 'confira': []},
        {'data': _hoje(), 'quantidade': 2, 'causa': 'Refugo', 'confira': ['quantidade']},
      ];
    await pump(tester);
    await lerFoto(tester);

    expect(find.byKey(const Key('foto_mort_qtd_0')), findsOneWidget);
    expect(find.byKey(const Key('foto_mort_confira_1')), findsOneWidget);
    expect(find.byKey(const Key('foto_mort_confira_0')), findsNothing);
    expect(find.text('Confira a quantidade'), findsOneWidget);

    // O usuário muda o tipo para nota de ração e volta: os dados lidos ficam.
    await tester.tap(find.text('Nota de ração'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('foto_rec_kg_0')), findsOneWidget, reason: 'linha vazia para digitar');
    expect(find.byKey(const Key('foto_mort_qtd_0')), findsNothing);
    await tester.tap(find.text('Mortalidade'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('foto_mort_qtd_1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('foto_mort_remover_1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('foto_mort_qtd_1')), findsNothing);
    await confirmar(tester);

    final m = await payloads(tester, SyncEntity.mortalidade);
    expect(m, hasLength(1));
    expect(m.single['quantidade'], 3);
    expect(m.single['causa'], 'Ascite');
    expect(m.single['data'], _ontem());
    expect(m.single['observacao'], kObservacaoFoto);
    expect(await payloads(tester, SyncEntity.recebimentoRacao), isEmpty);
    await finish(tester);
  });

  testWidgets('folha com pesagem e mortalidade: salva uma, passa para a outra e confirma a foto uma vez só', (tester) async {
    api.leitura = _base(TipoDocumento.pesagem)
      ..['pesagem'] = {'data': _hoje(), 'pesos_g': _pesos, 'pesos_confira': [], 'grupos': [], 'confira': []}
      ..['mortalidades'] = [
        {'data': _hoje(), 'quantidade': 4, 'causa': 'Ascite', 'confira': []},
      ];
    await pump(tester);
    await lerFoto(tester);
    await confirmar(tester);

    expect(await payloads(tester, SyncEntity.pesagem), hasLength(1));
    expect(find.byKey(const Key('foto_aviso_restante')), findsOneWidget);
    expect(find.textContaining('Ainda há mortalidade lida na foto'), findsOneWidget);
    expect(find.byKey(const Key('foto_mort_qtd_0')), findsOneWidget, reason: 'passou para a mortalidade');
    expect(find.byKey(const Key('foto_descartar')), findsOneWidget);
    expect(api.confirmadas, ['m1']);

    await confirmar(tester);
    final m = await payloads(tester, SyncEntity.mortalidade);
    expect(m, hasLength(1));
    expect(m.single['quantidade'], 4);
    expect(await payloads(tester, SyncEntity.pesagem), hasLength(1), reason: 'a pesagem não é gravada de novo');
    expect(api.confirmadas, ['m1'], reason: 'a foto vira comprovante uma vez só');
    expect(find.byKey(const Key('foto_galeria')), findsOneWidget, reason: 'nada mais a salvar: sai da conferência');
    await finish(tester);
  });

  testWidgets('folha com dois tipos: descartar o restante sai sem gravar o segundo', (tester) async {
    api.leitura = _base(TipoDocumento.mortalidade)
      ..['pesagem'] = {'data': _hoje(), 'pesos_g': _pesos, 'pesos_confira': [], 'grupos': [], 'confira': []}
      ..['mortalidades'] = [
        {'data': _hoje(), 'quantidade': 2, 'causa': 'Ascite', 'confira': []},
      ];
    await pump(tester);
    await lerFoto(tester);
    await confirmar(tester);
    expect(find.textContaining('Ainda há pesagem lida na foto'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('foto_descartar')));
    await tester.tap(find.byKey(const Key('foto_descartar')));
    await tester.pumpAndSettle();
    expect(await payloads(tester, SyncEntity.mortalidade), hasLength(1));
    expect(await payloads(tester, SyncEntity.pesagem), isEmpty);
    expect(find.byKey(const Key('foto_galeria')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('nota de ração: marca o tipo e os campos a conferir e grava o recebimento', (tester) async {
    api.leitura = _base(TipoDocumento.recebimento, tipoConfira: true)
      ..['recebimentos'] = [
        {
          'data_recebimento': _hoje(),
          'quantidade_kg': 5000,
          'tipo_racao_nome': 'Inicial',
          'fornecedor': 'Rações Boa Safra',
          'lote_racao': 'R-778',
          'numero_nota': '4521',
          'confira': ['lote_racao'],
        },
      ];
    await pump(tester);
    await lerFoto(tester);

    expect(find.byKey(const Key('foto_tipo_confira')), findsOneWidget);
    expect(find.byKey(const Key('foto_rec_confira_0')), findsOneWidget);
    expect(find.text('Nota 4521'), findsOneWidget);
    expect(find.text('Confira o lote da ração'), findsOneWidget);
    await confirmar(tester);

    final r = await payloads(tester, SyncEntity.recebimentoRacao);
    expect(r, hasLength(1));
    expect(r.single['quantidade_kg'], 5000);
    expect(r.single['tipo_racao_nome'], 'Inicial');
    expect(r.single['fornecedor'], 'Rações Boa Safra');
    expect(r.single['lote_racao'], 'R-778');
    expect(r.single['movimento'], 'recebimento_fabrica');
    await finish(tester);
  });

  testWidgets('foto ilegível: diz que não leu, mostra o texto e deixa digitar', (tester) async {
    api.leitura = _base(TipoDocumento.desconhecido, legivel: false)..['texto_lido'] = 'mort 4';
    await pump(tester);
    await lerFoto(tester);

    expect(find.byKey(const Key('foto_nao_leu')), findsOneWidget);
    expect(find.textContaining('Não consegui ler a foto'), findsOneWidget);
    expect(find.byKey(const Key('foto_texto_lido')), findsOneWidget);
    expect(find.byKey(const Key('foto_confirmar')), findsNothing, reason: 'sem tipo não há o que salvar');

    await tester.tap(find.text('Mortalidade'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('foto_mort_qtd_0')).first, '4');
    await confirmar(tester);

    final m = await payloads(tester, SyncEntity.mortalidade);
    expect(m.single['quantidade'], 4);
    expect(m.single['causa'], 'Indefinida');
    await finish(tester);
  });

  testWidgets('erro da IA: mensagem simples e digitação manual na mesma tela', (tester) async {
    api.erro = const ServerException(code: 'IA_INDISPONIVEL', message: 'A leitura de foto está indisponível no momento. Digite os valores manualmente.');
    await pump(tester);
    await lerFoto(tester);

    expect(find.byKey(const Key('foto_erro')), findsOneWidget);
    expect(find.textContaining('indisponível no momento'), findsOneWidget);
    expect(find.byKey(const Key('foto_tentar_de_novo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('foto_digitar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('foto_tipo')), findsOneWidget);
    expect(find.byKey(const Key('foto_nao_leu')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('não salva pesagem sem pesos nem com o tipo vazio', (tester) async {
    api.leitura = _base(TipoDocumento.pesagem)
      ..['pesagem'] = {'data': _hoje(), 'pesos_g': [2400], 'pesos_confira': [], 'grupos': [], 'confira': []};
    await pump(tester);
    await lerFoto(tester);
    await tester.tap(find.byKey(const Key('foto_peso_remover_0')));
    await tester.pumpAndSettle();
    await confirmar(tester);
    expect(find.byKey(const Key('foto_erro_salvar')), findsOneWidget);
    expect(find.text('Informe ao menos um peso.'), findsOneWidget);
    expect(await payloads(tester, SyncEntity.pesagem), isEmpty);
    expect(api.confirmadas, isEmpty, reason: 'sem salvar, a foto continua pendente');
    await finish(tester);
  });

  testWidgets('sem consentimento e recusado: não abre a câmera nem envia', (tester) async {
    when(() => priv.fetchStatus()).thenAnswer((_) async => _status(consentido: false));
    await pump(tester);
    await tester.tap(find.byKey(const Key('foto_galeria')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dialog_consentimento_foto')), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_foto_recusar')));
    await tester.pumpAndSettle();
    expect(seletor.chamadas, 0);
    expect(api.leituras, 0);
    await finish(tester);
  });

  testWidgets('tela estreita (celular): foto acima dos campos, sem estouro', (tester) async {
    api.leitura = _base(TipoDocumento.mortalidade)
      ..['mortalidades'] = [
        {'data': _hoje(), 'quantidade': 3, 'causa': 'Ascite', 'confira': ['data']},
      ];
    await pump(tester, tamanho: const Size(360, 1600));
    await lerFoto(tester);
    expect(tester.takeException(), isNull);
    final foto = tester.getTopLeft(find.byKey(const Key('foto_imagem')));
    final tipo = tester.getTopLeft(find.byKey(const Key('foto_tipo')));
    expect(foto.dy, lessThan(tipo.dy));
    await finish(tester);
  });

  group('domínio', () {
    test('amostrasDaPesagem: pesos individuais e grupos no formato do criar()', () {
      expect(amostrasDaPesagem([2450, 0, 2380.4], [(10, 2400), (0, 2000)]), [
        {'quantidade': 1, 'peso_g': 2450},
        {'quantidade': 1, 'peso_g': 2380},
        {'quantidade': 10, 'peso_g': 24000},
      ]);
    });

    test('LeituraFoto.fromJson lê blocos vazios e nulos', () {
      final l = LeituraFoto.fromJson({'tipo': 'desconhecido', 'data': '2026-12-08', 'pesagem': null, 'midia_id': null});
      expect(l.tipoConhecido, isFalse);
      expect(l.pesagem.data, '2026-12-08');
      expect(l.pesagem.temDados, isFalse);
      expect(l.midiaId, isNull);
      expect(l.mortalidades, isEmpty);
    });
  });
}
