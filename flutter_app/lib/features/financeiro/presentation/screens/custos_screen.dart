import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/features/financeiro/domain/entities/custo.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import '../providers/financeiro_provider.dart';

/// Tela de listagem de custos do lote.
///
/// Exibe custos com badge de tipo, valor e data.
/// Suporta pull-to-refresh, paginacao e FAB para adicionar.
class CustosScreen extends ConsumerStatefulWidget {
  const CustosScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<CustosScreen> createState() => _CustosScreenState();
}

class _CustosScreenState extends ConsumerState<CustosScreen> {
  final ScrollController _scrollController = ScrollController();
  late String _selectedLoteId;

  @override
  void initState() {
    super.initState();
    _selectedLoteId = widget.loteId;
    Future.microtask(() {
      ref.read(homeProvider.notifier).fetchLotes();
    });
    if (_selectedLoteId.isNotEmpty) {
      Future.microtask(() {
        ref.read(custosProvider(_selectedLoteId).notifier).fetch();
      });
    }
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_selectedLoteId.isEmpty) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      ref.read(custosProvider(_selectedLoteId).notifier).loadMore();
    }
  }

  Future<void> _onRefresh() async {
    await ref.read(custosProvider(_selectedLoteId).notifier).fetch();
  }

  void _onLoteChanged(String loteId) {
    setState(() {
      _selectedLoteId = loteId;
    });
    if (loteId.isNotEmpty) {
      ref.read(custosProvider(loteId).notifier).fetch();
    }
  }

  @override
  Widget build(BuildContext context) {
    final homeState = ref.watch(homeProvider);
    final theme = Theme.of(context);

    // Auto-select first lote if none selected and lotes are loaded
    final lotes = homeState.lotesAtivos;
    if (_selectedLoteId.isEmpty && lotes.isNotEmpty) {
      Future.microtask(() => _onLoteChanged(lotes.first.id));
    }

    final state = _selectedLoteId.isNotEmpty ? ref.watch(custosProvider(_selectedLoteId)) : null;

    return Stack(
      children: [
        // No desktop a lista fica numa coluna de até 960 px, centrada.
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              children: [
                _buildLoteSelector(homeState, theme),
                Expanded(
                  child: _selectedLoteId.isEmpty
                      ? const EmptyState(
                          icon: Icons.money_off,
                          titulo: 'Selecione um lote',
                          descricao: 'Escolha um lote para visualizar os custos.',
                        )
                      : _buildBody(state!, theme),
                ),
              ],
            ),
          ),
        ),
        if (_selectedLoteId.isNotEmpty)
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton(
              onPressed: () => context.pushNamed(RouteNames.novoCusto, queryParameters: {'loteId': _selectedLoteId}),
              child: const Icon(Icons.add),
            ),
          ),
      ],
    );
  }

  Widget _buildLoteSelector(HomeState homeState, ThemeData theme) {
    final lotes = homeState.lotesAtivos;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: DropdownField(
        label: 'Lote',
        value: _selectedLoteId.isNotEmpty ? _selectedLoteId : null,
        options: lotes
            .map((l) => DropdownOption(value: l.id, label: '${l.galpaoNome} - Dia ${l.diasDeVida ?? 0}'))
            .toList(),
        placeholder: 'Selecione um lote...',
        onSelect: (option) => _onLoteChanged(option.value),
      ),
    );
  }

  Widget _buildBody(CustosState state, ThemeData theme) {
    if (state.isLoading && state.custos.isEmpty) {
      return const SkeletonList(itemCount: 5);
    }

    if (state.errorMessage != null && state.custos.isEmpty) {
      return AppErrorWidget(message: state.errorMessage!, onRetry: _onRefresh);
    }

    if (state.custos.isEmpty) {
      return EmptyState(
        icon: Icons.money_off,
        titulo: 'Nenhum custo registrado',
        descricao: 'Registre os custos de produção do lote para calcular o resultado financeiro.',
        actionLabel: 'Registrar custo',
        actionIcon: Icons.add,
        onAction: () => context.pushNamed(RouteNames.novoCusto, queryParameters: {'loteId': _selectedLoteId}),
      );
    }

    return RefreshIndicator(
      onRefresh: _onRefresh,
      child: ListView.separated(
        controller: _scrollController,
        padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 80),
        itemCount: state.custos.length + (state.hasMore ? 1 : 0),
        separatorBuilder: (context, index) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index >= state.custos.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            );
          }

          final custo = state.custos[index];
          return _CustoCard(custo: custo);
        },
      ),
    );
  }
}

/// Card de custo individual com badge de tipo, descricao, valor e data.
class _CustoCard extends StatelessWidget {
  const _CustoCard({required this.custo});

  final Custo custo;

  String _formatData(String? dataStr) {
    if (dataStr == null || dataStr.isEmpty) return '';
    try {
      final date = DateTime.parse(dataStr);
      final dia = date.day.toString().padLeft(2, '0');
      final mes = date.month.toString().padLeft(2, '0');
      final ano = date.year;
      return '$dia/$mes/$ano';
    } catch (_) {
      return dataStr;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = _formatData(custo.data);

    // Descrição inteira em cima (até 2 linhas), categoria e data embaixo,
    // valor à direita. Antes: "Conta de ener..." cortada ao lado do selo.
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    custo.descricao?.trim().isNotEmpty == true
                        ? custo.descricao!
                        : Custo.categoriaLabel(custo.categoria),
                    style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: GranjexCores.verdeBroto,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          Custo.categoriaLabel(custo.categoria),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: GranjexCores.verdeMata,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (data.isNotEmpty)
                        Text(
                          data,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              NumberUtils.formatCurrency(custo.valor),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: GranjexCores.tinta),
            ),
          ],
        ),
      ),
    );
  }
}
