import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/permissao_lote.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/racao.dart';
import '../../providers/racao_provider.dart';
import 'package:egranja_flutter/features/lote_detail/data/ficha_api.dart';
import '../../widgets/ficha_widgets.dart';

/// Aba de racao do lote.
///
/// Exibe seções de recebimentos e consumos de racao, com FABMenu
/// para adicionar novo recebimento ou consumo.
class LoteRacaoTab extends ConsumerStatefulWidget {
  const LoteRacaoTab({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<LoteRacaoTab> createState() => _LoteRacaoTabState();
}

class _LoteRacaoTabState extends ConsumerState<LoteRacaoTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(racaoProvider(widget.loteId).notifier).fetch();
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = ref.watch(racaoProvider(widget.loteId));
    final theme = Theme.of(context);

    return _buildBody(state, theme);
  }

  Widget _buildBody(RacaoState state, ThemeData theme) {
    if (state.isLoading &&
        state.recebimentos.isEmpty &&
        state.consumos.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: SkeletonList(itemCount: 3),
      );
    }

    if (state.errorMessage != null &&
        state.recebimentos.isEmpty &&
        state.consumos.isEmpty) {
      return AppErrorWidget(
        message: state.errorMessage!,
        onRetry: () =>
            ref.read(racaoProvider(widget.loteId).notifier).fetch(),
      );
    }

    if (state.recebimentos.isEmpty && state.consumos.isEmpty) {
      // Somente leitura (técnico, visualizador): sem botão que o servidor recusaria.
      final pode = podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro);
      return EmptyState(
        icon: Icons.restaurant_outlined,
        titulo: 'Nenhum registro de ração',
        descricao:
            'Registre a ração recebida, as transferências entre criadores e o consumo do lote.',
        actionLabel: pode ? 'Novo movimento de ração' : null,
        actionIcon: pode ? Icons.add : null,
        onAction: !pode
            ? null
            : () {
          context.pushNamed(
            RouteNames.novoRecebimento,
            pathParameters: {'loteId': widget.loteId},
          );
        },
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(balancoRacaoProvider(widget.loteId));
        await ref.read(racaoProvider(widget.loteId).notifier).fetch();
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Balanço no formato da ficha (D112), do servidor ──
            ref.watch(balancoRacaoProvider(widget.loteId)).maybeWhen(
                  data: (b) => BalancoRacaoCard(balanco: b),
                  orElse: () => const SizedBox.shrink(),
                ),
            if (podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro)) ...[
              OutlinedButton.icon(
                key: const Key('racao_novo_movimento'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => context.pushNamed(RouteNames.novoRecebimento, pathParameters: {'loteId': widget.loteId}),
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Novo movimento de ração'),
              ),
              const SizedBox(height: 16),
            ],
            // ── Movimentos ───────────────────────────────────────
            if (state.recebimentos.isNotEmpty) ...[
              Text(
                'Movimentos de ração',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              ...state.recebimentos
                  .map((r) => _RecebimentoCard(recebimento: r)),
              const SizedBox(height: 24),
            ],

            // ── Consumo Diario ───────────────────────────────────
            if (state.consumos.isNotEmpty) ...[
              Text(
                'Consumo diário',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              ...state.consumos.map((c) => _ConsumoCard(consumo: c)),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecebimentoCard extends StatelessWidget {
  const _RecebimentoCard({required this.recebimento});

  final RecebimentoRacao recebimento;

  String _formatDate(String isoDate) {
    try {
      final date = DateTime.parse(isoDate);
      final dia = date.day.toString().padLeft(2, '0');
      final mes = date.month.toString().padLeft(2, '0');
      final ano = date.year;
      return '$dia/$mes/$ano';
    } catch (_) {
      return isoDate;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatDate(recebimento.dataRecebimento),
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  '${recebimento.entrada ? '' : '− '}${NumberUtils.formatDecimal(recebimento.quantidadeKg, 0)} kg',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (recebimento.tipoRacaoNome?.isNotEmpty == true) nomeTipoRacao(recebimento.tipoRacaoNome!),
                MovimentoRacao.rotulo(recebimento.movimento),
                if (recebimento.nfNumero?.isNotEmpty == true) 'NF ${recebimento.nfNumero}',
                if (recebimento.contraparteNome?.isNotEmpty == true) recebimento.contraparteNome!,
                if (recebimento.fornecedor?.isNotEmpty == true) recebimento.fornecedor!,
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsumoCard extends StatelessWidget {
  const _ConsumoCard({required this.consumo});

  final ConsumoRacao consumo;

  String _formatDate(String isoDate) {
    try {
      final date = DateTime.parse(isoDate);
      final dia = date.day.toString().padLeft(2, '0');
      final mes = date.month.toString().padLeft(2, '0');
      final ano = date.year;
      return '$dia/$mes/$ano';
    } catch (_) {
      return isoDate;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _formatDate(consumo.data),
              style: theme.textTheme.bodyMedium,
            ),
            Text(
              '${NumberUtils.formatDecimal(consumo.quantidadeKg, 1)} kg',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Nome do tipo de ração para exibir: os dados de referência do banco não têm
/// acento ("Pre-Inicial", "Finalizacao"; D96 não muda as migrations).
String nomeTipoRacao(String nome) {
  switch (nome.trim().toLowerCase()) {
    case 'pre-inicial':
      return 'Pré-inicial';
    case 'inicial':
      return 'Inicial';
    case 'crescimento':
      return 'Crescimento';
    case 'finalizacao':
      return 'Finalização';
    default:
      return nome;
  }
}
