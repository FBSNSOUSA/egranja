import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/theme/indicator_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/core/widgets/grafico_evolucao_peso.dart';
import 'package:egranja_flutter/core/widgets/grafico_mortalidade.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/cores_indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/estado_indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/permissao_lote.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/visao_produtor.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/registro_form_layout.dart' show SecaoRecolhivel;
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/resumo_widgets.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/alojamento_cards.dart';
import 'package:egranja_flutter/features/painel/presentation/analise_lote_card.dart';
import '../../providers/lote_detail_provider.dart';

/// Um indicador montado para a grade, com o nome usado na faixa de situação.
class _Item {
  const _Item(this.card, {this.nome, this.estado, this.essencial = false});
  final Widget card;

  /// Entra na visão simples do produtor (mortalidade, peso, mortes de hoje
  /// e aves vivas); os outros ficam em "Todos os indicadores".
  final bool essencial;

  /// Nome na frase da situação; `null` = não entra no resumo (ex.: IEP, que
  /// só faz sentido no fechamento).
  final String? nome;
  final GranjexEstado? estado;
}

/// Valor + unidade de um peso em gramas: "950 g" ou "2,74 kg".
(String, String) _peso(double g) =>
    g >= 1000 ? (NumberUtils.formatDecimal(g / 1000, 2), 'kg') : (NumberUtils.formatInt(g), 'g');

String _sinal(double v) {
  final s = NumberUtils.formatDecimal(v.abs(), 1);
  return v >= 0 ? '+$s' : '-$s';
}

