import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/features/lote_detail/data/ficha_api.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/assistencia_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/ficha_b2_provider.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_recebimento_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/tabs/lote_ficha_tab.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

const _causas = [
  CausaMortalidade(codigo: 'Natural', nome: 'Natural'),
  CausaMortalidade(codigo: 'Ascite', nome: 'Ascite'),
  CausaMortalidade(codigo: 'Problemas Locomotores', nome: 'Problema locomotor', grupoFicha: 'locomotor', tiposAceitos: 'ambos'),
  CausaMortalidade(codigo: 'Refugo', nome: 'Refugo', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
  CausaMortalidade(codigo: 'Caquetico', nome: 'Caquético', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
  CausaMortalidade(codigo: 'Eliminado Outros', nome: 'Eliminado – outros', grupoFicha: 'outros', tiposAceitos: 'eliminado'),
];

/// Telas da ficha do lote, página 2 (Onda B1): lançamento rápido (D114),
/// movimento de ração (D112) e a aba Ficha (D111, D112, D116).
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  String iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> gravarLote(WidgetTester tester, {int dias = 10}) async {
    final hoje = DateTime.now();
    final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(Duration(days: dias));
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'galpao', {'id': 'g-1', 'granja_id': 'gr-1', 'nome': 'Galpão 3'});
      await store.applyServerRecord('u1', 'lote', {
        'id': 'lote-1',
        'galpao_id': 'g-1',
        'data_alojamento': iso(aloj),
        'quantidade': 10000,
        'tipo': 'Misto',
        'status': 'ativo',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });
    });
  }

  Future<void> pumpTela(WidgetTester tester, Widget tela, {List<Override> extras = const []}) async {
    tester.view.physicalSize = const Size(600, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('inicio'))),
      GoRoute(path: '/form', builder: (_, _) => Scaffold(body: tela)),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...offlineOverrides(store),
        causasMortalidadeProvider.overrideWith((ref) async => _causas),
        papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
        dossieProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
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

  Future<List<Map<String, dynamic>>> payloads(WidgetTester tester, String entity) async {
    final ops = await tester.runAsync(() => store.outbox('u1'));
    return [
      for (final o in ops!)
        if (o.entity == entity && o.payloadJson != null) jsonDecode(o.payloadJson!) as Map<String, dynamic>,
    ];
  }

  Future<void> tocar(WidgetTester tester, String chave, {int vezes = 1}) async {
    for (var i = 0; i < vezes; i++) {
      if (find.byKey(Key(chave)).evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.byKey(Key(chave)), 400, scrollable: find.byType(Scrollable).first);
      }
      await tester.ensureVisible(find.byKey(Key(chave)));
      await tester.tap(find.byKey(Key(chave)));
      await tester.pumpAndSettle();
    }
  }

  group('lançamento rápido da mortalidade (D114)', () {
    testWidgets('abre com os 4 contadores da ficha e grava um registro por contador', (tester) async {
      await gravarLote(tester);
      await pumpTela(tester, const NovaMortalidadeScreen(loteId: 'lote-1'));

      for (final g in ['natural', 'locomotor', 'refugo_caquetico', 'outros']) {
        expect(find.byKey(Key('contador_$g')), findsOneWidget);
      }
      expect(find.text('Problema locomotor'), findsOneWidget);
      expect(find.text('Eliminado – outros'), findsWidgets);

      await tocar(tester, 'contador_natural_mais', vezes: 3);
      await tocar(tester, 'contador_locomotor_mais');
      await tocar(tester, 'contador_outros_mais', vezes: 2);
      await tocar(tester, 'contador_outros_menos');
      expect(find.text('Total do dia: 5 aves'), findsOneWidget);
      expect(find.text('Salvar lançamento do dia'), findsOneWidget);

      await tocar(tester, 'mortalidade_rapido_salvar');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      final ps = await payloads(tester, 'mortalidade');
      expect(ps, hasLength(3));
      final porCausa = {for (final p in ps) p['causa']: p};
      expect(porCausa['Natural']!['quantidade'], 3);
      expect(porCausa['Natural']!['tipo_baixa'], 'natural');
      expect(porCausa['Problemas Locomotores']!['tipo_baixa'], 'eliminado');
      expect(porCausa['Eliminado Outros']!['quantidade'], 1);
      expect(find.text('inicio'), findsOneWidget, reason: 'volta depois de salvar');
      await finish(tester);
    });

    testWidgets('o formulário detalhado filtra as causas pelo tipo de baixa', (tester) async {
      await gravarLote(tester);
      await pumpTela(tester, const NovaMortalidadeScreen(loteId: 'lote-1', detalhado: true));
      expect(find.byKey(const Key('mortalidade_tipo_baixa')), findsOneWidget);
      expect(find.byKey(const Key('contador_natural')), findsNothing);
      expect(find.byKey(const Key('mortalidade_quantidade')), findsOneWidget);
      // O link abaixo da data alterna entre detalhado e os contadores.
      await tocar(tester, 'mortalidade_modo');
      expect(find.byKey(const Key('contador_natural')), findsOneWidget);
      await tocar(tester, 'mortalidade_modo');
      expect(find.byKey(const Key('mortalidade_quantidade')), findsOneWidget);
      await finish(tester);
    });
  });

  group('movimento de ração (D112)', () {
    testWidgets('entre criadores pede o parceiro; fábrica pede o tipo e aceita a NF', (tester) async {
      await gravarLote(tester);
      await pumpTela(tester, const NovoRecebimentoScreen(loteId: 'lote-1'));
      // NF, origem e observação ficam em "Mais detalhes".
      await tocar(tester, 'recebimento_mais_detalhes');

      expect(find.byKey(const Key('recebimento_nf_numero')), findsOneWidget);
      expect(find.byKey(const Key('recebimento_parceiro')), findsNothing);

      await tocar(tester, 'movimento_transferido_criador');
      expect(find.byKey(const Key('recebimento_nf_numero')), findsNothing);
      expect(find.byKey(const Key('recebimento_parceiro')), findsOneWidget);
      expect(find.text('Tipo de ração (opcional)'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('recebimento_quantidade')), '1500');
      await tocar(tester, 'recebimento_salvar');
      expect(find.text('Informe o nome do parceiro.'), findsOneWidget);
      expect(await payloads(tester, 'recebimento_racao'), isEmpty);

      await tester.enterText(find.byKey(const Key('recebimento_parceiro')), 'Sítio Vizinho');
      await tocar(tester, 'recebimento_salvar');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      final p = (await payloads(tester, 'recebimento_racao')).single;
      expect(p['movimento'], 'transferido_criador');
      expect(p['contraparte_nome'], 'Sítio Vizinho');
      expect(p['quantidade_kg'], 1500.0);
      expect(p.containsKey('tipo_racao_nome'), isFalse);
      await finish(tester);
    });

    testWidgets('recebimento da fábrica sem tipo não salva', (tester) async {
      await gravarLote(tester);
      await pumpTela(tester, const NovoRecebimentoScreen(loteId: 'lote-1'));
      // NF, origem e observação ficam em "Mais detalhes".
      await tocar(tester, 'recebimento_mais_detalhes');
      await tester.enterText(find.byKey(const Key('recebimento_quantidade')), '12000');
      await tester.enterText(find.byKey(const Key('recebimento_nf_numero')), '004512');
      await tocar(tester, 'recebimento_salvar');
      expect(find.byKey(const Key('recebimento_tipo_erro')), findsOneWidget);
      expect(await payloads(tester, 'recebimento_racao'), isEmpty);
      await finish(tester);
    });
  });

  group('aba Ficha', () {
    const balanco = BalancoRacao(
      frangosConsumoProprio: 12,
      sobraLoteAnteriorKg: 500,
      recebidoFabricaKg: 30000,
      totalRecebidoKg: 30000,
      totalConsumidoKg: 28500,
      consumoFonte: 'estoque',
      sobraDesteLoteKg: 2000,
      dataInicioRacaoFinal: '2026-12-20',
      dataInicioRacaoFinalFonte: 'derivada',
      recebimentos: [
        MovimentoFicha(id: 'r1', data: '2026-12-01', movimento: 'recebimento_fabrica', nfNumero: '004512', tipoRacao: 'Inicial', pesoKg: 30000),
      ],
    );
    const plano = PlanoPesagem(perfil: 'pesado', perfilFonte: 'derivado', linhas: [
      LinhaPlanoPesagem(
          idadeProgramada: 7, dataPrevista: '2026-12-08', situacao: 'realizada', idadeReal: 7, aves: 100, pesoMedioG: 180, ca: 0.92, caFonte: 'estoque'),
      LinhaPlanoPesagem(idadeProgramada: 14, dataPrevista: '2026-12-15', situacao: 'pendente'),
    ]);

    testWidgets('grade semanal do aparelho, consumo próprio, balanço e planejado × realizado', (tester) async {
      await gravarLote(tester, dias: 10);
      final hoje = DateTime.now();
      final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(const Duration(days: 10));
      await tester.runAsync(() async {
        await store.applyServerRecord('u1', 'mortalidade', {
          'id': 'm1', 'lote_id': 'lote-1', 'data': iso(aloj.add(const Duration(days: 1))), 'quantidade': 7,
          'causa': 'Natural', 'tipo_baixa': 'natural', 'created_at': 'x', 'updated_at': 'v1',
        });
        await store.applyServerRecord('u1', 'mortalidade', {
          'id': 'm2', 'lote_id': 'lote-1', 'data': iso(aloj.add(const Duration(days: 8))), 'quantidade': 3,
          'causa': 'Refugo', 'tipo_baixa': 'eliminado', 'created_at': 'x', 'updated_at': 'v1',
        });
      });
      await pumpTela(tester, const LoteFichaTab(loteId: 'lote-1'), extras: [
        balancoRacaoProvider.overrideWith((ref, id) async => balanco),
        planoPesagemProvider.overrideWith((ref, id) async => plano),
        completudeFichaProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        // Página 3 (Onda B2): rotas online sem rede.
        intervaloLotesProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        resumoAguaProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
      ]);

      expect(find.text('Total: 10 aves (0,1% das 10.000 alojadas)'), findsOneWidget);
      expect(find.byKey(const Key('grade_semana_1')), findsOneWidget);
      // Lote no dia 10: a grade vai só até a semana 02 (as futuras, vazias, não aparecem).
      expect(find.byKey(const Key('grade_semana_2'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(const Key('grade_semana_3'), skipOffstage: false), findsNothing);
      expect(find.byKey(const Key('grade_semana_9'), skipOffstage: false), findsNothing);
      await tester.scrollUntilVisible(find.byKey(const Key('semana_2_total')), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Eliminado: refugos/caquéticos'), findsWidgets);
      expect(tester.widget<Text>(find.byKey(const Key('semana_2_total'))).data, 'Total semana: 3');

      // Consumo próprio pelo diálogo: vai para a fila de sync.
      await tocar(tester, 'ficha_nova_retirada');
      await tester.enterText(find.byKey(const Key('retirada_quantidade')), '4');
      await tocar(tester, 'retirada_salvar');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      final r = (await payloads(tester, 'retirada_aves')).single;
      expect(r['quantidade'], 4);
      expect(r['motivo'], 'consumo_proprio');
      expect(find.textContaining('Total: 4 aves.'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const Key('balanco_racao_final')), 400, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<Text>(find.byKey(const Key('balanco_consumo_proprio'))).data, '12');
      expect(tester.widget<Text>(find.byKey(const Key('balanco_total_consumido'))).data, '28.500 kg');
      expect(find.text('Pelo estoque: entradas menos a sobra.'), findsOneWidget);
      expect(find.textContaining('NF 004512'), findsOneWidget);
      expect(find.text('20/12/2026 (1º recebimento)'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const Key('tabela_plano_pesagem')), 400, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const Key('tabela_plano_pesagem')), findsOneWidget);
      expect(find.text('0,92†'), findsOneWidget);
      expect(find.textContaining('CA estimada pelo estoque'), findsOneWidget);
      expect(find.text('Pendente'), findsOneWidget);
      await finish(tester);
    });
  });
}
