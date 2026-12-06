import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_provider.dart';

/// Formatadores do painel (pt-BR, vírgula decimal). Nulo vira travessão.
class PainelFmt {
  PainelFmt._();

  static String dec(double? v, int casas) =>
      v == null ? '—' : NumberUtils.formatDecimal(v, casas);
  static String pct(double? v, {int casas = 2}) =>
      v == null ? '—' : '${NumberUtils.formatDecimal(v, casas)}%';
  static String pctSinal(double? v) {
    if (v == null) return '—';
    final s = NumberUtils.formatDecimal(v, 1);
    return '${v > 0 ? '+' : ''}$s%';
  }

  static String peso(double? g) => g == null ? '—' : NumberUtils.formatWeight(g);
  static String int_(int v) => NumberUtils.formatInt(v);
}

/// Cor do texto do desvio de peso (AA sobre fundo claro): verde dentro de
/// ±3%, âmbar escuro até ±8%, vermelho acima.
Color corDesvioPeso(double? d) {
  if (d == null) return AppColors.textSecondary;
  final a = d.abs();
  if (a <= 3) return const Color(0xFF2E7D32);
  if (a <= 8) return const Color(0xFF8A4B00);
  return AppColors.danger;
}

/// Dashboard e comparativo entre granjas e lotes (REQ-005).
class PainelScreen extends ConsumerWidget {
  const PainelScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: TabBar(
              key: const Key('painel_tabs'),
              // fundo claro: o tema do TabBar usa texto branco, pensado para a barra verde
              labelColor: Theme.of(context).colorScheme.primary,
              unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
              indicatorColor: Theme.of(context).colorScheme.primary,
              tabs: const [
                Tab(key: Key('painel_tab_resumo'), text: 'Resumo'),
                Tab(key: Key('painel_tab_comparativo'), text: 'Comparativo'),
              ],
            ),
          ),
          const Expanded(
            child: TabBarView(children: [_ResumoTab(), _ComparativoTab()]),
          ),
        ],
      ),
    );
  }
}

