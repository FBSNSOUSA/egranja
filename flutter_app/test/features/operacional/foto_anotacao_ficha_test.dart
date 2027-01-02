import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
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

class _FakeApi implements OperacionalApi {
  Map<String, dynamic> leitura = {};
  final List<String> confirmadas = [];

  @override
  Future<Map<String, dynamic>> lerFotoAnotacao(String loteId,
          {required Uint8List bytes, String contentType = 'image/jpeg', String nome = 'anotacao.jpg', String? data, String? tipoEsperado}) async =>
      leitura;

  @override
  Future<void> confirmarMidia(String midiaId) async => confirmadas.add(midiaId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSeletor implements SeletorFoto {
  @override
  Future<FotoEscolhida?> escolher({required bool camera}) async =>
      FotoEscolhida(bytes: Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]), mime: 'image/png', nome: 'ficha.png');
}

class _MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

final _hoje = _iso(DateTime.now());
final _ontem = _iso(DateTime.now().subtract(const Duration(days: 1)));
final _aloj = _iso(DateTime.now().subtract(const Duration(days: 20)));

Map<String, dynamic> _base(String tipo, {int pagina = 0, String modelo = ''}) => {
      'tipo': tipo,
      'tipo_confira': false,
      'legivel': true,
      'texto_lido': '',
      'data': _hoje,
      'modelo': modelo,
      'pagina_ficha': pagina,
      'pesagem': {'data': _hoje, 'pesos_g': [], 'pesos_confira': [], 'grupos': [], 'confira': []},
      'mortalidades': [],
      'recebimentos': [],
      'gta': {'direcao': 'entrada', 'quantidade': 0, 'vacinacoes': [], 'confira': []},
      'recebimento_pintos': {'data': _aloj, 'lido': false, 'mortos_chegada': 0, 'confira': []},
      'cloro_ph': [],
      'hidrometro': [],
      'medicamentos': [],
      'avaliacao_tecnica': {'modelo': 'PLAN_AGR_9014_r12', 'visitas': [], 'orientacoes': []},
      'midia_id': 'm1',
      'aviso': 'Nada foi gravado.',
    };

