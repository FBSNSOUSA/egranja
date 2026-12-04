import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:egranja_flutter/features/painel/domain/painel_models.dart';
import 'package:egranja_flutter/features/painel/presentation/analise_lote_card.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_provider.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_screen.dart';

Map<String, dynamic> _lote(String id, {double iep = 380, int rank = 1, String status = 'ativo'}) => {
      'lote_id': id,
      'granja_id': 'g1',
      'granja_nome': 'Granja Sol',
      'galpao_id': 'gp-$id',
      'galpao_nome': 'Galpão $id',
      'status': status,
      'dias_de_vida': 28,
      'aves_alojadas': 20000,
      'aves_vivas': 19700,
      'mortalidade_pct': 1.5,
      'viabilidade': 98.5,
      'ica': 1.652,
      'iep': iep,
      'gpd': 61.3,
      'peso_medio_g': 1430,
      'peso_padrao_g': 1480,
      'desvio_peso_pct': -3.4,
      'ranking_iep': rank,
    };

Map<String, dynamic> _granja() => {
      'id': 'g1',
      'nome': 'Granja Sol',
      'total_galpoes': 2,
      'total_lotes': 2,
      'total_lotes_ativos': 2,
      'total_aves': 40000,
      'total_aves_vivas': 39400,
      'mortalidade_pct': 1.5,
      'ica_medio': 1.652,
      'iep_medio': 380.5,
      'gpd_medio': 61.3,
      'desvio_peso_medio_pct': -3.4,
      'ranking_iep': 1,
      'lotes': [_lote('L1'), _lote('L2', iep: 340, rank: 2)],
    };

Future<void> _pump(WidgetTester t, Widget child, List<Override> overrides) async {
  await initializeDateFormatting('pt_BR');
  await t.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: overrides,
    child: MaterialApp(home: Scaffold(body: child)),
  ));
  await t.pumpAndSettle();
}

