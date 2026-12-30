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
import 'package:egranja_flutter/features/lote_detail/domain/assistencia_tecnica.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/assistencia_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/ficha_b2_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/visita_tecnica_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/tabs/lote_ficha_tab.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Assistência técnica (Onda C1): a tela da visita do técnico grava no
/// aparelho (19 itens, visto, orientações com tarefa) e a aba Ficha mostra a
/// matriz de visitas, as orientações com "Ciente" e o fechamento.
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

  Future<void> gravarLote(WidgetTester tester) async {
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

  Future<void> pumpTela(WidgetTester tester, Widget tela,
      {String papel = 'tecnico', List<Override> extras = const []}) async {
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
        papelNoLoteProvider.overrideWith((ref, id) async => papel),
        causasMortalidadeProvider.overrideWith((ref) async => const <CausaMortalidade>[]),
        intervaloLotesProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        resumoAguaProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        balancoRacaoProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        planoPesagemProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
        completudeFichaProvider.overrideWith((ref, id) async => throw Exception('sem rede')),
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
      try {
        await tester.scrollUntilVisible(f, 400, scrollable: find.byType(Scrollable).first, maxScrolls: 20);
      } on StateError {
        await tester.scrollUntilVisible(f, -400, scrollable: find.byType(Scrollable).first);
      }
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  group('domínio', () {
    test('catálogo tem os 19 itens da PLAN_AGR_9014 r12, na ordem do papel', () {
      expect(kItensAvaliacao, hasLength(19));
      expect(kItensAvaliacao.first.rotulo, 'Condição na pinteira no alojamento');
      expect(kItensAvaliacao.last.rotulo, 'Compostagem');
      expect(kItensAvaliacao.map((i) => i.codigo).toSet(), hasLength(19));
      expect(rotuloItem('controle_cascudinho'), 'Controle de cascudinho');
    });

    test('visita lê avaliações, visto e contagem; orientações agrupam por data', () {
      final v = VisitaTecnica.fromJson({
        'id': 'v1',
        'lote_id': 'l',
        'realizada_em': '2026-12-20T13:00:00Z',
        'idade_dias': 12,
        'visto_em': '2026-12-20T14:00:00Z',
        'avaliacoes': [
          {'item_codigo': 'silo', 'resultado': 'nao_conforme', 'observacao': 'tampa aberta', 'midia_ids': ['m1']},
          {'item_codigo': 'gas_amonia', 'resultado': 'ok'},
          {'item_codigo': 'x', 'resultado': 'invalido'},
        ],
        'sync_status': 'synced',
      });
      expect(v.temVisto, isTrue);
      expect(v.avaliacoes, hasLength(2));
      expect(v.avaliacoes['silo']!.midiaIds, ['m1']);
      expect(v.contagem[ResultadoAvaliacao.naoConforme], 1);
      final g = orientacoesPorData([
        const OrientacaoTecnica(id: 'a', loteId: 'l', data: '2026-12-20', texto: 'b'),
        const OrientacaoTecnica(id: 'b', loteId: 'l', data: '2026-12-10', texto: 'a'),
        const OrientacaoTecnica(id: 'c', loteId: 'l', data: '2026-12-20', texto: 'c'),
      ]);
      expect(g.map((e) => e.key), ['2026-12-10', '2026-12-20']);
      expect(g.last.value, hasLength(2));
      expect(idadeNoDia(DateTime(2026, 12, 1), DateTime(2026, 12, 13, 23)), 12);
    });

    test('nível visita: técnico (mesmo de leitura) e dono gravam; editor e operador não (D129)', () {
      expect(papelPodeEscrever('tecnico', NivelEscrita.visita), isTrue);
      expect(papelPodeEscrever('tecnico_gestor', NivelEscrita.visita), isTrue);
      expect(papelPodeEscrever('proprietario', NivelEscrita.visita), isTrue);
      expect(papelPodeEscrever(null, NivelEscrita.visita), isTrue);
      expect(papelPodeEscrever('editor', NivelEscrita.visita), isFalse);
      expect(papelPodeEscrever('operador', NivelEscrita.visita), isFalse);
      expect(papelPodeEscrever('visualizador', NivelEscrita.visita), isFalse);
      expect(papelPodeEscrever(kPapelSemAcesso, NivelEscrita.visita), isFalse);
    });
  });

  testWidgets('técnico avalia os 19 itens, orienta com tarefa e dá o visto sem sinal', (tester) async {
    await gravarLote(tester);
    final agora = DateTime(hoje.year, hoje.month, hoje.day, 9, 30);
    await pumpTela(tester, VisitaTecnicaScreen(loteId: 'lote-1', agora: agora));

    expect(find.text('Condição na pinteira no alojamento'), findsOneWidget);
    expect(find.textContaining('10 dias'), findsWidgets, reason: 'idade preenchida');
    expect(find.text('0 de 19 itens avaliados'), findsOneWidget);

    // Visto exige os 19 itens.
    await tocar(tester, 'visita_pinteira_alojamento_ok');
    await tocar(tester, 'visita_dar_visto');
    expect(find.textContaining('Avalie os 19 itens'), findsOneWidget);
    expect(await fila(tester, SyncEntityNames.visita), isEmpty);

    await tocar(tester, 'visita_nebulizacao_na');
    await tocar(tester, 'visita_silo_nao_conforme');
    await tocar(tester, 'visita_obs_silo');
    await tester.enterText(find.byKey(const Key('visita_obs_item')), 'Tampa do silo aberta');
    await tocar(tester, 'visita_obs_item_salvar');
    await tocar(tester, 'visita_restantes_ok');
    expect(find.text('19 de 19 itens avaliados'), findsOneWidget);

    await tocar(tester, 'visita_nova_orientacao');
    await tester.enterText(find.byKey(const Key('orientacao_texto')), 'Fechar a tampa do silo após o abastecimento.');
    await tester.tap(find.byKey(const Key('orientacao_gerar_tarefa')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('orientacao_salvar')));
    await tester.pumpAndSettle();
    expect(find.text('Fechar a tampa do silo após o abastecimento.'), findsOneWidget);

    await tocar(tester, 'visita_dar_visto');
    await tester.tap(find.byKey(const Key('visita_confirmar_visto')));
    await settle(tester);

    final v = (await fila(tester, SyncEntityNames.visita)).single;
    final p = v.payload!;
    expect(p['lote_id'], 'lote-1');
    expect(p['modelo'], kModeloVisitaPadrao);
    expect(p['visto'], isTrue);
    expect(p['visto_em'], isNotNull);
    expect(DateTime.parse(p['realizada_em'] as String).toLocal(), agora);
    final av = (p['avaliacoes'] as List).cast<Map<String, dynamic>>();
    expect(av, hasLength(19));
    final silo = av.firstWhere((a) => a['item_codigo'] == 'silo');
    expect(silo['resultado'], 'nao_conforme');
    expect(silo['observacao'], 'Tampa do silo aberta');
    expect(av.firstWhere((a) => a['item_codigo'] == 'nebulizacao')['resultado'], 'na');
    expect(av.where((a) => a['resultado'] == 'ok'), hasLength(17));

    final o = (await fila(tester, SyncEntityNames.orientacao)).single.payload!;
    expect(o['visita_id'], v.id);
    expect(o['gerar_tarefa'], isTrue);
    expect(o['data'], iso(agora));
    expect(find.text('inicio'), findsOneWidget, reason: 'volta depois de salvar');
    await finish(tester);
  });

  testWidgets('aba Ficha: matriz das visitas, orientação com Ciente do produtor e fechamento sem sinal', (tester) async {
    await gravarLote(tester);
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', SyncEntityNames.visita, {
        'id': 'v1',
        'lote_id': 'lote-1',
        'realizada_em': aloj.add(const Duration(days: 3, hours: 10)).toUtc().toIso8601String(),
        'idade_dias': 3,
        'visto_em': aloj.add(const Duration(days: 3, hours: 11)).toUtc().toIso8601String(),
        'tecnico_nome': 'Ana Técnica',
        'avaliacoes': [
          for (final i in kItensAvaliacao)
            {'item_codigo': i.codigo, 'resultado': i.codigo == 'silo' ? 'nao_conforme' : 'ok'},
        ],
        'midia_ids': [],
        'updated_at': 'v1',
      });
      await store.applyServerRecord('u1', SyncEntityNames.orientacao, {
        'id': 'o1',
        'lote_id': 'lote-1',
        'visita_id': 'v1',
        'data': iso(aloj.add(const Duration(days: 3))),
        'texto': 'Revisar a cortina do fundo.',
        'tarefa_id': 't1',
        'updated_at': 'v1',
      });
    });
    await pumpTela(tester, const LoteFichaTab(loteId: 'lote-1'), papel: 'proprietario');

    await tester.scrollUntilVisible(find.byKey(const Key('card_matriz_visitas')), 400, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    expect(find.text('Limpeza e condições do silo'), findsOneWidget);
    expect(find.text('NC'), findsOneWidget);
    expect(find.text('OK'), findsNWidgets(18));
    expect(find.text('3 d'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const Key('orientacao_ciente_o1')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('1 orientação aguarda a sua ciência.'), findsOneWidget);
    expect(find.textContaining('Tarefa para o produtor'), findsOneWidget);
    expect(find.byKey(const Key('orientacao_nova')), findsOneWidget, reason: 'dono também orienta (authz.Visita)');
    await tocar(tester, 'orientacao_ciente_o1');
    await settle(tester);
    final c = (await fila(tester, SyncEntityNames.orientacao)).single;
    expect(c.id, 'o1');
    expect(c.payload!['ciente'], isTrue);
    expect(find.byKey(const Key('orientacao_ciente_o1')), findsNothing);

    await tester.scrollUntilVisible(find.text('Fechamento da ficha'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('O fechamento vem do servidor. Sem conexão agora.'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('aba Ficha: editor não orienta e técnico não dá ciência', (tester) async {
    await gravarLote(tester);
    await tester.runAsync(() => store.applyServerRecord('u1', SyncEntityNames.orientacao, {
          'id': 'o1',
          'lote_id': 'lote-1',
          'data': iso(aloj),
          'texto': 'Manter papel até 7 dias.',
          'updated_at': 'v1',
        }));
    await pumpTela(tester, const LoteFichaTab(loteId: 'lote-1'), papel: 'tecnico', extras: [
      dossieProvider.overrideWith((ref, id) async => DossieLote.fromJson({
            'estado': 'rascunho',
            'hash_atual': 'abcdef0123456789',
            'ciencias': [
              {'papel': 'tecnico', 'nome': 'Ana Técnica', 'ciente_em': '2026-12-20T12:00:00Z', 'vigente': true},
            ],
            'pendentes': ['parceiro', 'veterinario'],
          })),
    ]);
    await tester.scrollUntilVisible(find.byKey(const Key('orientacao_o1')), 300, scrollable: find.byType(Scrollable).first);
    await settle(tester);
    expect(find.byKey(const Key('orientacao_ciente_o1')), findsNothing);
    expect(find.byKey(const Key('orientacao_nova')), findsOneWidget);
    expect(find.byKey(const Key('ficha_registrar_visita')), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const Key('card_fechamento_ficha')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Rascunho'), findsOneWidget);
    expect(find.textContaining('Ana Técnica'), findsOneWidget);
    expect(find.textContaining('abcdef012345'), findsOneWidget);
    expect(find.byKey(const Key('ciencia_dar_tecnico')), findsOneWidget);
    expect(find.byKey(const Key('ciencia_dar_parceiro')), findsNothing, reason: 'parceiro é o produtor');
    expect(find.byKey(const Key('ficha_marcar_pronta')), findsOneWidget);
    await finish(tester);
  });
}

/// Nomes das entidades (evita importar o registro inteiro nos testes).
abstract final class SyncEntityNames {
  static const visita = 'visita_tecnica';
  static const orientacao = 'orientacao_tecnica';
}