/// Onda C2 (D137): páginas da ficha da integradora e e-GTA pela foto, com a
/// conferência e a gravação pelo sync.
void main() {
  group('domínio', () {
    test('LeituraFoto lê os blocos da ficha e ignora os vazios', () {
      final vazio = LeituraFoto.fromJson(_base(TipoDocumento.hidrometro, pagina: 3));
      expect(vazio.gta, isNull);
      expect(vazio.recebimentoPintos, isNull);
      expect(vazio.paginaFicha, 3);
      expect(vazio.tipoConhecido, isTrue);

      final l = LeituraFoto.fromJson(_base(TipoDocumento.mortalidade, pagina: 2)
        ..['mortalidades'] = [
          {'data': _ontem, 'quantidade': 31, 'causa': 'Refugo', 'grupo': 'refugo_caquetico', 'tipo_baixa': 'eliminado', 'confira': []},
        ]
        ..['avaliacao_tecnica'] = {
          'visitas': [
            {
              'realizada_em': '${_hoje}T10:00:00-03:00',
              'avaliacoes': [
                {'item_codigo': 'gas_amonia', 'resultado': 'nao_conforme', 'marca': 'X'},
              ],
              'visto': true,
              'confira': ['hora'],
            }
          ],
          'orientacoes': [
            {'data': _hoje, 'texto': 'Manter papel', 'confira': []},
          ],
        });
      expect(l.mortalidades.single.grupo, 'refugo_caquetico');
      expect(l.mortalidades.single.tipoBaixa, 'eliminado');
      expect(l.visitas.single.visto, isTrue);
      expect(l.visitas.single.confira, {'hora'});
      expect(l.orientacoes.single.valores['texto'], 'Manter papel');
    });

    test('texto do campo e volta ao valor do sync', () {
      const data = CampoFicha('d', 'Data', TipoCampoFicha.data, obrigatorio: true);
      const hora = CampoFicha('h', 'Hora', TipoCampoFicha.dataHora);
      const dec = CampoFicha('x', 'Peso', TipoCampoFicha.decimal);
      const sn = CampoFicha('s', 'Água', TipoCampoFicha.simNao);
      expect(textoDoCampo(data, '2026-11-20'), '20/11/2026');
      expect(valorDoCampo(data, '20/11/2026'), '2026-11-20');
      expect(textoDoCampo(hora, '2026-11-19T15:00'), '19/11/2026 15:00');
      expect(valorDoCampo(hora, '19/11/2026 15:00'), '2026-11-19T15:00');
      expect(textoDoCampo(dec, 47.5), '47,5');
      expect(valorDoCampo(dec, '1.250,5'), 1250.5);
      expect(textoDoCampo(sn, true), 'sim');
      expect(valorDoCampo(sn, 'nao'), false);
      expect(valorDoCampo(dec, ''), isNull);
      expect(() => valorDoCampo(data, ''), throwsFormatException);
      expect(() => valorDoCampo(data, '31/02/2026'), throwsFormatException);
    });

    test('payload de cada registro da ficha no formato do sync', () {
      final gta = payloadDaFicha(
          TipoDocumento.gta,
          {'direcao': 'entrada', 'numero': 'PR 1', 'vacinacoes': [{'vacina': 'Marek'}], 'confira': ['placa'], 'placa': ''},
          {'femeas': 4000, 'quantidade': 4000, 'lacre': null},
          loteId: 'L1');
      expect(gta, {
        'direcao': 'entrada',
        'numero': 'PR 1',
        'vacinacoes': [{'vacina': 'Marek'}],
        'femeas': 4000,
        'quantidade': 4000,
        'lote_id': 'L1',
      });

      final rec = payloadDaFicha(TipoDocumento.recebimentoPintos, {'data': _aloj, 'lido': true, 'mortos_chegada': 15},
          {'chegada_em': '2026-11-20T02:30', 'agua_bebedouro': true},
          loteId: 'L1');
      expect(rec, {'mortos_chegada': 15, 'chegada_em': '2026-11-20T02:30', 'agua_bebedouro': true, 'lote_id': 'L1'});

      final cloro = payloadDaFicha(TipoDocumento.cloroPh, {'ponto': 'caixa'}, {'data': '2026-12-08', 'ppm': 3.0, 'ph': 7.2},
          loteId: 'L1', galpaoId: 'G1');
      expect(cloro['galpao_id'], 'G1');
      expect(cloro['ponto'], 'caixa');
      expect(cloro['ppm'], 3.0);
      expect(DateTime.parse(cloro['medido_em'] as String).toLocal().hour, 8);

      final agua = payloadDaFicha(TipoDocumento.hidrometro, const {}, {'data': '2026-11-21', 'leitura_hidrometro_m3': 1250.5},
          loteId: 'L1');
      expect(agua['leitura_hidrometro_m3'], 1250.5);
      expect(agua.containsKey('quantidade_litros'), isFalse);
      expect(agua['lido_em'], isNotNull);
      final litros = payloadDaFicha(TipoDocumento.hidrometro, const {}, {'data': '2026-11-21', 'quantidade_litros': 1600.0},
          loteId: 'L1');
      expect(litros, {'lote_id': 'L1', 'data': '2026-11-21', 'quantidade_litros': 1600.0});

      expect(entidadeDaFicha(TipoDocumento.recebimentoPintos), SyncEntity.loteRecebimento);
      expect(entidadeDaFicha(TipoDocumento.cloroPh), SyncEntity.medicaoCloro);
      expect(entidadeDaFicha(TipoDocumento.hidrometro), SyncEntity.consumoAgua);
    });

    test('payload da visita: só itens com resultado', () {
      const v = VisitaLida(realizadaEm: '2026-12-08T10:00:00-03:00');
      final p = payloadDaVisita(v, [
        {'item_codigo': 'gas_amonia', 'resultado': 'nao_conforme', 'marca': 'X'},
        {'item_codigo': 'sistema_aquecimento', 'resultado': 'ok', 'observacao': '30 C'},
        {'item_codigo': 'nebulizacao', 'resultado': null},
      ], loteId: 'L1', modelo: 'PLAN_AGR_9014_r12');
      expect(p['realizada_em'], '2026-12-08T10:00:00-03:00');
      expect(p['avaliacoes'], [
        {'item_codigo': 'gas_amonia', 'resultado': 'nao_conforme', 'midia_ids': <String>[]},
        {'item_codigo': 'sistema_aquecimento', 'resultado': 'ok', 'observacao': '30 C', 'midia_ids': <String>[]},
      ]);
      expect(p.containsKey('visto'), isFalse, reason: 'o visto digital é do técnico');
    });
  });

  group('tela', () {
    late AppDatabase db;
    late LocalStore store;
    late _FakeApi api;
    late _MockPrivacidadeApi priv;

    setUp(() {
      db = memoryDb();
      store = LocalStore(db);
      api = _FakeApi();
      priv = _MockPrivacidadeApi();
      when(() => priv.fetchStatus()).thenAnswer((_) async => PrivacidadeStatus(
            versaoAtual: '1',
            versaoAceita: '1',
            aceiteVigente: true,
            consentimentos: [
              for (final t in [TipoConsentimento.audioImagem, TipoConsentimento.iaExterna])
                Consentimento(tipo: t, descricao: '', concedido: true),
            ],
          ));
    });
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await store.applyServerRecord('u1', 'galpao', {'id': 'G1', 'granja_id': 'gr-1', 'nome': 'Galpão 1'});
        await store.applyServerRecord('u1', 'lote', {
          'id': 'L1',
          'galpao_id': 'G1',
          'data_alojamento': _aloj,
          'quantidade': 10000,
          'tipo': 'Misto',
          'status': 'ativo',
          'created_at': '2026-01-01T00:00:00Z',
          'updated_at': '2026-01-01T00:00:00Z',
        });
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...offlineOverrides(store),
          operacionalApiProvider.overrideWithValue(api),
          seletorFotoProvider.overrideWithValue(_FakeSeletor()),
          privacidadeApiProvider.overrideWithValue(priv),
          causasMortalidadeProvider.overrideWith((ref) async => const [
                CausaMortalidade(codigo: 'Indefinida', nome: 'Indefinida'),
                CausaMortalidade(codigo: 'Natural', nome: 'Natural', grupoFicha: 'natural', tiposAceitos: 'natural'),
                CausaMortalidade(codigo: 'Refugo', nome: 'Refugo', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
              ]),
        ],
        child: const MaterialApp(home: Scaffold(body: FotoAnotacaoConteudo(loteId: 'L1'))),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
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

    Future<List<Map<String, dynamic>>> payloads(WidgetTester tester, String entity) async {
      final ops = await tester.runAsync(() => store.outbox('u1'));
      return ops!.where((o) => o.entity == entity).map((o) => jsonDecode(o.payloadJson!) as Map<String, dynamic>).toList();
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('e-GTA: confere os campos e grava a GTA de entrada com as vacinações lidas', (tester) async {
      api.leitura = _base(TipoDocumento.gta, modelo: 'e-GTA')
        ..['gta'] = {
          'direcao': 'entrada',
          'numero': 'PR 167292 AF',
          'data_emissao': _ontem,
          'procedencia_nome': 'Incubatório Sul',
          'procedencia_uf': 'PR',
          'femeas': 4000,
          'quantidade': 4000,
          'placa': 'AY63679',
          'codigo_autenticidade': '4132167292',
          'vacinacoes': [
            {'vacina': 'Marek', 'data': _ontem},
          ],
          'confira': ['placa'],
        };
      await pump(tester);
      await lerFoto(tester);

      expect(find.byKey(const Key('foto_tipo_gta')), findsOneWidget);
      expect(find.text('PR 167292 AF'), findsOneWidget);
      expect(find.textContaining('Vacinação no incubatório: Marek'), findsOneWidget);
      expect(find.text('Confira: a IA não teve certeza'), findsOneWidget, reason: 'placa duvidosa');
      expect(find.byKey(const Key('foto_formulario')), findsNothing);
      expect(await payloads(tester, SyncEntity.gta), isEmpty, reason: 'nada gravado antes de confirmar');

      await tester.enterText(find.byKey(const Key('foto_gta_0_placa')), 'AYB6367');
      await confirmar(tester);

      final g = (await payloads(tester, SyncEntity.gta)).single;
      expect(g['lote_id'], 'L1');
      expect(g['direcao'], 'entrada');
      expect(g['numero'], 'PR 167292 AF');
      expect(g['placa'], 'AYB6367');
      expect(g['femeas'], 4000);
      expect(g['data_emissao'], _ontem);
      expect(g['vacinacoes'], [
        {'vacina': 'Marek', 'data': _ontem},
      ]);
      expect(g.containsKey('confira'), isFalse);
      expect(api.confirmadas, ['m1']);
      await finish(tester);
    });

    testWidgets('página 1: recebimento dos pintos com sim/não e opções; atualiza o do lote', (tester) async {
      api.leitura = _base(TipoDocumento.recebimentoPintos, pagina: 1, modelo: 'PLAN_AGR_9014')
        ..['recebimento_pintos'] = {
          'data': _aloj,
          'carregamento_em': '${_aloj}T01:00',
          'chegada_em': '${_aloj}T02:30',
          'peso_medio_pinto_g': 47,
          'mortos_chegada': 15,
          'aspecto': 'bom',
          'agua_bebedouro': true,
          'lido': true,
          'confira': ['uniformidade'],
        };
      await pump(tester);
      await tester.runAsync(() => store.applyServerRecord('u1', 'lote_recebimento',
          {'id': 'R1', 'lote_id': 'L1', 'chegada_em': '${_aloj}T03:00', 'mortos_chegada': 2}));
      await lerFoto(tester);

      expect(find.byKey(const Key('foto_pagina_ficha')), findsOneWidget);
      await tester.tap(find.byKey(const Key('foto_recebimento_pintos_0_uniformidade_regular')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('foto_recebimento_pintos_0_racao_comedouro_sim')));
      await tester.pumpAndSettle();
      await confirmar(tester);

      final ops = await tester.runAsync(() => store.outbox('u1'));
      final op = ops!.singleWhere((o) => o.entity == SyncEntity.loteRecebimento);
      expect(op.entityId, 'R1', reason: 'um recebimento por lote');
      final r = jsonDecode(op.payloadJson!) as Map<String, dynamic>;
      expect(r['chegada_em'], '${_aloj}T02:30');
      expect(r['mortos_chegada'], 15);
      expect(r['peso_medio_pinto_g'], 47);
      expect(r['uniformidade'], 'regular');
      expect(r['aspecto'], 'bom');
      expect(r['racao_comedouro'], true);
      expect(r['agua_bebedouro'], true);
      expect(r.containsKey('lido'), isFalse);
      await finish(tester);
    });

    testWidgets('página 2: cloro e pH vão para o galpão; mortalidade da grade guarda o tipo', (tester) async {
      api.leitura = _base(TipoDocumento.cloroPh, pagina: 2)
        ..['cloro_ph'] = [
          {'data': _hoje, 'ponto': 'caixa', 'ppm': 3, 'ph': 7.2, 'confira': []},
          {'data': _ontem, 'ponto': 'caixa', 'ppm': 0.5, 'acao_corretiva': 'Ajustado o dosador', 'confira': ['ph']},
        ]
        ..['mortalidades'] = [
          {'data': _ontem, 'quantidade': 31, 'causa': 'Refugo', 'grupo': 'refugo_caquetico', 'tipo_baixa': 'eliminado', 'confira': []},
        ];
      await pump(tester);
      await lerFoto(tester);

      await tester.tap(find.byKey(const Key('foto_cloro_ph_remover_1')));
      await tester.pumpAndSettle();
      await confirmar(tester);
      final c = (await payloads(tester, SyncEntity.medicaoCloro)).single;
      expect(c['galpao_id'], 'G1');
      expect(c['ppm'], 3);
      expect(c['ph'], 7.2);
      expect(c['ponto'], 'caixa');
      expect(c['origem'], 'manual');

      // A mesma página tem mortalidade: passa para ela e grava com o tipo.
      expect(find.byKey(const Key('foto_aviso_restante')), findsOneWidget);
      await confirmar(tester);
      final m = (await payloads(tester, SyncEntity.mortalidade)).single;
      expect(m['causa'], 'Refugo');
      expect(m['tipo_baixa'], 'eliminado');
      expect(m['quantidade'], 31);
      await finish(tester);
    });

    testWidgets('página 3: hidrômetro exige leitura ou consumo; medicamento com carência', (tester) async {
      api.leitura = _base(TipoDocumento.hidrometro, pagina: 3)
        ..['hidrometro'] = [
          {'data': _ontem, 'dia': 19, 'leitura_hidrometro_m3': 1250.5, 'confira': []},
          {'data': _hoje, 'dia': 20, 'confira': []},
        ]
        ..['medicamentos'] = [
          {
            'data_inicio': _ontem,
            'medicamento': 'Enrofloxacina 10%',
            'quantidade': 2,
            'unidade': 'L',
            'periodo_carencia_dias': 7,
            'confira': [],
          },
        ];
      await pump(tester);
      await lerFoto(tester);

      await confirmar(tester);
      expect(find.text('Informe a leitura do hidrômetro ou o consumo do dia.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('foto_hidrometro_1_quantidade_litros')), '1.600');
      await confirmar(tester);
      final a = await payloads(tester, SyncEntity.consumoAgua);
      expect(a, hasLength(2));
      expect(a.first['leitura_hidrometro_m3'], 1250.5);
      expect(a.last['quantidade_litros'], 1600);

      await tester.tap(find.byKey(const Key('foto_tipo_medicamento')));
      await tester.pumpAndSettle();
      await confirmar(tester);
      final med = (await payloads(tester, SyncEntity.medicamento)).single;
      expect(med['medicamento'], 'Enrofloxacina 10%');
      expect(med['periodo_carencia_dias'], 7);
      expect(med['unidade'], 'L');
      expect(med['lote_id'], 'L1');
      await finish(tester);
    });

    testWidgets('página 4: visita com a matriz conferida e orientações ligadas à visita', (tester) async {
      api.leitura = _base(TipoDocumento.avaliacao, pagina: 4)
        ..['avaliacao_tecnica'] = {
          'modelo': 'PLAN_AGR_9014_r12',
          'visitas': [
            {
              'data': _hoje,
              'realizada_em': '${_hoje}T10:00:00-03:00',
              'avaliacoes': [
                {'item_codigo': 'gas_amonia', 'resultado': 'nao_conforme', 'marca': 'X'},
                {'item_codigo': 'sistema_aquecimento', 'resultado': 'ok', 'observacao': '30 C', 'marca': '30 C'},
              ],
              'visto': true,
              'confira': [],
            }
          ],
          'orientacoes': [
            {'data': _hoje, 'texto': 'Manter papel até 14 dias', 'confira': []},
          ],
        };
      await pump(tester);
      await lerFoto(tester);

      expect(find.text('Gás amônia ("X")'), findsOneWidget);
      expect(find.textContaining('Visto do técnico no papel'), findsOneWidget);
      await tester.tap(find.byKey(const Key('foto_item_gas_amonia_resultado')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Atenção').last);
      await tester.pumpAndSettle();
      await confirmar(tester);

      final v = (await payloads(tester, SyncEntity.visitaTecnica)).single;
      expect(v['lote_id'], 'L1');
      expect(v['realizada_em'], '${_hoje}T10:00:00-03:00');
      final itens = (v['avaliacoes'] as List).cast<Map<String, dynamic>>();
      expect(itens.firstWhere((i) => i['item_codigo'] == 'gas_amonia')['resultado'], 'atencao');
      expect(itens.firstWhere((i) => i['item_codigo'] == 'sistema_aquecimento')['observacao'], '30 C');
      final ops = await tester.runAsync(() => store.outbox('u1'));
      final visitaId = ops!.singleWhere((o) => o.entity == SyncEntity.visitaTecnica).entityId;
      final o = (await payloads(tester, SyncEntity.orientacaoTecnica)).single;
      expect(o['texto'], 'Manter papel até 14 dias');
      expect(o['visita_id'], visitaId);
      expect(o['data'], _hoje);
      await finish(tester);
    });
  });
}