void main() {
  test('PainelDashboard.fromJson le totais e lotes', () {
    final d = PainelDashboard.fromJson({
      'total_granjas': 1,
      'total_galpoes': 2,
      'total_lotes_ativos': 2,
      'total_aves': 40000,
      'total_aves_vivas': 39400,
      'mortalidade_media': 1.5,
      'iep_medio': 380.5,
      'granjas': [_granja()],
    });
    expect(d.granjas.single.lotes, hasLength(2));
    expect(d.iepMedio, 380.5);
    expect(d.icaMedio, isNull);
    expect(d.granjas.single.lotes.first.ativo, isTrue);
  });

  testWidgets('resumo mostra totais pt-BR com vírgula e a granja', (t) async {
    final dash = PainelDashboard.fromJson({
      'total_granjas': 1,
      'total_galpoes': 2,
      'total_lotes_ativos': 2,
      'total_aves': 40000,
      'total_aves_vivas': 39400,
      'mortalidade_media': 1.5,
      'ica_medio': 1.652,
      'iep_medio': 380.5,
      'gpd_medio': 61.3,
      'granjas': [_granja()],
    });
    await _pump(t, const PainelScreen(), [
      painelDashboardProvider.overrideWith((ref) async => dash),
      painelComparativoProvider.overrideWith((ref, s) async => const PainelComparativo(granjas: [], lotes: [])),
    ]);
    expect(find.byKey(const Key('painel_totais')), findsOneWidget);
    expect(find.text('39.400'), findsOneWidget, reason: 'milhar com ponto');
    expect(find.text('1,50%'), findsWidgets, reason: 'vírgula decimal');
    expect(find.text('1,652'), findsOneWidget);
    expect(find.byKey(const Key('painel_granja_g1')), findsOneWidget);
    expect(find.byKey(const Key('painel_lote_L1')), findsOneWidget);
    expect(find.text('-3,4%'), findsWidgets);
    expect(find.textContaining('.5'), findsNothing, reason: 'sem ponto decimal');
  });

  testWidgets('resumo vazio, com erro e carregando', (t) async {
    await _pump(t, const PainelScreen(), [
      painelDashboardProvider.overrideWith((ref) async => PainelDashboard.fromJson({'granjas': []})),
      painelComparativoProvider.overrideWith((ref, s) async => const PainelComparativo(granjas: [], lotes: [])),
    ]);
    expect(find.text('Nenhuma granja ainda'), findsOneWidget);

    await _pump(t, const PainelScreen(), [
      painelDashboardProvider.overrideWith((ref) async => throw Exception('falha')),
      painelComparativoProvider.overrideWith((ref, s) async => const PainelComparativo(granjas: [], lotes: [])),
    ]);
    expect(find.text('Tentar novamente'), findsOneWidget);
  });

  testWidgets('comparativo lista granjas e lotes ranqueados e troca o filtro', (t) async {
    final pedidos = <String>[];
    await _pump(t, const PainelScreen(), [
      painelDashboardProvider.overrideWith((ref) async => PainelDashboard.fromJson({'granjas': []})),
      painelComparativoProvider.overrideWith((ref, s) async {
        pedidos.add(s);
        return PainelComparativo(
          granjas: [PainelGranja.fromJson(_granja())],
          lotes: [PainelLote.fromJson(_lote('L1')), PainelLote.fromJson(_lote('L2', iep: 340, rank: 2))],
        );
      }),
    ]);
    await t.tap(find.byKey(const Key('painel_tab_comparativo')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('rank_granja_g1')), findsOneWidget);
    expect(find.byKey(const Key('rank_lote_L1')), findsOneWidget);
    expect(find.byKey(const Key('rank_lote_L2')), findsOneWidget);
    expect(pedidos, ['ativo']);

    await t.tap(find.text('Finalizados'));
    await t.pumpAndSettle();
    expect(pedidos.last, 'finalizado');
  });

  testWidgets('alvos de toque do painel têm ao menos 48 dp', (t) async {
    await _pump(t, const PainelScreen(), [
      painelDashboardProvider.overrideWith((ref) async => PainelDashboard.fromJson({'granjas': [_granja()]})),
      painelComparativoProvider.overrideWith((ref, s) async => const PainelComparativo(granjas: [], lotes: [])),
    ]);
    final h = t.getSize(find.byKey(const Key('painel_lote_L1'))).height;
    expect(h, greaterThanOrEqualTo(48));
  });

  group('AnaliseLoteCard', () {
    final predicao = PredicaoResposta.fromJson({
      'predicao': {
        'idade_alvo': 42,
        'peso_previsto_g': 2850,
        'banda_min_g': 2700,
        'banda_max_g': 3000,
        'peso_padrao_g': 2950,
        'desvio_padrao_pct': -3.4,
        'fator_ajuste': 0.966,
        'confianca': 'media',
        'confianca_pct': 55,
        'pesagens_usadas': 3,
        'curva': [],
      },
    });
    final anomalias = AnomaliasResposta.fromJson({
      'anomalias': [
        {
          'tipo': 'agua_queda',
          'severidade': 'critica',
          'data': '2026-12-02T00:00:00Z',
          'valor': 2000.0,
          'referencia': 3200.0,
          'variacao_pct': -37.5,
          'unidade': 'L',
          'mensagem': 'x',
        }
      ],
    });

    testWidgets('mostra previsão, faixa e anomalia sem texto da IA', (t) async {
      await _pump(t, const AnaliseLoteCard(loteId: 'L1'), [
        predicaoPesoProvider.overrideWith((ref, p) async => predicao),
        anomaliasLoteProvider.overrideWith((ref, p) async => anomalias),
      ]);
      expect(find.byKey(const Key('predicao_peso')), findsOneWidget);
      expect(find.text('2,85 kg'), findsOneWidget);
      expect(find.textContaining('2,7 kg a 3 kg'), findsOneWidget);
      expect(find.text('Queda no consumo de água'), findsOneWidget);
      expect(find.textContaining('2.000 L contra média de 3.200 L'), findsOneWidget);
      expect(find.byKey(const Key('analise_explicar_ia')), findsOneWidget);
      expect(find.byKey(const Key('analise_explicacao')), findsNothing);
    });

    testWidgets('sem pesagem e sem anomalia mostra estados vazios', (t) async {
      await _pump(t, const AnaliseLoteCard(loteId: 'L1'), [
        predicaoPesoProvider.overrideWith((ref, p) async => const PredicaoResposta(motivo: 'Registre ao menos uma pesagem.')),
        anomaliasLoteProvider.overrideWith((ref, p) async => const AnomaliasResposta(anomalias: [])),
      ]);
      expect(find.byKey(const Key('predicao_vazia')), findsOneWidget);
      expect(find.byKey(const Key('anomalias_vazia')), findsOneWidget);
    });

    testWidgets('Explicar com IA mostra o texto, ou o motivo se não há provedor', (t) async {
      await _pump(t, const AnaliseLoteCard(loteId: 'L1'), [
        predicaoPesoProvider.overrideWith((ref, p) async => p.explicar
            ? PredicaoResposta(
                predicao: predicao.predicao,
                explicacao: const ExplicacaoIa(texto: 'O lote está 3% abaixo do padrão.', ressalva: 'Confira com o técnico.'))
            : predicao),
        anomaliasLoteProvider.overrideWith((ref, p) async => const AnomaliasResposta(anomalias: [])),
      ]);
      await t.tap(find.byKey(const Key('analise_explicar_ia')));
      await t.pumpAndSettle();
      expect(find.text('O lote está 3% abaixo do padrão.'), findsOneWidget);

      await _pump(t, const AnaliseLoteCard(loteId: 'L2'), [
        predicaoPesoProvider.overrideWith((ref, p) async => p.explicar
            ? PredicaoResposta(predicao: predicao.predicao, explicacao: const ExplicacaoIa(indisponivel: 'sem_provedor'))
            : predicao),
        anomaliasLoteProvider.overrideWith((ref, p) async => const AnomaliasResposta(anomalias: [])),
      ]);
      await t.tap(find.byKey(const Key('analise_explicar_ia')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('analise_explicacao_indisponivel')), findsOneWidget);
      expect(find.byKey(const Key('predicao_peso')), findsOneWidget, reason: 'os números continuam sem IA');
    });
  });
}