class _ResumoTab extends ConsumerWidget {
  const _ResumoTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(painelDashboardProvider);
    return async.when(
      loading: () => const SkeletonList(itemCount: 4),
      error: (e, _) => AppErrorWidget(
        message: 'Não foi possível carregar o painel. Verifique a conexão.',
        onRetry: () => ref.invalidate(painelDashboardProvider),
      ),
      data: (d) {
        if (d.granjas.isEmpty) {
          return const EmptyState(
            icon: Icons.agriculture_outlined,
            titulo: 'Nenhuma granja ainda',
            descricao: 'Cadastre uma granja e um lote para ver o painel.',
          );
        }
        return RefreshIndicator(
          onRefresh: () async => ref.refresh(painelDashboardProvider.future),
          child: ListView(
            key: const Key('painel_resumo_lista'),
            padding: const EdgeInsets.all(16),
            children: [
              _Totais(d: d),
              const SizedBox(height: 16),
              for (final g in d.granjas) ...[
                _GranjaCard(g: g),
                const SizedBox(height: 12),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.rotulo, required this.valor, this.k});
  final String rotulo;
  final String valor;
  final Key? k;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$rotulo: $valor',
      child: ExcludeSemantics(
        child: Container(
          key: k,
          constraints: const BoxConstraints(minWidth: 140),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rotulo,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 14)),
              const SizedBox(height: 4),
              Text(valor,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Totais extends StatelessWidget {
  const _Totais({required this.d});
  final PainelDashboard d;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      key: const Key('painel_totais'),
      spacing: 8,
      runSpacing: 8,
      children: [
        _Kpi(k: const Key('kpi_granjas'), rotulo: 'Granjas', valor: PainelFmt.int_(d.totalGranjas)),
        _Kpi(k: const Key('kpi_lotes'), rotulo: 'Lotes ativos', valor: PainelFmt.int_(d.totalLotesAtivos)),
        _Kpi(k: const Key('kpi_aves'), rotulo: 'Aves vivas', valor: PainelFmt.int_(d.totalAvesVivas)),
        _Kpi(k: const Key('kpi_mortalidade'), rotulo: 'Mortalidade', valor: PainelFmt.pct(d.mortalidadeMedia)),
        _Kpi(k: const Key('kpi_ica'), rotulo: 'CA médio', valor: PainelFmt.dec(d.icaMedio, 3)),
        _Kpi(k: const Key('kpi_iep'), rotulo: 'IEP médio', valor: PainelFmt.dec(d.iepMedio, 0)),
        _Kpi(k: const Key('kpi_gpd'), rotulo: 'GPD médio', valor: d.gpdMedio == null ? '—' : '${PainelFmt.dec(d.gpdMedio, 1)} g/dia'),
      ],
    );
  }
}

class _GranjaCard extends StatelessWidget {
  const _GranjaCard({required this.g});
  final PainelGranja g;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: Key('painel_granja_${g.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(g.nome,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 4),
            Text(
              '${PainelFmt.int_(g.totalGalpoes)} ${NumberUtils.pluralizar(g.totalGalpoes, 'galpão', 'galpões')} · ${PainelFmt.int_(g.totalLotesAtivos)} ${NumberUtils.pluralizar(g.totalLotesAtivos, 'lote ativo', 'lotes ativos')} · ${PainelFmt.int_(g.totalAvesVivas)} ${NumberUtils.pluralizar(g.totalAvesVivas, 'ave viva', 'aves vivas')}',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 16, runSpacing: 4, children: [
              Text('Mortalidade ${PainelFmt.pct(g.mortalidadePct)}'),
              Text('CA ${PainelFmt.dec(g.icaMedio, 3)}'),
              Text('IEP ${PainelFmt.dec(g.iepMedio, 0)}'),
              Text('GPD ${PainelFmt.dec(g.gpdMedio, 1)} g/dia'),
            ]),
            if (g.lotes.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Sem lote ativo nesta granja.',
                    style: TextStyle(color: AppColors.textSecondary)),
              ),
            for (final l in g.lotes) _LoteLinha(l: l),
          ],
        ),
      ),
    );
  }
}

class _LoteLinha extends StatelessWidget {
  const _LoteLinha({required this.l});
  final PainelLote l;

