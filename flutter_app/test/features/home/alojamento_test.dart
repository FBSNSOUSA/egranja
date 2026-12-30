import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/features/home/domain/alojamento.dart';
import 'package:egranja_flutter/features/home/presentation/screens/novo_lote_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/alojamento_cards.dart';

import '../../helpers/offline_test_helpers.dart';

/// Onda A (D103, D104, D108, D109): regras do alojamento no app, o assistente
/// "Alojamento" gravando offline e os cards do detalhe do lote.
void main() {
  group('regras do alojamento', () {
    test('formação soma as origens, deriva tipo e linhagem e desconta os mortos na chegada', () {
      final f = calcularFormacao(const [
        OrigemLote(id: 'a', incubatorio: 'Inc. A', quantidadeAlojada: 9325, sexo: 'Femea', linhagemCodigo: 'RO_95TM1'),
        OrigemLote(id: 'b', incubatorio: 'Inc. B', quantidadeAlojada: 9300, sexo: 'Femea', linhagemCodigo: 'RO_95TM1'),
      ], mortosChegada: 25);
      expect(f.alojada, 18625);
      expect(f.tipo, 'Femea');
      expect(f.linhagem, 'Ross 308');
      expect(f.avesAlojadas, 18600);

      final misto = calcularFormacao(const [
        OrigemLote(id: 'a', incubatorio: 'A', quantidadeAlojada: 100, sexo: 'Femea', linhagemCodigo: 'CB_500'),
        OrigemLote(id: 'b', incubatorio: 'B', quantidadeAlojada: 300, sexo: 'Macho', linhagemCodigo: 'RO_95TM1'),
      ]);
      expect(misto.tipo, 'Misto');
      expect(misto.linhagem, 'Ross 308', reason: 'linhagem de maior quantidade');
    });

    test('linhagem canônica pelo código da integradora', () {
      expect(linhagemCanonica('RO_95TM1'), 'Ross 308');
      expect(linhagemCanonica('cb_500'), 'Cobb 500');
      expect(linhagemCanonica('HUBBARD'), 'Hubbard');
      expect(linhagemCanonica('XYZ'), isNull);
      expect(linhagemCanonica(null), isNull);
    });

    test('recebimento calcula transporte, queda de temperatura e alertas', () {
      final a = analisarRecebimento(
        carregamento: DateTime(2026, 12, 8, 15),
        chegada: DateTime(2026, 12, 9, 2, 30),
        tempCarregamento: 31.0,
        tempChegada: 27.5,
        tempAviario: 29,
        mortosChegada: 100,
        recebidos: 18625,
      );
      expect(a.tempoTransporteMin, 690);
      expect(a.tempoTransporteTexto, '11 h 30 min');
      expect(a.quedaPinteiraC, 3.5);
      expect(a.alertas,
          ['transporte_longo', 'queda_temperatura_pinteira', 'aviario_frio', 'mortos_chegada_alto']);

      final ok = analisarRecebimento(
        carregamento: DateTime(2026, 12, 9, 6),
        chegada: DateTime(2026, 12, 9, 9),
        tempCarregamento: 31,
        tempChegada: 30,
        tempAviario: 32,
        mortosChegada: 10,
        recebidos: 18625,
      );
      expect(ok.alertas, isEmpty);
      expect(ok.tempoTransporteTexto, '3 h');
    });

    test('hora civil vai e volta sem fuso', () {
      expect(horaIso(DateTime(2026, 12, 9, 2, 5)), '2026-12-09T02:05');
      expect(lerHora('2026-12-09T02:05:00Z'), DateTime(2026, 12, 9, 2, 5));
      expect(lerHora('2026-12-09T02:05:00+00:00'), DateTime(2026, 12, 9, 2, 5));
      expect(lerHora(null), isNull);
    });
  });

  group('telas', () {
    late AppDatabase db;
    late LocalStore store;

    setUp(() async {
      db = memoryDb();
      store = LocalStore(db);
    });
    tearDown(() => db.close());

    Future<List<({String entity, String? parent, Map<String, dynamic> payload})>> fila(WidgetTester tester) async {
      final ops = await tester.runAsync(() => store.outbox('u1'));
      return [
        for (final o in ops!)
          (entity: o.entity, parent: o.parentId, payload: jsonDecode(o.payloadJson!) as Map<String, dynamic>),
      ];
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    Future<void> preencher(WidgetTester tester, String chave, String texto) async {
      final f = find.byKey(Key(chave));
      await tester.ensureVisible(f);
      await tester.enterText(f, texto);
      await tester.pump();
    }

    Future<void> tocar(WidgetTester tester, String chave) async {
      final f = find.byKey(Key(chave));
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('assistente: galpão → origens → recebimento → vacina e GTA de entrada, tudo na fila do sync',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => store.applyServerRecord(
          'u1', 'galpao', {'id': 'P1', 'granja_id': 'G1', 'nome': 'Aviário 1', 'updated_at': 'v'}));

      final router = GoRouter(initialLocation: '/', routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('Início'))),
        GoRoute(
          path: '/novo',
          builder: (_, _) => Scaffold(body: NovoLoteScreen(verificarVazio: (_, _, _) async => null)),
        ),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...offlineOverrides(store),
          connectivityProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ));
      router.push('/novo');
      await settle(tester);

      // Passo 1: o único galpão já vem escolhido.
      expect(find.text('Passo 1 de 4'), findsOneWidget);
      expect(find.textContaining('Você está offline'), findsOneWidget);
      await preencher(tester, 'aloj_codigo', '2609');
      await preencher(tester, 'aloj_cama', '3');
      await tocar(tester, 'aloj_proximo');

      // Passo 2: duas origens da ficha da integradora.
      expect(find.text('Passo 2 de 4'), findsOneWidget);
      await tocar(tester, 'aloj_com_origens');
      await tocar(tester, 'aloj_proximo');
      expect(find.text('Passo 2 de 4'), findsOneWidget, reason: 'sem origem não avança');

      for (final (inc, qtd) in [('Incubatório Sul', '12510'), ('Incubatório Norte', '12510')]) {
        await tocar(tester, 'aloj_add_origem');
        await preencher(tester, 'origem_incubatorio', inc);
        await preencher(tester, 'origem_alojada', qtd);
        await preencher(tester, 'origem_linhagem', 'CB_500');
        expect(find.text('Curva: Cobb 500'), findsOneWidget);
        await preencher(tester, 'origem_idade', '42');
        if (inc == 'Incubatório Norte') {
          await tester.tap(find.text('Macho').last);
          await tester.pump();
        }
        await tocar(tester, 'origem_ok');
      }
      expect(find.byKey(const Key('aloj_total_origens')), findsOneWidget);
      expect(find.textContaining('25.020 pintos em 2 origens'), findsOneWidget);
      expect(find.textContaining('Lote: Misto · Cobb 500'), findsOneWidget);
      await tocar(tester, 'aloj_proximo');

      // Passo 3: recebimento com mortos na chegada e aviário frio.
      expect(find.text('Passo 3 de 4'), findsOneWidget);
      await tocar(tester, 'aloj_com_recebimento');
      await preencher(tester, 'aloj_mortos', '20');
      await preencher(tester, 'aloj_temp_aviario', '28');
      await preencher(tester, 'aloj_temp_carr', '31');
      await preencher(tester, 'aloj_temp_cheg', '30');
      expect(find.textContaining('Aves alojadas: 25.000'), findsOneWidget);
      expect(find.byKey(const Key('aloj_alerta_aviario_frio')), findsOneWidget);
      expect(find.byKey(const Key('aloj_alerta_queda_temperatura_pinteira')), findsNothing);
      expect(find.textContaining('a validar pelo veterinário'), findsOneWidget);
      await tocar(tester, 'aloj_uniformidade_bom');
      await tocar(tester, 'aloj_proximo');

      // Passo 4: uma vacina do incubatório e a GTA de entrada.
      expect(find.text('Passo 4 de 4'), findsOneWidget);
      await tocar(tester, 'aloj_add_vacina');
      await tester.tap(find.text('HVT-IBD (vetorizada)'));
      await tester.pump();
      await preencher(tester, 'vacina_fabricante', 'Ceva');
      await tocar(tester, 'vacina_ok');
      expect(find.text('HVT-IBD (vetorizada)'), findsOneWidget);

      await tocar(tester, 'aloj_com_gta');
      await preencher(tester, 'aloj_gta_numero', 'SC 104233 AF');
      await preencher(tester, 'aloj_gta_procedencia', 'Integradora Sul');
      await preencher(tester, 'aloj_gta_femeas', '12510');
      await preencher(tester, 'aloj_gta_machos', '12510');
      await preencher(tester, 'aloj_gta_vacinas', 'Marek, Bouba');
      expect(find.textContaining('Aves alojadas: 25.000'), findsWidgets);
      expect(find.text('Concluir alojamento'), findsOneWidget);
      await tocar(tester, 'aloj_proximo');
      await settle(tester);

      expect(find.text('Início'), findsOneWidget, reason: 'voltou após salvar');

      final ops = await fila(tester);
      expect(ops.map((o) => o.entity).toList(), [
        SyncEntity.lote,
        SyncEntity.loteOrigem,
        SyncEntity.loteOrigem,
        SyncEntity.loteRecebimento,
        SyncEntity.vacinacao,
        SyncEntity.gta,
      ], reason: 'pai antes dos filhos');

      final lote = ops.first.payload;
      final loteId = (await tester.runAsync(() => store.outbox('u1')))!.first.entityId;
      expect(lote['quantidade'], 25000, reason: 'soma das origens menos os mortos na chegada');
      expect(lote['tipo'], 'Misto');
      expect(lote['linhagem'], 'Cobb 500');
      expect(lote['codigo_integradora'], '2609');
      expect(lote['cama_ciclo'], 3);
      expect(lote['galpao_id'], 'P1');

      final origens = ops.where((o) => o.entity == SyncEntity.loteOrigem).map((o) => o.payload).toList();
      expect(origens.map((o) => o['sexo']), ['Femea', 'Macho']);
      expect(origens.first['linhagem'], 'Cobb 500');
      expect(origens.first['idade_matriz_semanas'], 42);
      expect(ops.skip(1).every((o) => o.parent == loteId), isTrue);

      final rec = ops.firstWhere((o) => o.entity == SyncEntity.loteRecebimento).payload;
      expect(rec['mortos_chegada'], 20);
      expect(rec['temp_aviario'], 28.0);
      expect(rec['uniformidade'], 'bom');

      final vac = ops.firstWhere((o) => o.entity == SyncEntity.vacinacao).payload;
      expect(vac['local'], 'incubatorio');
      expect(vac['vacina'], 'HVT-IBD (vetorizada)');
      expect(vac['fabricante'], 'Ceva');
      expect(vac.containsKey('_origem'), isFalse);

      final gta = ops.firstWhere((o) => o.entity == SyncEntity.gta).payload;
      expect(gta['direcao'], 'entrada');
      expect(gta['numero'], 'SC 104233 AF');
      expect(gta['procedencia_nome'], 'Integradora Sul');
      expect(gta['femeas'], 12510);
      expect(gta.containsKey('data_abate'), isFalse);
      expect((gta['vacinacoes'] as List).map((v) => v['vacina']), ['Marek', 'Bouba']);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('assistente sem origens usa as aves digitadas', (tester) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => store.applyServerRecord(
          'u1', 'galpao', {'id': 'P1', 'granja_id': 'G1', 'nome': 'Aviário 1', 'updated_at': 'v'}));
      final router = GoRouter(initialLocation: '/', routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('Início'))),
        GoRoute(
          path: '/novo',
          builder: (_, _) => Scaffold(body: NovoLoteScreen(verificarVazio: (_, _, _) async => null)),
        ),
      ]);
      await tester.pumpWidget(ProviderScope(
        overrides: [...offlineOverrides(store), connectivityProvider.overrideWith((ref) => Stream.value(true))],
        child: MaterialApp.router(routerConfig: router),
      ));
      router.push('/novo');
      await settle(tester);

      await tocar(tester, 'aloj_proximo');
      await preencher(tester, 'aloj_quantidade', '18000');
      await tocar(tester, 'aloj_proximo');
      await tocar(tester, 'aloj_proximo');
      expect(find.textContaining('Aves alojadas: 18.000'), findsOneWidget);
      await tocar(tester, 'aloj_proximo');
      await settle(tester);

      final ops = await fila(tester);
      expect(ops.map((o) => o.entity), [SyncEntity.lote]);
      expect(ops.single.payload['quantidade'], 18000);
      expect(ops.single.payload.containsKey('cama_ciclo'), isFalse, reason: 'servidor usa a anterior + 1');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('cards de Formação do lote e Recebimento no detalhe, com alertas', (tester) async {
      await tester.runAsync(() async {
        for (final o in [
          {'id': 'o1', 'incubatorio': 'Incubatório Sul', 'quantidade_alojada': 9325, 'sexo': 'Femea', 'linhagem_codigo': 'RO_95TM1', 'idade_matriz_semanas': 41},
          {'id': 'o2', 'incubatorio': 'Incubatório Norte', 'quantidade_alojada': 9300, 'sexo': 'Femea', 'linhagem_codigo': 'RO_95TM1'},
        ]) {
          await store.applyServerRecord('u1', SyncEntity.loteOrigem, {...o, 'lote_id': 'L1', 'updated_at': 'v'});
        }
        await store.applyServerRecord('u1', SyncEntity.loteRecebimento, {
          'id': 'r1', 'lote_id': 'L1', 'updated_at': 'v',
          'carregamento_em': '2026-12-08T15:00:00Z', 'chegada_em': '2026-12-09T02:30:00Z',
          'temp_pinteira_carregamento': 31.0, 'temp_pinteira_chegada': 27.5, 'temp_aviario': 32.0,
          'mortos_chegada': 25, 'uniformidade': 'bom',
        });
      });

      await tester.pumpWidget(ProviderScope(
        overrides: offlineOverrides(store),
        child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: AlojamentoCards(loteId: 'L1')))),
      ));
      await settle(tester);

      expect(find.byKey(const Key('card_formacao_lote')), findsOneWidget);
      expect(find.text('Formação do lote'), findsOneWidget);
      expect(find.textContaining('Total: 18.625 pintos · Fêmea · Ross 308'), findsOneWidget);
      expect(find.textContaining('Alojadas após mortos na chegada: 18.600'), findsOneWidget);

      expect(find.byKey(const Key('card_recebimento')), findsOneWidget);
      expect(find.text('11 h 30 min'), findsOneWidget);
      expect(find.byKey(const Key('recebimento_alerta_transporte_longo')), findsOneWidget);
      expect(find.byKey(const Key('recebimento_alerta_queda_temperatura_pinteira')), findsOneWidget);
      expect(find.byKey(const Key('recebimento_alerta_aviario_frio')), findsNothing);
      expect(find.text('Bom'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('sem origens nem recebimento os cards não aparecem', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: offlineOverrides(store),
        child: const MaterialApp(home: Scaffold(body: AlojamentoCards(loteId: 'L9'))),
      ));
      await settle(tester);
      expect(find.byKey(const Key('card_formacao_lote')), findsNothing);
      expect(find.byKey(const Key('card_recebimento')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
