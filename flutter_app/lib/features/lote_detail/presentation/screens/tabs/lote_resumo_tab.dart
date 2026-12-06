import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/indicator_colors.dart';
import 'package:egranja_flutter/core/widgets/indicator_card.dart';
import 'package:egranja_flutter/core/widgets/grafico_evolucao_peso.dart';
import 'package:egranja_flutter/core/widgets/grafico_mortalidade.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/cores_indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/resumo_widgets.dart';
import 'package:egranja_flutter/features/painel/presentation/analise_lote_card.dart';
import '../../providers/lote_detail_provider.dart';

/// Aba de resumo/dashboard do lote.
///
/// Exibe grid de indicadores zootecnicos, graficos de peso e
/// mortalidade, projecao e botao de finalizacao.
class LoteResumoTab extends ConsumerStatefulWidget {
  const LoteResumoTab({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<LoteResumoTab> createState() => _LoteResumoTabState();
}

class _LoteResumoTabState extends ConsumerState<LoteResumoTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notifier =
          ref.read(loteDetailProvider(widget.loteId).notifier);
      notifier.fetchDadosGraficoPeso();
      notifier.fetchDadosGraficoMortalidade();
    });
  }

  Future<void> _onRefresh() async {
    final notifier =
        ref.read(loteDetailProvider(widget.loteId).notifier);
    notifier.invalidateCache();
    await notifier.fetchIndicadores(forceRefresh: true);
    await notifier.fetchDadosGraficoPeso();
    await notifier.fetchDadosGraficoMortalidade();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = ref.watch(loteDetailProvider(widget.loteId));
    final authState = ref.watch(authNotifierProvider);
    final theme = Theme.of(context);

    if (state.isLoading && state.indicadores == null) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            SkeletonList(itemCount: 4),
          ],
        ),
      );
    }

    if (state.errorMessage != null && state.indicadores == null) {
      return AppErrorWidget(
        message: state.errorMessage!,
        onRetry: () => ref
            .read(loteDetailProvider(widget.loteId).notifier)
            .fetchIndicadores(forceRefresh: true),
      );
    }

    final indicadores = state.indicadores;
    if (indicadores == null) {
      return const SizedBox.shrink();
    }

    final isProdutor = authState.user?.tipo == 'produtor';
    final isAtivo = state.lote?.status == 'ativo';

    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Fechamento oficial (lote finalizado, D22) ────────────
            if (indicadores.fechamento != null) ...[
              FechamentoOficialCard(fechamento: indicadores.fechamento!),
              const SizedBox(height: 16),
            ],

            // ── Referencia da pesagem (D21) ──────────────────────────
            if (indicadores.idadePesagem != null) ...[
              Text(
                legendaPesagem(indicadores),
                key: const Key('legenda_pesagem'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
            ],

            // ── Grid de indicadores ──────────────────────────────────
            _buildIndicadoresGrid(indicadores, theme),
            const SizedBox(height: 16),

            // ── Projecao de peso (REQ-003) ───────────────────────────
            if (indicadores.projecaoPeso != null && isAtivo) ...[
              ProjecaoPesoCard(projecao: indicadores.projecaoPeso!),
              const SizedBox(height: 16),
            ],

            // ── Previsao de peso e anomalias (REQ-007) ───────────────
            if (isAtivo) ...[
              AnaliseLoteCard(loteId: widget.loteId),
              const SizedBox(height: 16),
            ],

            // ── Grafico de peso ──────────────────────────────────────
            _buildGraficoPeso(state),
            const SizedBox(height: 16),

            // ── Grafico de mortalidade ───────────────────────────────
            _buildGraficoMortalidade(state),
            const SizedBox(height: 16),

            // ── Botao Finalizar ──────────────────────────────────────
            if (isProdutor && isAtivo) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    context.pushNamed(
                      RouteNames.finalizarLote,
                      pathParameters: {'loteId': widget.loteId},
                    );
                  },
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Finalizar Lote'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildIndicadoresGrid(Indicadores indicadores, ThemeData theme) {
    // Cor da viabilidade: verde se >=97%, amarelo 95-97%, vermelho <95%
    Color viabilidadeCor = AppColors.success;
    if (indicadores.viabilidade < 95) {
      viabilidadeCor = AppColors.danger;
    } else if (indicadores.viabilidade < 97) {
      viabilidadeCor = AppColors.warning;
    }

    final pctDia = indicadores.avesVivas + indicadores.mortesHoje > 0
        ? indicadores.mortesHoje /
            (indicadores.avesVivas + indicadores.mortesHoje) *
            100
        : 0.0;

    // celas de altura fixa: em tela larga entram mais colunas em vez de cartoes enormes
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 320,
        mainAxisExtent: 156,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      children: [
        // -- Indicadores primarios (sempre visiveis) --
        IndicatorCard(
          label: 'Dias de Vida',
          valor: '${indicadores.diasDeVida}',
          subtitulo: indicadores.semanaDeVida > 0
              ? '${indicadores.semanaDeVida}ª semana'
              : null,
          icone: Icons.calendar_today,
          compacto: true,
        ),
        IndicatorCard(
          label: 'Aves Vivas',
          valor: NumberUtils.formatInt(indicadores.avesVivas),
          subtitulo:
              'de ${NumberUtils.formatInt(indicadores.avesAlojadas)} alojadas',
          icone: Icons.pets,
          compacto: true,
        ),
        // DOM-017: acumulada colorida pela tabela 5.6 da semana.
        IndicatorCard(
          key: const Key('card_mortalidade'),
          label: 'Mortalidade',
          valor: NumberUtils.formatPercentage(indicadores.mortalidadePct,
              decimals: 2),
          subtitulo: indicadores.mortalidadeAceitavelPct != null
              ? '${NumberUtils.formatInt(indicadores.mortalidadeTotal)} aves · ref. ${NumberUtils.formatPercentage(indicadores.mortalidadeAceitavelPct!)}'
              : '${NumberUtils.formatInt(indicadores.mortalidadeTotal)} aves',
          cor: CoresIndicadores.mortalidadeAcumulada(
              indicadores.mortalidadePct, indicadores.mortalidadeAceitavelPct),
          icone: Icons.warning_amber,
          compacto: true,
        ),
        IndicatorCard(
          label: 'Mortes Hoje',
          valor: NumberUtils.formatInt(indicadores.mortesHoje),
          subtitulo: NumberUtils.formatPercentage(pctDia, decimals: 2),
          cor: CoresIndicadores.mortalidadeDia(pctDia),
          icone: Icons.today,
          compacto: true,
        ),
        IndicatorCard(
          label: 'Viabilidade',
          valor: NumberUtils.formatPercentage(indicadores.viabilidade),
          icone: Icons.check_circle_outline,
          cor: viabilidadeCor,
          compacto: true,
        ),

        // -- Peso (na data da pesagem, D21) --
        if (indicadores.ultimoPesoMedio != null)
          IndicatorCard(
            key: const Key('card_peso'),
            label: 'Peso Médio',
            valor: NumberUtils.formatWeight(indicadores.ultimoPesoMedio!),
            subtitulo: indicadores.pesoPadraoG != null
                ? 'Padrão ${NumberUtils.formatWeight(indicadores.pesoPadraoG!)}'
                    '${indicadores.desvioPesoPct != null ? ' (${_sinal(indicadores.desvioPesoPct!)}%)' : ''}'
                : null,
            cor: CoresIndicadores.desvioPeso(indicadores.desvioPesoPct),
            icone: Icons.monitor_weight,
            compacto: true,
          ),
        if (indicadores.cvPct != null)
          IndicatorCard(
            key: const Key('card_uniformidade'),
            label: 'Uniformidade',
            valor: indicadores.uniformidadePct != null
                ? NumberUtils.formatPercentage(indicadores.uniformidadePct!)
                : '-',
            subtitulo:
                'CV ${NumberUtils.formatPercentage(indicadores.cvPct!)}',
            cor: CoresIndicadores.cv(indicadores.cvPct),
            icone: Icons.equalizer,
            compacto: true,
          ),
        if (indicadores.gpd != null)
          IndicatorCard(
            label: 'GPD',
            valor: '${NumberUtils.formatDecimal(indicadores.gpd!, 1)} g/dia',
            subtitulo: 'Ganho de peso diário',
            icone: Icons.trending_up,
            compacto: true,
          ),

        // -- Indices zootecnicos (classificacao e cor do backend, DOM-020) --
        if (indicadores.ica != null)
          IndicatorCard(
            key: const Key('card_ca'),
            label: 'CA',
            valor: NumberUtils.formatDecimal(indicadores.ica!, 3),
            subtitulo: 'Conversão alimentar',
            cor: IndicatorColors.getICAColor(indicadores.ica!),
            icone: Icons.swap_horiz,
            compacto: true,
          ),
        if (indicadores.iea != null)
          IndicatorCard(
            key: const Key('card_iea'),
            label: 'IEA',
            valor: NumberUtils.formatDecimal(indicadores.iea!, 3),
            subtitulo: 'Eficiência alimentar',
            icone: Icons.eco,
            compacto: true,
          ),
        if (indicadores.iep != null)
          IndicatorCard(
            key: const Key('card_iep'),
            label: 'IEP',
            valor: NumberUtils.formatDecimal(indicadores.iep!, 0),
            subtitulo: indicadores.classificacaoIep,
            cor: CoresIndicadores.iep(indicadores.classificacaoIep),
            icone: Icons.speed,
            compacto: true,
          ),

        // -- Racao --
        if (indicadores.consumoRacaoPorAve != null)
          IndicatorCard(
            label: 'Ração/Ave',
            valor:
                '${NumberUtils.formatDecimal(indicadores.consumoRacaoPorAve!, 2)} kg',
            subtitulo: 'Consumo acumulado',
            icone: Icons.restaurant,
            compacto: true,
          ),
        if (indicadores.saldoRacaoKg != null)
          IndicatorCard(
            label: 'Saldo Ração',
            valor:
                '${NumberUtils.formatDecimal(indicadores.saldoRacaoKg!, 0)} kg',
            subtitulo: indicadores.diasEstoqueRacao != null
                ? '~${NumberUtils.formatDecimal(indicadores.diasEstoqueRacao!, 1)} dias (consumo recente)'
                : null,
            cor: CoresIndicadores.estoqueRacao(indicadores.diasEstoqueRacao),
            icone: Icons.inventory_2,
            compacto: true,
          ),

        // -- Agua do ultimo dia (DOM-010) --
        if (indicadores.consumoAguaDiaL != null)
          IndicatorCard(
            label: 'Água do Dia',
            valor:
                '${NumberUtils.formatDecimal(indicadores.consumoAguaDiaL!, 0)} L',
            subtitulo: indicadores.consumoAguaMlAve != null
                ? '${NumberUtils.formatDecimal(indicadores.consumoAguaMlAve!, 0)} mL/ave'
                : 'Último registro',
            icone: Icons.water_drop,
            compacto: true,
          ),
        if (indicadores.relacaoAguaRacao != null)
          IndicatorCard(
            label: 'Água/Ração',
            valor: NumberUtils.formatDecimal(indicadores.relacaoAguaRacao!, 2),
            subtitulo: 'Ideal: 1,6 a 2,0',
            cor: CoresIndicadores.relacaoAguaRacao(
                indicadores.relacaoAguaRacao!),
            icone: Icons.compare_arrows,
            compacto: true,
          ),
        if (indicadores.densidadeAvesM2 != null)
          IndicatorCard(
            label: 'Densidade',
            valor:
                '${NumberUtils.formatDecimal(indicadores.densidadeAvesM2!, 1)} aves/m²',
            subtitulo: indicadores.densidadeKgM2 != null
                ? '${NumberUtils.formatDecimal(indicadores.densidadeKgM2!, 1)} kg/m²'
                : null,
            icone: Icons.grid_on,
            compacto: true,
          ),
      ],
    );
  }

  static String _sinal(double v) {
    final s = NumberUtils.formatDecimal(v.abs(), 1);
    return v >= 0 ? '+$s' : '-$s';
  }

  Widget _buildGraficoPeso(LoteDetailState state) {
    final dados = state.dadosGraficoPeso;
    if (dados == null) {
      return const GraficoEvolucaoPeso(
        pesoReal: [],
        pesoBenchmark: [],
      );
    }

    // Converter PontoGrafico da entidade para o do widget
    final pesoReal = dados.pesoReal
        .map((p) => PontoGrafico(label: p.label, valor: p.valor))
        .toList();
    final pesoBenchmark = dados.pesoBenchmark
        .map((p) => PontoGrafico(label: p.label, valor: p.valor))
        .toList();

    return GraficoEvolucaoPeso(
      pesoReal: pesoReal,
      pesoBenchmark: pesoBenchmark,
      linhagem: state.lote?.linhagem ?? '',
    );
  }

  Widget _buildGraficoMortalidade(LoteDetailState state) {
    final dados = state.dadosGraficoMortalidade;
    if (dados == null) {
      return const GraficoMortalidade(
        mortalidadeDiaria: [],
        mortalidadeAcumulada: [],
      );
    }

    final diaria = dados.mortalidadeDiaria
        .map((p) => PontoGrafico(label: p.label, valor: p.valor))
        .toList();
    final acumulada = dados.mortalidadeAcumulada
        .map((p) => PontoGrafico(label: p.label, valor: p.valor))
        .toList();

    return GraficoMortalidade(
      mortalidadeDiaria: diaria,
      mortalidadeAcumulada: acumulada,
    );
  }

}
