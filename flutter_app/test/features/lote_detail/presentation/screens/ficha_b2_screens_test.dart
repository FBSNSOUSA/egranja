import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/data/ficha_api.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/assistencia_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/ficha_b2_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_consumo_agua_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/tabs/lote_ambiente_tab.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/tabs/lote_ficha_tab.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';
import 'package:egranja_flutter/features/sanidade/presentation/screens/novo_medicamento_screen.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Telas da ficha do lote, página 3 (Onda B2): leitura do hidrômetro
/// (D118), medicamento completo (D121), aba Ambiente (D123/D124) e os cards
/// da aba Ficha (D122, D125). Tudo grava no aparelho e vai para a fila.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  String iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final hoje = DateTime.now();
  final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(const Duration(days: 10));

  Future<void> gravarLote(WidgetTester tester, {String? obs}) async {
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'galpao', {'id': 'g-1', 'granja_id': 'gr-1', 'nome': 'Galpão 3'});
      await store.applyServerRecord('u1', 'lote', {
        'id': 'lote-1',
        'galpao_id': 'g-1',
        'data_alojamento': iso(aloj),
        'quantidade': 10000,
        'tipo': 'Misto',
        'status': 'ativo',
        'observacoes_parceiro': ?obs,
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });
    });
  }

  Future<void> pumpTela(WidgetTester tester, Widget tela, {List<Override> extras = const []}) async {
    tester.view.physicalSize = const Size(700, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('inicio'))),
      GoRoute(path: '/form', builder: (_, _) => Scaffold(body: tela)),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...offlineOverrides(store),
        papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
        dossieProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        causasMortalidadeProvider.overrideWith((ref) async => const <CausaMortalidade>[]),
        iotAmbienteProvider.overrideWith((ref, id) async => const <int, IotDia>{}),
        intervaloLotesProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        resumoAguaProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        balancoRacaoProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        planoPesagemProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        completudeFichaProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        ...extras,
      ],
      child: MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
    ));
    router.push('/form');
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<List<({String op, Map<String, dynamic>? payload, String id})>> fila(WidgetTester tester, String entity) async {
    final ops = await tester.runAsync(() => store.outbox('u1'));
    return [
      for (final o in ops!)
        if (o.entity == entity)
          (op: o.action, id: o.entityId, payload: o.payloadJson == null ? null : jsonDecode(o.payloadJson!) as Map<String, dynamic>),
    ];
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, String chave) async {
    final f = find.byKey(Key(chave));
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(f, 400, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  group('leitura do hidrômetro (D118)', () {
    testWidgets('com leitura anterior abre no hidrômetro, mostra o consumo e grava a leitura', (tester) async {
      await gravarLote(tester);
      await tester.runAsync(() => store.applyServerRecord('u1', 'consumo_agua', {
            'id': 'a0',
            'lote_id': 'lote-1',
            'data': iso(aloj.add(const Duration(days: 1))),
            'leitura_hidrometro_m3': 1500.0,
            'lido_em': aloj.add(const Duration(days: 1, hours: 7)).toUtc().toIso8601String(),
            'quantidade_litros': null,
            'updated_at': 'v1',
          }));
      await pumpTela(tester, const NovoConsumoAguaScreen(loteId: 'lote-1'));

      expect(find.byKey(const Key('agua_leitura')), findsOneWidget, reason: 'abre no modo leitura');
      expect(find.byKey(const Key('agua_quantidade')), findsNothing);
      await tester.enterText(find.descendant(of: find.byKey(const Key('agua_leitura')), matching: find.byType(TextField)), '1504,25');
      await tester.pump();
      expect(find.textContaining('Consumo do dia: 4,250 m³ (4.250 L)'), findsOneWidget);

      await tocar(tester, 'agua_salvar');
      await settle(tester);
      final p = (await fila(tester, 'consumo_agua')).single.payload!;
      expect(p['leitura_hidrometro_m3'], 1504.25);
      expect(p['lido_em'], isNotNull);
      expect(p.containsKey('quantidade_litros'), isFalse, reason: 'o servidor deriva o consumo');
      await finish(tester);
    });

    testWidgets('leitura menor que a anterior é recusada; com troca de hidrômetro passa', (tester) async {
      await gravarLote(tester);
      await tester.runAsync(() => store.applyServerRecord('u1', 'consumo_agua', {
            'id': 'a0',
            'lote_id': 'lote-1',
            'data': iso(aloj.add(const Duration(days: 1))),
            'leitura_hidrometro_m3': 1500.0,
            'lido_em': aloj.add(const Duration(days: 1, hours: 7)).toUtc().toIso8601String(),
            'updated_at': 'v1',
          }));
      await pumpTela(tester, const NovoConsumoAguaScreen(loteId: 'lote-1'));
      final campo = find.descendant(of: find.byKey(const Key('agua_leitura')), matching: find.byType(TextField));
      await tester.enterText(campo, '12');
      await tocar(tester, 'agua_salvar');
      expect(find.textContaining('Menor que a leitura anterior'), findsOneWidget);
      expect(await fila(tester, 'consumo_agua'), isEmpty);

      await tocar(tester, 'agua_troca');
      expect(find.textContaining('Troca de hidrômetro'), findsOneWidget);
      await tocar(tester, 'agua_salvar');
      await settle(tester);
      final p = (await fila(tester, 'consumo_agua')).single.payload!;
      expect(p['troca_hidrometro'], true);
      expect(p['leitura_hidrometro_m3'], 12.0);
      await finish(tester);
    });
  });

  testWidgets('medicamento completo (D121): quantidade, partida, veterinário e liberação da carência', (tester) async {
    await gravarLote(tester);
    await pumpTela(tester, const NovoMedicamentoScreen(loteId: 'lote-1'));

    Finder campo(String k) => find.descendant(of: find.byKey(Key(k)), matching: find.byType(TextField));
    await tester.enterText(campo('med_nome'), 'Amoxicilina 50%');
    await tester.enterText(campo('med_quantidade'), '1,5');
    await tester.enterText(campo('med_partida'), 'P-778');
    await tester.enterText(campo('med_carencia'), '5');
    await tester.pump();
    expect(find.byKey(const Key('med_liberacao')), findsOneWidget);
    await tester.enterText(campo('med_vet_nome'), 'Dra. Ana Souza');
    await tester.enterText(campo('med_vet_crmv'), 'GO 1234');
    await tester.enterText(campo('med_prescricao'), 'Receita 42');
    await tocar(tester, 'med_salvar');
    await settle(tester);

    final p = (await fila(tester, 'medicamento')).single.payload!;
    expect(p['medicamento'], 'Amoxicilina 50%');
    expect(p['quantidade'], 1.5);
    expect(p['unidade'], 'mL');
    expect(p['partida'], 'P-778');
    expect(p['periodo_carencia_dias'], 5);
    expect(p['veterinario_nome'], 'Dra. Ana Souza');
    expect(p['veterinario_crmv'], 'GO 1234');
    expect(p['prescricao'], 'Receita 42');
    expect(p['data_fim'], isNotNull);
    expect(p['lote_id'], 'lote-1');
    await finish(tester);
  });

  testWidgets('aba Ambiente (D123/D124): desvio do dia, sugestão e X na grade dia × equipamento', (tester) async {
    await gravarLote(tester);
    final dia2 = iso(aloj.add(const Duration(days: 2)));
    await tester.runAsync(() => store.applyServerRecord('u1', 'ambiencia', {
          'id': 'amb2',
          'lote_id': 'lote-1',
          'data': dia2,
          'temperatura_min': 28.0,
          'temperatura_max': 35.0,
          'umidade_min': 55.0,
          'umidade_max': 65.0,
          'updated_at': 'v1',
        }));
    await pumpTela(tester, const LoteAmbienteTab(loteId: 'lote-1'), extras: [
      iotAmbienteProvider.overrideWith((ref, id) async => {
            5: (tempMin: 24.0, tempMax: 28.0, umidMin: 60.0, umidMax: 70.0),
          }),
    ]);

    expect(find.byKey(const Key('card_grafico_temperatura')), findsOneWidget);
    expect(find.byType(GraficoTemperatura), findsOneWidget);
    expect(find.byType(GraficoUmidade), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('card_desvios')), 400, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Dia 2 ('), findsOneWidget);
    expect(find.byKey(const Key('sugestao_2_exaustor')), findsOneWidget);

    await tocar(tester, 'grade_2_exaustor');
    await settle(tester);
    final ops = await fila(tester, 'acao_ambiente');
    expect(ops.single.payload!['equipamento'], 'exaustor');
    expect(ops.single.payload!['data'], dia2);
    expect(ops.single.payload!['motivo'], 'temperatura_alta');
    expect(find.text('X'), findsOneWidget);

    // Desmarcar: exclui (o registro ainda não enviado sai da fila).
    await tocar(tester, 'grade_2_exaustor');
    await settle(tester);
    expect(find.text('X'), findsNothing);
    await finish(tester);
  });

  testWidgets('aba Ambiente: registrar mínima e máxima do dia', (tester) async {
    await gravarLote(tester);
    await pumpTela(tester, const LoteAmbienteTab(loteId: 'lote-1'));
    await tocar(tester, 'ambiente_registrar');
    await tester.enterText(find.byKey(const Key('ambiente_tmin')), '22,5');
    await tester.enterText(find.byKey(const Key('ambiente_tmax')), '29');
    await tester.enterText(find.byKey(const Key('ambiente_umax')), '68');
    await tocar(tester, 'ambiente_salvar');
    await settle(tester);
    final p = (await fila(tester, 'ambiencia')).single.payload!;
    expect(p['temperatura_min'], 22.5);
    expect(p['temperatura_max'], 29.0);
    expect(p['umidade_max'], 68.0);
    expect(p['data'], iso(DateTime.now()));
    expect(find.byKey(const Key('ambiente_hoje_texto')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('aba Ficha, página 3: grade de água, produto químico, intervalo e observações', (tester) async {
    await gravarLote(tester, obs: 'Lote com boa uniformidade.');
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'consumo_agua', {
        'id': 'a1',
        'lote_id': 'lote-1',
        'data': iso(aloj.add(const Duration(days: 1))),
        'leitura_hidrometro_m3': 100.0,
        'lido_em': aloj.add(const Duration(days: 1, hours: 7)).toUtc().toIso8601String(),
        'updated_at': 'v1',
      });
      await store.applyServerRecord('u1', 'consumo_agua', {
        'id': 'a2',
        'lote_id': 'lote-1',
        'data': iso(aloj.add(const Duration(days: 2))),
        'leitura_hidrometro_m3': 103.0,
        'quantidade_litros': 3000.0,
        'lido_em': aloj.add(const Duration(days: 2, hours: 7)).toUtc().toIso8601String(),
        'updated_at': 'v1',
      });
    });
    await pumpTela(tester, const LoteFichaTab(loteId: 'lote-1'), extras: [
      intervaloLotesProvider.overrideWith((ref, id) async => const IntervaloLotes(
            inicio: '2026-10-01',
            fim: '2026-11-01',
            dias: 31,
            limpezaGalpao: '2026-10-05',
            desinfeccaoGalpao: '2026-10-10',
            desinfeccaoCaixaAgua: '2026-10-12',
            caixaAguaFonte: 'higienizacao',
            pendentes: ['silo'],
            produtos: ['Glutaraldeído'],
          )),
    ]);

    await tester.scrollUntilVisible(find.byKey(const Key('card_agua_grade')), 400, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    expect(find.textContaining('Total do lote: 3,000 m³'), findsOneWidget);

    await tocar(tester, 'ficha_novo_quimico');
    await tester.enterText(find.byKey(const Key('quimico_produto')), 'Glutaraldeído');
    await tester.enterText(find.byKey(const Key('quimico_quantidade')), '2');
    await tester.enterText(find.byKey(const Key('quimico_diluicao')), '1:200');
    await tocar(tester, 'quimico_salvar');
    await settle(tester);
    final p = (await fila(tester, 'produto_quimico')).single.payload!;
    expect(p['produto'], 'Glutaraldeído');
    expect(p['finalidade'], 'desinfeccao');
    expect(p['quantidade'], 2.0);
    expect(p['unidade'], 'L');
    expect(p['diluicao'], '1:200');

    await tester.scrollUntilVisible(find.byKey(const Key('card_intervalo')), 400, scrollable: find.byType(Scrollable).first);
    expect(find.text('Desinfecção do silo'), findsOneWidget);
    expect(find.text('Pela higienização da caixa'), findsOneWidget);
    expect(find.textContaining('31 dias'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const Key('card_obs_parceiro')), 400, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<Text>(find.byKey(const Key('obs_parceiro_texto'))).data, 'Lote com boa uniformidade.');
    expect(find.byKey(const Key('obs_parceiro_editar')), findsOneWidget);
    await finish(tester);
  });
}