  @override
  Widget build(BuildContext context) {
    final desvio = l.desvioPesoPct;
    final resumo =
        '${l.galpaoNome}, ${l.diasDeVida} dias, peso ${PainelFmt.peso(l.pesoMedioG)} contra padrão ${PainelFmt.peso(l.pesoPadraoG)}, '
        'CA ${PainelFmt.dec(l.ica, 3)}, IEP ${PainelFmt.dec(l.iep, 0)}, mortalidade ${PainelFmt.pct(l.mortalidadePct)}';
    return Semantics(
      button: true,
      label: resumo,
      child: InkWell(
        key: Key('painel_lote_${l.loteId}'),
        onTap: () => context.pushNamed(RouteNames.loteDetail, pathParameters: {'loteId': l.loteId}),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${l.galpaoNome} · ${l.diasDeVida} d',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          'Peso ${PainelFmt.peso(l.pesoMedioG)} (padrão ${PainelFmt.peso(l.pesoPadraoG)})',
                          style: const TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Text(PainelFmt.pctSinal(desvio),
                      style: TextStyle(fontWeight: FontWeight.w700, color: corDesvioPeso(desvio))),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Comparativo ───────────────────────────────────────────────────────────

class _ComparativoTab extends ConsumerStatefulWidget {
  const _ComparativoTab();

  @override
  ConsumerState<_ComparativoTab> createState() => _ComparativoTabState();
}

class _ComparativoTabState extends ConsumerState<_ComparativoTab> {
  String _status = 'ativo';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(painelComparativoProvider(_status));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Semantics(
            label: 'Filtrar lotes por situação',
            child: SegmentedButton<String>(
              key: const Key('painel_filtro_status'),
              showSelectedIcon: false,
              style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48))),
              segments: const [
                ButtonSegment(value: 'ativo', label: Text('Ativos')),
                ButtonSegment(value: 'finalizado', label: Text('Finalizados')),
                ButtonSegment(value: 'todos', label: Text('Todos')),
              ],
              selected: {_status},
              onSelectionChanged: (s) => setState(() => _status = s.first),
            ),
          ),
        ),
        Expanded(
          child: async.when(
            loading: () => const SkeletonList(itemCount: 4),
            error: (e, _) => AppErrorWidget(
              message: 'Não foi possível carregar o comparativo.',
              onRetry: () => ref.invalidate(painelComparativoProvider(_status)),
            ),
            data: (c) {
              if (c.lotes.isEmpty) {
                return const EmptyState(
                  icon: Icons.compare_arrows,
                  titulo: 'Nada para comparar',
                  descricao: 'Não há lotes nesta situação.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.refresh(painelComparativoProvider(_status).future),
                child: ListView(
                  key: const Key('painel_comparativo_lista'),
                  padding: const EdgeInsets.all(16),
                  children: [
                    Semantics(
                      header: true,
                      child: Text('Granjas por IEP',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(height: 8),
                    for (final g in c.granjas) _LinhaRanking(
                      k: Key('rank_granja_${g.id}'),
                      posicao: g.rankingIep,
                      titulo: g.nome,
                      subtitulo: '${PainelFmt.int_(g.totalLotes)} lotes · mortalidade ${PainelFmt.pct(g.mortalidadePct)}',
                      ca: g.icaMedio,
                      iep: g.iepMedio,
                      gpd: g.gpdMedio,
                      desvio: g.desvioPesoMedioPct,
                    ),
                    const SizedBox(height: 16),
                    Semantics(
                      header: true,
                      child: Text('Lotes por IEP',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(height: 8),
                    for (final l in c.lotes) _LinhaRanking(
                      k: Key('rank_lote_${l.loteId}'),
                      posicao: l.rankingIep,
                      titulo: '${l.granjaNome} · ${l.galpaoNome}',
                      subtitulo: '${l.diasDeVida} dias · mortalidade ${PainelFmt.pct(l.mortalidadePct)}${l.ativo ? '' : ' · finalizado'}',
                      ca: l.ica,
                      iep: l.iep,
                      gpd: l.gpd,
                      desvio: l.desvioPesoPct,
                      onTap: () => context.pushNamed(RouteNames.loteDetail, pathParameters: {'loteId': l.loteId}),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LinhaRanking extends StatelessWidget {
  const _LinhaRanking({
    required this.k,
    required this.titulo,
    required this.subtitulo,
    this.posicao,
    this.ca,
    this.iep,
    this.gpd,
    this.desvio,
    this.onTap,
  });

  final Key k;
  final int? posicao;
  final String titulo;
  final String subtitulo;
  final double? ca;
  final double? iep;
  final double? gpd;
  final double? desvio;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rotulo =
        '${posicao == null ? 'Sem posição' : '$posicaoº lugar'}, $titulo, IEP ${PainelFmt.dec(iep, 0)}, CA ${PainelFmt.dec(ca, 3)}, '
        'GPD ${PainelFmt.dec(gpd, 1)} gramas por dia, peso ${PainelFmt.pctSinal(desvio)} do padrão';
    return Semantics(
      button: onTap != null,
      label: rotulo,
      child: Card(
        key: k,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.white,
                      child: Text(posicao?.toString() ?? '–'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(subtitulo, style: const TextStyle(color: AppColors.textSecondary)),
                          const SizedBox(height: 4),
                          Wrap(spacing: 12, children: [
                            Text('IEP ${PainelFmt.dec(iep, 0)}'),
                            Text('CA ${PainelFmt.dec(ca, 3)}'),
                            Text('GPD ${PainelFmt.dec(gpd, 1)} g'),
                            Text('Peso ${PainelFmt.pctSinal(desvio)}',
                                style: TextStyle(color: corDesvioPeso(desvio), fontWeight: FontWeight.w600)),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
