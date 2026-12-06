import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/finalizar_lote_payload.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/lote_detail_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/cores_indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/resumo_widgets.dart';
import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';

// Testes do P2-A no app: o app so exibe o que o backend calcula (DOM-020).

Map<String, dynamic> _json() => {
      'lote_id': 'l1',
      'timezone': 'America/Sao_Paulo',
      'dias_de_vida': 41,
      'semana_de_vida': 6,
      'aves_vivas': 19200,
      'aves_alojadas': 20000,
      'mortalidade_total': 800,
      'eliminacoes': 50,
      'mortes_hoje': 12,
      'mortalidade_pct': 4.0,
      'mortalidade_aceitavel_pct': 3.3,
      'viabilidade': 96.0,
      'data_pesagem': '2026-02-05T00:00:00Z',
      'idade_pesagem': 35,
      'dias_desde_pesagem': 6,
      'ultimo_peso_medio': 2348.0,
      'peso_padrao_g': 2348.0,
      'desvio_peso_pct': 0.0,
      'metodo_pesagem': 'ave_a_ave',
      'cv_pct': 9.5,
      'uniformidade_pct': 82.0,
      'curva_referencia': 'Cobb 500 - curva mista',
      'curva_status': 'a validar',
      'gpd': 65.9,
      'ica': 1.468,
      'iea': 0.681,
      'iep': 430.7,
      'classificacao_iep': 'Excelente',
      'consumo_agua_ml_ave': 182.3,
      'relacao_agua_racao': 2.0,
      'relacao_agua_racao_acumulada': 1.57,
      'densidade_aves_m2': 8.0,
      'projecao_peso': {
        'peso_estimado_g': 2809.0,
        'data_estimada': '2026-02-12T00:00:00Z',
        'dias_restantes': 1,
        'gpd_g': 65.9,
        'base_calculo': 'gpd_desde_alojamento',
        'peso_hoje_g': 2743.0,
        'peso_padrao_abate_g': 2857.0,
        'mensagem': 'Ao ritmo atual (GPD 65,9 g), o lote atingirá 2,81 kg em 1 dias (12/02/2026).',
      },
    };

