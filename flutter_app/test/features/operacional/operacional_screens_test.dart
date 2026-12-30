import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/agua_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/pragas_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/romaneio_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/tarefas_screen.dart';

import '../../helpers/offline_test_helpers.dart';

/// Widget tests das telas do P3-D: gravam no aparelho (Drift) e deixam o
/// payload certo na fila do sync.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget tela, {List<Override> extra = const []}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...offlineOverrides(store),
        // Sem rede nos testes: o resumo do servidor falha e a tela usa o padrao.
        resumoAguaProvider.overrideWith((ref, id) => throw Exception('offline')),
        ...extra,
      ],
      child: MaterialApp(home: Scaffold(body: tela)),
    ));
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

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pumpAndSettle();
  }

  testWidgets('cloro: "2,5" ppm mostra semaforo verde e grava no aparelho', (tester) async {
    await pump(tester, const AguaConteudo(galpaoId: 'GP1'));

    await tester.enterText(find.byKey(const Key('cloro_ppm')).first, '2,5');
    await tester.pump();
    expect(find.text('Dentro da faixa'), findsWidgets);

    await tester.tap(find.byKey(const Key('cloro_salvar')));
    await settle(tester);

    final sent = await payloads(tester, SyncEntity.medicaoCloro);
    expect(sent.single['ppm'], 2.5);
    expect(sent.single['ponto'], 'caixa');
    expect(sent.single['galpao_id'], 'GP1');
    expect(sent.single['origem'], 'manual');
    await finish(tester);
  });

  testWidgets('cloro com pH fora da faixa (D120): pede a ação corretiva e grava pH e ação', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const AguaConteudo(galpaoId: 'GP1'));
    Finder campo(String k) => find.descendant(of: find.byKey(Key(k)), matching: find.byType(TextField));

    await tester.enterText(campo('cloro_ppm'), '2,5');
    await tester.pump();
    expect(find.byKey(const Key('cloro_acao_corretiva')), findsNothing, reason: 'tudo na faixa');

    await tester.enterText(campo('cloro_ph'), '8,9');
    await tester.pump();
    expect(find.byKey(const Key('cloro_ph_semaforo')), findsOneWidget);
    expect(find.byKey(const Key('cloro_acao_corretiva')), findsOneWidget);
    await tester.enterText(campo('cloro_acao_corretiva'), 'Ajustado o acidificante');

    await tester.tap(find.byKey(const Key('cloro_salvar')));
    await settle(tester);
    final sent = (await payloads(tester, SyncEntity.medicaoCloro)).single;
    expect(sent['ppm'], 2.5);
    expect(sent['ph'], 8.9);
    expect(sent['acao_corretiva'], 'Ajustado o acidificante');
    await finish(tester);
  });

  testWidgets('cloro fora da faixa: 0,2 ppm mostra vermelho', (tester) async {
    await pump(tester, const AguaConteudo(galpaoId: 'GP1'));
    await tester.enterText(find.byKey(const Key('cloro_ppm')).first, '0,2');
    await tester.pump();
    expect(find.text('Fora da faixa'), findsWidgets);
    await finish(tester);
  });

  testWidgets('cloro: valor vazio e recusado sem gravar', (tester) async {
    await pump(tester, const AguaConteudo(galpaoId: 'GP1'));
    await tester.tap(find.byKey(const Key('cloro_salvar')));
    await tester.pumpAndSettle();
    expect(find.text('Informe o valor em ppm'), findsOneWidget);
    expect(await payloads(tester, SyncEntity.medicaoCloro), isEmpty);
    await finish(tester);
  });

  testWidgets('pragas: novo ponto e inspecao "sem atividade" em um toque', (tester) async {
    await pump(tester, const PragasConteudo(galpaoId: 'GP1'));

    await tester.tap(find.byKey(const Key('ponto_novo')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ponto_codigo')).first, 'R-01');
    await tester.tap(find.byKey(const Key('ponto_salvar')));
    await settle(tester);

    final pontos = await payloads(tester, SyncEntity.pontoPraga);
    expect(pontos.single['codigo'], 'R-01');
    expect(pontos.single['tipo'], 'isca');
    expect(pontos.single['periodicidade_dias'], 7);

    final id = (await tester.runAsync(() => store.list('u1', SyncEntity.pontoPraga)))!.single.id;
    await tester.tap(find.byKey(Key('inspecao_sem_$id')));
    await settle(tester);

    final insp = await payloads(tester, SyncEntity.inspecaoPraga);
    expect(insp.single['ponto_id'], id);
    expect(insp.single['atividade'], false);
    expect(insp.single['galpao_id'], 'GP1');
    await finish(tester);
  });

  testWidgets('pragas: armadilha de cascudinho grava a contagem de insetos (D131)', (tester) async {
    await pump(tester, const PragasConteudo(galpaoId: 'GP1'));

    await tester.tap(find.byKey(const Key('ponto_novo')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cascudinho'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ponto_codigo')).first, 'C-01');
    await tester.tap(find.byKey(const Key('ponto_salvar')));
    await settle(tester);
    expect((await payloads(tester, SyncEntity.pontoPraga)).single['tipo'], 'cascudinho');
    expect(find.textContaining('Armadilha de cascudinho'), findsOneWidget);

    final id = (await tester.runAsync(() => store.list('u1', SyncEntity.pontoPraga)))!.single.id;
    await tester.tap(find.byKey(Key('inspecao_com_$id')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('inspecao_contagem')).first, '35');
    await tester.tap(find.byKey(const Key('inspecao_salvar')));
    await settle(tester);

    final insp = await payloads(tester, SyncEntity.inspecaoPraga);
    expect(insp.single['contagem'], 35);
    expect(insp.single['atividade'], true);
    expect(find.textContaining('35 insetos'), findsOneWidget);
    await finish(tester);
  });

  Future<void> semearTarefa() => store.applyServerRecord('u1', SyncEntity.tarefa, {
        'id': 'T1',
        'granja_id': 'G1',
        'titulo': 'Trocar iscas',
        'status': 'pendente',
        'critica': false,
        'responsavel_id': 'u1',
        'prazo': '2020-01-01T00:00:00Z',
        'updated_at': '2026-12-01T00:00:00Z',
      });

  testWidgets('tarefas: o operador so conclui (sem Nova nem Excluir)', (tester) async {
    await semearTarefa();
    await pump(tester, const TarefasConteudo(granjaId: 'G1'),
        extra: [papelNaGranjaProvider.overrideWith((ref, id) async => 'operador')]);

    expect(find.byKey(const Key('tarefa_nova')), findsNothing);
    expect(find.byKey(const Key('tarefa_excluir_T1')), findsNothing);
    expect(find.text('Seu papel permite concluir tarefas.'), findsOneWidget);
    expect(find.textContaining('ATRASADA'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tarefa_concluir_T1')));
    await settle(tester);

    final sent = await payloads(tester, SyncEntity.tarefa);
    expect(sent.single['status'], 'concluida');
    expect(sent.single['titulo'], 'Trocar iscas');
    await finish(tester);
  });

  testWidgets('tarefas: o proprietario ve Nova e Excluir', (tester) async {
    await semearTarefa();
    await pump(tester, const TarefasConteudo(granjaId: 'G1'),
        extra: [papelNaGranjaProvider.overrideWith((ref, id) async => 'proprietario')]);
    expect(find.byKey(const Key('tarefa_nova')), findsOneWidget);
    expect(find.byKey(const Key('tarefa_excluir_T1')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('romaneio: kg viram gramas e o total entregue soma', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, const RomaneioConteudo(loteId: 'L1'));

    await tester.enterText(find.byKey(const Key('romaneio_aves')).first, '1000');
    await tester.enterText(find.byKey(const Key('romaneio_liquido')).first, '2450,5');
    await tester.enterText(find.byKey(const Key('romaneio_mortas')).first, '4');
    await tester.enterText(find.byKey(const Key('romaneio_condenadas')).first, '6');
    await tester.ensureVisible(find.byKey(const Key('romaneio_salvar')));
    await tester.tap(find.byKey(const Key('romaneio_salvar')));
    await settle(tester);

    final sent = await payloads(tester, SyncEntity.romaneio);
    expect(sent.single['aves_carregadas'], 1000);
    expect(sent.single['peso_liquido_g'], 2450500);
    expect(sent.single['mortas_chegada'], 4);
    expect(sent.single['condenadas'], 6);
    expect(sent.single['lote_id'], 'L1');
    expect(find.textContaining('990'), findsWidgets);
    expect(find.byKey(const Key('romaneio_aviso_ficha')), findsOneWidget, reason: 'primeiro caminhão leva a ficha (D132)');
    expect(find.text('Envie a ficha neste caminhão'), findsOneWidget);
    await finish(tester);
  });
}