/// Aba Resumo do lote: situação geral, registro do dia, indicadores
/// zootécnicos em cartões compactos, projeção, gráficos e finalização.
///
/// Produtor no celular ([visaoSimplesDoLote]): as três ações do dia em
/// botões grandes, a faixa de situação e só quatro números; o resto
/// (indicadores técnicos, projeção, análise, alojamento, gráficos) fica em
/// "Todos os indicadores e gráficos", recolhido.
class LoteResumoTab extends ConsumerStatefulWidget {
  const LoteResumoTab({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<LoteResumoTab> createState() => _LoteResumoTabState();
}

class _LoteResumoTabState extends ConsumerState<LoteResumoTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  /// Visão simples: "Todos os indicadores e gráficos" aberto.
  bool _verTudo = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(loteDetailProvider(widget.loteId).notifier);
      notifier.fetchDadosGraficoPeso();
      notifier.fetchDadosGraficoMortalidade();
    });
  }

  Future<void> _onRefresh() async {
    final notifier = ref.read(loteDetailProvider(widget.loteId).notifier);
    notifier.invalidateCache();
    await notifier.fetchIndicadores(forceRefresh: true);
    await notifier.fetchDadosGraficoPeso();
    await notifier.fetchDadosGraficoMortalidade();
  }

  void _tentarDeNovo() => ref.read(loteDetailProvider(widget.loteId).notifier).fetchIndicadores(forceRefresh: true);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = ref.watch(loteDetailProvider(widget.loteId));
    final authState = ref.watch(authNotifierProvider);
    final isAtivo = state.lote?.status == 'ativo';
    final podeRegistrar = isAtivo && podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro);
    final simples = visaoSimplesDoLote(ref, context);
    Widget acoes() => simples ? AcoesDiariasLote(loteId: widget.loteId) : AcoesRegistroLote(loteId: widget.loteId);

    const padding = EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.rodapeFab);

    if (state.isLoading && state.indicadores == null) {
      return const SingleChildScrollView(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MensagemCarregando(mensagem: 'Carregando indicadores do lote…'),
            SkeletonResumoLote(),
          ],
        ),
      );
    }

    final indicadores = state.indicadores;
    if (indicadores == null) {
      // Sem os indicadores do servidor mas com o lote no aparelho (sem sinal
      // ou lote ainda não enviado): o registro continua liberado.
      if (state.lote != null) {
        return SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SituacaoLoteFaixa(
                estado: GranjexEstado.info,
                texto: state.errorMessage ?? 'Os indicadores aparecem quando houver sinal.',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _tentarDeNovo,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Tentar novamente'),
                ),
              ),
              if (podeRegistrar) ...[
                const SizedBox(height: GranjexEspaco.lg),
                acoes(),
              ],
              const SizedBox(height: GranjexEspaco.lg),
              AlojamentoCards(loteId: widget.loteId),
            ],
          ),
        );
      }
      if (state.errorMessage != null) {
        return AppErrorWidget(message: state.errorMessage!, onRetry: _tentarDeNovo);
      }
      return const SizedBox.shrink();
    }

    final principais = _principais(indicadores);
    final complementares = _complementares(indicadores);
    // Lote fechado: valem os números oficiais do abate. Os cartões da última
    // pesagem (e "mortes hoje", "água do dia") contradiriam o fechamento.
    final encerrado = indicadores.fechamento != null;
    final situacao = encerrado ? null : _situacao([...principais, ...complementares]);
    final isProdutor = authState.user?.tipo == 'produtor';
    final podeFinalizar = isProdutor && isAtivo && podeGravarNoLote(ref, widget.loteId, NivelEscrita.escrita);
    if (simples) {
      return _visaoSimples(state, indicadores, principais, complementares, situacao, podeRegistrar, podeFinalizar);
    }

    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Fechamento oficial (lote finalizado, D22) ────────────
            if (indicadores.fechamento != null) ...[
              FechamentoOficialCard(fechamento: indicadores.fechamento!),
              const SizedBox(height: GranjexEspaco.lg),
            ],

            // ── Situação em uma linha ────────────────────────────────
            ?situacao,
            if (situacao != null) const SizedBox(height: GranjexEspaco.xl),

            // ── Registro do dia (só quem pode registrar) ─────────────
            if (podeRegistrar) ...[acoes(), const SizedBox(height: GranjexEspaco.xl)],

            // ── Indicadores principais ───────────────────────────────
            if (!encerrado) ...[
              const TituloSecao('Indicadores'),
              if (indicadores.idadePesagem != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(Icons.scale_outlined, size: 18, color: GranjexCores.cinzaTexto),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          legendaPesagem(indicadores),
                          key: const Key('legenda_pesagem'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              GradeResponsiva(key: const Key('grade_indicadores'), children: [for (final i in principais) i.card]),

              if (complementares.isNotEmpty) ...[
                const SizedBox(height: GranjexEspaco.xl),
                const TituloSecao('Ração, água e galpão'),
                GradeResponsiva(children: [for (final i in complementares) i.card]),
              ],
              const SizedBox(height: GranjexEspaco.xl),
            ],

            ..._analises(state, indicadores, isAtivo),
            const SizedBox(height: GranjexEspaco.lg),

            // ── Finalizar ────────────────────────────────────────────
            if (podeFinalizar) _botaoFinalizar(),
          ],
        ),
      ),
    );
  }

  /// Projeção, análise, formação do lote e gráficos.
  List<Widget> _analises(LoteDetailState state, Indicadores indicadores, bool isAtivo) {
    return [
            // ── Projeção de peso (REQ-003) ───────────────────────────
            if (indicadores.projecaoPeso != null && isAtivo) ...[
              ProjecaoPesoCard(projecao: indicadores.projecaoPeso!),
              const SizedBox(height: GranjexEspaco.lg),
            ],

            // ── Previsão de peso e anomalias (REQ-007) ───────────────
            if (isAtivo) ...[AnaliseLoteCard(loteId: widget.loteId), const SizedBox(height: GranjexEspaco.lg)],

            // ── Formação do lote e recebimento (D109) ────────────────
            AlojamentoCards(loteId: widget.loteId),

            // ── Gráficos: lado a lado no desktop ─────────────────────
            LayoutBuilder(
              builder: (context, c) {
                final peso = _buildGraficoPeso(state);
                final mortalidade = _buildGraficoMortalidade(state);
                if (c.maxWidth < 900) {
                  return Column(
                    children: [
                      peso,
                      const SizedBox(height: GranjexEspaco.lg),
                      mortalidade,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: peso),
                    const SizedBox(width: GranjexEspaco.lg),
                    Expanded(child: mortalidade),
                  ],
                );
              },
            ),
    ];
  }

  Widget _botaoFinalizar() => Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: FilledButton.icon(
            key: const Key('botao_finalizar_lote'),
            onPressed: () => context.pushNamed(RouteNames.finalizarLote, pathParameters: {'loteId': widget.loteId}),
            icon: const Icon(Icons.flag_outlined),
            label: const Text('Finalizar lote'),
          ),
        ),
      );

  /// Produtor no celular: ações do dia, situação, quatro números e o resto
  /// recolhido.
  Widget _visaoSimples(
    LoteDetailState state,
    Indicadores indicadores,
    List<_Item> principais,
    List<_Item> complementares,
    Widget? situacao,
    bool podeRegistrar,
    bool podeFinalizar,
  ) {
    final isAtivo = state.lote?.status == 'ativo';
    final encerrado = indicadores.fechamento != null;
    final essenciais = principais.where((i) => i.essencial).toList();
    final outros = principais.where((i) => !i.essencial).toList();
    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.rodapeFab),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (indicadores.fechamento != null) ...[
              FechamentoOficialCard(fechamento: indicadores.fechamento!),
              const SizedBox(height: GranjexEspaco.lg),
            ],
            if (podeRegistrar) ...[AcoesDiariasLote(loteId: widget.loteId), const SizedBox(height: GranjexEspaco.xl)],
            ?situacao,
            if (situacao != null) const SizedBox(height: GranjexEspaco.md),
            if (!encerrado && essenciais.isNotEmpty) ...[
              // Fonte grande: cartões mais largos (uma coluna no celular), para
              // "Mortalidade acumulada" não quebrar no meio da palavra.
              GradeResponsiva(
                key: const Key('grade_indicadores'),
                larguraMinima: MediaQuery.textScalerOf(context).scale(160),
                children: [for (final i in essenciais) i.card],
              ),
              const SizedBox(height: GranjexEspaco.lg),
            ],
            SecaoRecolhivel(
              chave: 'resumo_ver_tudo',
              titulo: 'Todos os indicadores e gráficos',
              resumo: encerrado ? 'Projeção, formação do lote e gráficos' : 'CA, uniformidade, GPD, ração, água e gráficos',
              aberta: _verTudo,
              onAlternar: () => setState(() => _verTudo = !_verTudo),
              filhos: [
                if (!encerrado && indicadores.idadePesagem != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
                    child: Text(
                      legendaPesagem(indicadores),
                      key: const Key('legenda_pesagem'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (!encerrado && outros.isNotEmpty) ...[
                  GradeResponsiva(children: [for (final i in outros) i.card]),
                  const SizedBox(height: GranjexEspaco.lg),
                ],
                if (!encerrado && complementares.isNotEmpty) ...[
                  const TituloSecao('Ração, água e galpão'),
                  GradeResponsiva(children: [for (final i in complementares) i.card]),
                  const SizedBox(height: GranjexEspaco.lg),
                ],
                ..._analises(state, indicadores, isAtivo),
              ],
            ),
            if (podeFinalizar) ...[const SizedBox(height: GranjexEspaco.xl), _botaoFinalizar()],
          ],
        ),
      ),
    );
  }

  /// Faixa de situação: só com indicadores que têm referência para a idade.
  Widget? _situacao(List<_Item> itens) {
    final comNome = itens.where((i) => i.nome != null && i.estado != null).toList();
    final pior = piorEstado(comNome.map((i) => i.estado));
    if (pior == null) return null;
    if (pior == GranjexEstado.ok) {
      return const SituacaoLoteFaixa(estado: GranjexEstado.ok, texto: 'Indicadores dentro do esperado para a idade.');
    }
    final fora = comNome
        .where((i) => i.estado == GranjexEstado.critico || i.estado == GranjexEstado.atencao)
        .map((i) => i.nome!)
        .toList();
    final prefixo = pior == GranjexEstado.critico ? 'Fora do esperado' : 'Atenção';
    return SituacaoLoteFaixa(estado: pior, texto: '$prefixo: ${fora.join(', ')}. Confira o galpão.');
  }

  List<_Item> _principais(Indicadores i) {
    final pctDia = i.avesVivas + i.mortesHoje > 0 ? i.mortesHoje / (i.avesVivas + i.mortesHoje) * 100 : 0.0;
    final viabilidade = i.viabilidade < 95
        ? AppColors.danger
        : i.viabilidade < 97
        ? AppColors.warning
        : AppColors.success;

    final itens = <_Item>[];
    void add(Widget card, {String? nome, GranjexEstado? estado, bool essencial = false}) =>
        itens.add(_Item(card, nome: nome, estado: estado, essencial: essencial));

    // DOM-017: acumulada colorida pela tabela 5.6 da semana.
    final eMort = estadoDaCor(CoresIndicadores.mortalidadeAcumulada(i.mortalidadePct, i.mortalidadeAceitavelPct));
    add(
      IndicadorResumoCard(
        key: const Key('card_mortalidade'),
        rotulo: 'Mortalidade acumulada',
        valor: NumberUtils.formatDecimal(i.mortalidadePct, 2),
        unidade: '%',
        comparacao: [
          '${NumberUtils.formatInt(i.mortalidadeTotal)} ${NumberUtils.pluralizar(i.mortalidadeTotal, 'ave', 'aves')}',
          if (i.mortalidadeAceitavelPct != null) 'ref. até ${NumberUtils.formatPercentage(i.mortalidadeAceitavelPct!)}',
        ].join(' · '),
        estado: eMort,
        icone: Icons.heart_broken_outlined,
      ),
      nome: 'mortalidade acumulada',
      estado: eMort,
      essencial: true,
    );

    // Peso na data da pesagem (D21).
    if (i.ultimoPesoMedio != null) {
      final (v, u) = _peso(i.ultimoPesoMedio!);
      final ePeso = estadoDaCor(CoresIndicadores.desvioPeso(i.desvioPesoPct));
      add(
        IndicadorResumoCard(
          key: const Key('card_peso'),
          rotulo: 'Peso médio',
          valor: v,
          unidade: u,
          comparacao: i.pesoPadraoG != null
              ? 'Padrão ${NumberUtils.formatWeight(i.pesoPadraoG!)}'
                    '${i.desvioPesoPct != null ? ' (${_sinal(i.desvioPesoPct!)}%)' : ''}'
              : 'Sem padrão para a idade',
          estado: ePeso,
          icone: Icons.monitor_weight_outlined,
        ),
        nome: 'peso médio',
        estado: ePeso,
        essencial: true,
      );
    }

    // Classificação e cor do backend (DOM-020).
    if (i.ica != null) {
      final eCa = estadoDaCor(IndicatorColors.getICAColor(i.ica!));
      add(
        IndicadorResumoCard(
          key: const Key('card_ca'),
          rotulo: 'Conversão alimentar (CA)',
          valor: NumberUtils.formatDecimal(i.ica!, 3),
          comparacao: 'kg de ração por kg de ave',
          estado: eCa,
          icone: Icons.swap_horiz,
        ),
        nome: 'conversão alimentar',
        estado: eCa,
      );
    }

    final eDia = estadoDaCor(CoresIndicadores.mortalidadeDia(pctDia));
    add(
      IndicadorResumoCard(
        rotulo: 'Mortes hoje',
        valor: NumberUtils.formatInt(i.mortesHoje),
        unidade: NumberUtils.pluralizar(i.mortesHoje, 'ave', 'aves'),
        comparacao: '${NumberUtils.formatPercentage(pctDia, decimals: 2)} do lote',
        estado: eDia,
        icone: Icons.today_outlined,
      ),
      nome: 'mortes de hoje',
      estado: eDia,
      essencial: true,
    );

    add(
      IndicadorResumoCard(
        rotulo: 'Viabilidade',
        valor: NumberUtils.formatDecimal(i.viabilidade, 1),
        unidade: '%',
        comparacao: '${NumberUtils.formatInt(i.avesVivas)} de ${NumberUtils.formatInt(i.avesAlojadas)} aves',
        estado: estadoDaCor(viabilidade),
        icone: Icons.favorite_border,
      ),
      essencial: true,
    );

    if (i.cvPct != null) {
      final eCv = estadoDaCor(CoresIndicadores.cv(i.cvPct));
      add(
        IndicadorResumoCard(
          key: const Key('card_uniformidade'),
          rotulo: 'Uniformidade',
          valor: i.uniformidadePct != null ? NumberUtils.formatDecimal(i.uniformidadePct!, 1) : '–',
          unidade: i.uniformidadePct != null ? '%' : null,
          comparacao: 'CV ${NumberUtils.formatPercentage(i.cvPct!)}',
          estado: eCv,
          icone: Icons.equalizer,
        ),
        nome: 'uniformidade',
        estado: eCv,
      );
    }

    if (i.gpd != null) {
      add(
        IndicadorResumoCard(
          rotulo: 'GPD',
          valor: NumberUtils.formatDecimal(i.gpd!, 1),
          unidade: 'g/dia',
          comparacao: 'Média desde o alojamento',
          icone: Icons.trending_up,
        ),
      );
    }

    if (i.iep != null) {
      add(
        IndicadorResumoCard(
          key: const Key('card_iep'),
          rotulo: 'IEP',
          valor: NumberUtils.formatDecimal(i.iep!, 0),
          comparacao: i.classificacaoIep ?? 'Eficiência produtiva',
          estado: estadoDaCor(CoresIndicadores.iep(i.classificacaoIep)),
          icone: Icons.speed,
        ),
      );
    }

    if (i.iea != null) {
      add(
        IndicadorResumoCard(
          key: const Key('card_iea'),
          rotulo: 'IEA',
          valor: NumberUtils.formatDecimal(i.iea!, 3),
          comparacao: 'Eficiência alimentar',
          icone: Icons.eco_outlined,
        ),
      );
    }
    return itens;
  }

  List<_Item> _complementares(Indicadores i) {
    final itens = <_Item>[];

    if (i.consumoRacaoPorAve != null) {
      itens.add(
        _Item(
          IndicadorResumoCard(
            rotulo: 'Ração por ave',
            valor: NumberUtils.formatDecimal(i.consumoRacaoPorAve!, 2),
            unidade: 'kg',
            comparacao: 'Consumo acumulado',
            icone: Icons.grain,
          ),
        ),
      );
    }
    if (i.saldoRacaoKg != null) {
      final e = estadoDaCor(CoresIndicadores.estoqueRacao(i.diasEstoqueRacao));
      itens.add(
        _Item(
          IndicadorResumoCard(
            rotulo: 'Saldo de ração',
            valor: NumberUtils.formatDecimal(i.saldoRacaoKg!, 0),
            unidade: 'kg',
            comparacao: i.diasEstoqueRacao != null
                ? 'Dá para ~${NumberUtils.formatDecimal(i.diasEstoqueRacao!, 1)} dias'
                : null,
            estado: e,
            icone: Icons.inventory_2_outlined,
          ),
          nome: 'saldo de ração',
          estado: e,
        ),
      );
    }
    // Água do último dia (DOM-010).
    if (i.consumoAguaDiaL != null) {
      itens.add(
        _Item(
          IndicadorResumoCard(
            rotulo: 'Água do dia',
            valor: NumberUtils.formatDecimal(i.consumoAguaDiaL!, 0),
            unidade: 'L',
            comparacao: i.consumoAguaMlAve != null
                ? '${NumberUtils.formatDecimal(i.consumoAguaMlAve!, 0)} mL por ave'
                : 'Último registro',
            icone: Icons.water_drop_outlined,
          ),
        ),
      );
    }
    if (i.relacaoAguaRacao != null) {
      final e = estadoDaCor(CoresIndicadores.relacaoAguaRacao(i.relacaoAguaRacao!));
      itens.add(
        _Item(
          IndicadorResumoCard(
            rotulo: 'Água por ração',
            valor: NumberUtils.formatDecimal(i.relacaoAguaRacao!, 2),
            comparacao: 'Ideal de 1,6 a 2,0',
            estado: e,
            icone: Icons.compare_arrows,
          ),
          nome: 'relação água/ração',
          estado: e,
        ),
      );
    }
    if (i.densidadeAvesM2 != null) {
      itens.add(
        _Item(
          IndicadorResumoCard(
            rotulo: 'Densidade',
            valor: NumberUtils.formatDecimal(i.densidadeAvesM2!, 1),
            unidade: 'aves/m²',
            comparacao: i.densidadeKgM2 != null ? '${NumberUtils.formatDecimal(i.densidadeKgM2!, 1)} kg/m²' : null,
            icone: Icons.grid_on,
          ),
        ),
      );
    }
    return itens;
  }

  Widget _buildGraficoPeso(LoteDetailState state) {
    final dados = state.dadosGraficoPeso;
    if (dados == null) {
      return const GraficoEvolucaoPeso(pesoReal: [], pesoBenchmark: []);
    }
    return GraficoEvolucaoPeso(
      pesoReal: dados.pesoReal.map((p) => PontoGrafico(label: p.label, valor: p.valor)).toList(),
      pesoBenchmark: dados.pesoBenchmark.map((p) => PontoGrafico(label: p.label, valor: p.valor)).toList(),
      linhagem: state.lote?.linhagem ?? '',
    );
  }

  Widget _buildGraficoMortalidade(LoteDetailState state) {
    final dados = state.dadosGraficoMortalidade;
    if (dados == null) {
      return const GraficoMortalidade(mortalidadeDiaria: [], mortalidadeAcumulada: []);
    }
    return GraficoMortalidade(
      mortalidadeDiaria: dados.mortalidadeDiaria.map((p) => PontoGrafico(label: p.label, valor: p.valor)).toList(),
      mortalidadeAcumulada: dados.mortalidadeAcumulada
          .map((p) => PontoGrafico(label: p.label, valor: p.valor))
          .toList(),
    );
  }
}