void main() {
  group('Indicadores (D21, D24, REQ-003)', () {
    test('fromJson le os campos novos e a projecao', () {
      final i = Indicadores.fromJson(_json());
      expect(i.idadePesagem, 35);
      expect(i.diasDesdePesagem, 6);
      expect(i.cvPct, 9.5);
      expect(i.uniformidadePct, 82.0);
      expect(i.iea, 0.681);
      expect(i.eliminacoes, 50);
      expect(i.mortalidadeAceitavelPct, 3.3);
      expect(i.projecaoPeso!.diasRestantes, 1);
      expect(i.projecaoPeso!.pesoHojeG, 2743.0);
      // (2809 - 2857) / 2857 = -1,68%
      expect(i.projecaoPeso!.desvioPadraoAbatePct, closeTo(-1.68, 0.01));
      expect(i.fechamento, isNull);
      expect(Indicadores.fromJson(i.toJson()).toJson(), i.toJson());
    });

    test('fechamento oficial (D22)', () {
      final j = _json()
        ..['fechamento'] = {
          'data_fechamento': '2026-02-12T00:00:00Z',
          'idade_dias': 42,
          'aves_alojadas': 20000,
          'aves_entregues': 19000,
          'mortalidade_registrada': 900,
          'peso_entregue_g': 55100000,
          'peso_medio_entregue_g': 2900.0,
          'racao_recebida_kg': 86056.0,
          'sobra_racao_kg': 1000.0,
          'consumo_liquido_kg': 85056.0,
          'viabilidade_pct': 95.0,
          'mortalidade_pct': 4.5,
          'gpd_g': 68.05,
          'ca': 1.544,
          'iep': 418.8,
          'classificacao_iep': 'Excelente',
        };
      final f = Indicadores.fromJson(j).fechamento!;
      expect(f.avesEntregues, 19000);
      expect(f.ca, 1.544);
      expect(f.consumoLiquidoKg, 85056.0);
    });

    test('legenda deixa claro que os indices sao da pesagem', () {
      expect(legendaPesagem(Indicadores.fromJson(_json())),
          'Indicadores da pesagem aos 35 dias (05/02/2026), há 6 dias · Cobb 500 - curva mista (a validar)');
    });
  });

  group('Cores (DOM-017, DOM-020)', () {
    test('mortalidade acumulada usa a referencia da semana (5.6), nao o limiar diario', () {
      // 1% no dia 14 (ref. 1,3%) e normal: verde. O app antigo pintava de vermelho.
      expect(CoresIndicadores.mortalidadeAcumulada(1.0, 1.3), AppColors.success);
      expect(CoresIndicadores.mortalidadeAcumulada(1.5, 1.3), AppColors.warning);
      expect(CoresIndicadores.mortalidadeAcumulada(2.0, 1.3), AppColors.danger);
      expect(CoresIndicadores.mortalidadeAcumulada(2.9, null), AppColors.success);
    });

    test('IEP pela classificacao do backend: 400 e Bom', () {
      expect(CoresIndicadores.iep('Bom'), AppColors.iepBom);
      expect(CoresIndicadores.iep('Excelente'), AppColors.iepExcelente);
      expect(CoresIndicadores.iep(null), isNull);
    });

    test('desvio de peso e CV', () {
      expect(CoresIndicadores.desvioPeso(-3), AppColors.success);
      expect(CoresIndicadores.desvioPeso(-8), AppColors.warning);
      expect(CoresIndicadores.desvioPeso(-11), AppColors.danger);
      expect(CoresIndicadores.cv(9.9), AppColors.success);
      expect(CoresIndicadores.cv(13), AppColors.danger);
    });
  });

  group('Graficos (DOM-024, DOM-025)', () {
    test('peso x padrao alinhados por idade, em ordem crescente', () {
      final g = montarGraficoPeso([
        {'dias_vida': 14, 'peso_medio': 560.0, 'peso_padrao_g': 570.0},
        {'dias_vida': 7, 'peso_medio': 200.0, 'peso_padrao_g': 202.0},
      ]);
      expect(g.pesoReal.map((p) => p.label), ['D7', 'D14']);
      expect(g.pesoReal.map((p) => p.valor), [200.0, 560.0]);
      expect(g.pesoBenchmark.map((p) => p.valor), [202.0, 570.0]);
    });

    test('sem padrao em alguma pesagem, nao desenha a curva desalinhada', () {
      final g = montarGraficoPeso([
        {'dias_vida': 7, 'peso_medio': 200.0},
        {'dias_vida': 14, 'peso_medio': 560.0, 'peso_padrao_g': 570.0},
      ]);
      expect(g.pesoBenchmark, isEmpty);
    });

    test('mortalidade diaria e acumulada em ordem de data', () {
      final g = montarGraficoMortalidade([
        {'data': '2026-01-03', 'dias_vida': 2, 'quantidade': 40, 'acumulado': 60},
        {'data': '2026-01-02', 'dias_vida': 1, 'quantidade': 20, 'acumulado': 20},
      ]);
      expect(g.mortalidadeDiaria.map((p) => p.valor), [20.0, 40.0]);
      expect(g.mortalidadeAcumulada.map((p) => p.valor), [20.0, 60.0]);
    });
  });

  group('Finalizacao (D22, D26, DOM-018)', () {
    test('peso entregue vai em gramas e a justificativa so quando informada', () {
      final p = FinalizarLotePayload(
        dataFinalizacao: '2026-02-12',
        avesEntregues: 19000,
        pesoEntregueG: FinalizarLotePayload.kgParaGramas(55100.5),
        sobraRacaoKg: 1000,
        transferirSobra: true,
      );
      expect(p.toJson(), {
        'data_finalizacao': '2026-02-12',
        'aves_entregues': 19000,
        'peso_entregue_g': 55100500,
        'sobra_racao_kg': 1000.0,
        'transferir_sobra': true,
      });
      expect(p.comJustificativa('Laudo do veterinario').toJson()['justificativa_carencia'],
          'Laudo do veterinario');
    });

    test('lista legivel dos medicamentos em carencia (409 LOTE_EM_CARENCIA)', () {
      expect(
        medicamentosEmCarencia({
          'medicamentos': [
            {'medicamento': 'Enrofloxacina', 'liberacao_em': '2026-02-15T00:00:00Z'},
            {'medicamento': 'Amoxicilina', 'em_tratamento': true},
          ]
        }),
        ['Enrofloxacina (liberação 15/02/2026)', 'Amoxicilina (em tratamento)'],
      );
      expect(medicamentosEmCarencia(const {}), isEmpty);
    });
  });

  test('ArquivoRelatorio reconhece a assinatura de PDF (REQ-004)', () {
    final pdf = ArquivoRelatorio(
        bytes: Uint8List.fromList('%PDF-1.3 ...'.codeUnits), nome: 'f.pdf', mimeType: 'application/pdf');
    final texto = ArquivoRelatorio(
        bytes: Uint8List.fromList('RELATORIO'.codeUnits), nome: 'f.pdf', mimeType: 'application/pdf');
    expect(pdf.pareceSerPdf, isTrue);
    expect(texto.pareceSerPdf, isFalse);
  });

  testWidgets('card de projecao mostra a frase do backend e o padrao no abate', (tester) async {
    final i = Indicadores.fromJson(_json());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ProjecaoPesoCard(projecao: i.projecaoPeso!)),
    ));
    expect(find.byKey(const Key('card_projecao_peso')), findsOneWidget);
    expect(find.textContaining('Ao ritmo atual (GPD 65,9 g)'), findsOneWidget);
    expect(find.textContaining('Padrão no abate: 2,86 kg (-1,7%)'), findsOneWidget);
    expect(find.textContaining('Estimado hoje: 2,74 kg'), findsOneWidget);
  });

  testWidgets('card do fechamento oficial', (tester) async {
    final f = FechamentoOficial.fromJson(const {
      'data_fechamento': '2026-02-12',
      'idade_dias': 42,
      'aves_entregues': 19000,
      'peso_medio_entregue_g': 2900.0,
      'viabilidade_pct': 95.0,
      'consumo_liquido_kg': 85056.0,
      'sobra_racao_kg': 1000.0,
      'ca': 1.544,
      'iep': 418.8,
      'classificacao_iep': 'Excelente',
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FechamentoOficialCard(fechamento: f))));
    expect(find.text('Fechamento oficial (12/02/2026, 42 dias)'), findsOneWidget);
    expect(find.text('1,544'), findsOneWidget);
    expect(find.text('418,8 (Excelente)'), findsOneWidget);
    expect(find.text('19.000'), findsOneWidget);
  });
}
