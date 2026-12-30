import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/core/widgets/lote_card.dart';
import 'package:egranja_flutter/core/widgets/offline_indicator.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/home/domain/entities/lote.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/home/presentation/widgets/home_widgets.dart';

/// Filtro de alertas da tela do técnico.
enum _AlertFilter { todos, comAlertas, semAlertas }

/// Tela inicial do técnico.
///
/// Saudação, resumo do dia, busca por galpão, filtro de alertas e os lotes
/// em cartões compactos, os que pedem atenção primeiro. Os cartões não
/// oferecem atalhos de registro diário (o servidor recusaria); o único
/// registro do técnico é a visita técnica (D129), pelo botão "Registrar
/// visita".
class HomeTecnicoScreen extends ConsumerStatefulWidget {
  const HomeTecnicoScreen({super.key});

  @override
  ConsumerState<HomeTecnicoScreen> createState() => _HomeTecnicoScreenState();
}

class _HomeTecnicoScreenState extends ConsumerState<HomeTecnicoScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();

  _AlertFilter _alertFilter = _AlertFilter.todos;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(homeProvider.notifier).fetchLotes();
    });
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      ref.read(homeProvider.notifier).loadMore();
    }
  }

  static int _gravidade(Lote l) => switch (loteParaCard(l).estado) {
    GranjexEstado.critico => 0,
    GranjexEstado.atencao => 1,
    _ => 2,
  };

  /// Filtra por alerta e busca; ordena com os que pedem atenção primeiro.
  List<Lote> _filterLotes(List<Lote> lotes) {
    var filtered = switch (_alertFilter) {
      _AlertFilter.comAlertas => lotes.where(loteComAlerta).toList(),
      _AlertFilter.semAlertas => lotes.where((l) => !loteComAlerta(l)).toList(),
      _AlertFilter.todos => List.of(lotes),
    };
    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      filtered = filtered.where((l) => l.galpaoNome.toLowerCase().contains(query)).toList();
    }
    // Ordenação estável: mantém a ordem do servidor dentro do mesmo estado.
    final indexado = filtered.asMap().entries.toList()
      ..sort((a, b) {
        final g = _gravidade(a.value).compareTo(_gravidade(b.value));
        return g != 0 ? g : a.key.compareTo(b.key);
      });
    return [for (final e in indexado) e.value];
  }

  static const _padding = EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.xl);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(homeProvider);
    final nome = ref.watch(authNotifierProvider).user?.nome ?? '';
    final cabecalho = CabecalhoInicio(nome: nome, onMensagens: () => context.goNamed(RouteNames.chatList));

    return Column(
      children: [
        const OfflineIndicator(),
        Expanded(child: _buildContent(state, cabecalho)),
      ],
    );
  }

  Widget _buildContent(HomeState state, Widget cabecalho) {
    if (aguardandoPrimeiraCarga(ref, state)) {
      return SingleChildScrollView(
        padding: _padding,
        child: LarguraConteudo(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [cabecalho, const CarregandoInicio()],
          ),
        ),
      );
    }

    Widget comCabecalho(Widget corpo) => Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, 0),
          child: LarguraConteudo(child: cabecalho),
        ),
        Expanded(child: corpo),
      ],
    );

    if (state.error != null && state.lotesAtivos.isEmpty) {
      return comCabecalho(
        AppErrorWidget(message: state.error!, onRetry: () => ref.read(homeProvider.notifier).fetchLotes()),
      );
    }

    if (state.lotesAtivos.isEmpty) {
      return comCabecalho(
        const EmptyState(
          icon: Icons.home_work_outlined,
          titulo: 'Nenhum lote ativo',
          descricao: 'Os lotes ativos dos produtores vinculados aparecem aqui.',
        ),
      );
    }

    final lotes = state.lotesAtivos;
    final filtrados = _filterLotes(lotes);

    return RefreshIndicator(
      onRefresh: () => ref.read(homeProvider.notifier).refresh(),
      child: SingleChildScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: _padding,
        child: LarguraConteudo(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cabecalho,
              if (state.isLoading) const FaixaAtualizando(),
              ResumoDoDia(lotesAtivos: lotes.length, alertas: lotes.where(loteComAlerta).length),
              const SizedBox(height: GranjexEspaco.lg),
              SizedBox(
                height: 56,
                child: FilledButton.icon(
                  key: const Key('home_registrar_visita'),
                  onPressed: () => _registrarVisita(lotes),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Registrar visita'),
                ),
              ),
              const SizedBox(height: GranjexEspaco.xl),
              const TituloSecao('Lotes acompanhados'),
              _buildSearchAndFilter(),
              const SizedBox(height: GranjexEspaco.md),
              if (filtrados.isEmpty)
                const SizedBox(
                  height: 320,
                  child: EmptyState(
                    icon: Icons.filter_list_off,
                    titulo: 'Nenhum resultado',
                    descricao: 'Nenhum lote corresponde aos filtros escolhidos.',
                  ),
                )
              else
                GradeLotes(
                  cards: [
                    for (final l in filtrados)
                      LoteCard(
                        data: loteParaCard(l),
                        onTap: () => context.pushNamed(RouteNames.loteDetail, pathParameters: {'loteId': l.id}),
                      ),
                  ],
                ),
              if (state.hasMore)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: GranjexEspaco.lg),
                  child: Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Escolhe o lote (direto, se houver um só) e abre a visita técnica.
  Future<void> _registrarVisita(List<Lote> lotes) async {
    final escolhido = lotes.length == 1
        ? lotes.first
        : await showModalBottomSheet<Lote>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (ctx) => SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
                child: ListView(shrinkWrap: true, children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(GranjexEspaco.lg, 0, GranjexEspaco.lg, GranjexEspaco.sm),
                    child: TituloSecao('Visita em qual lote?'),
                  ),
                  for (final l in _filterLotes(lotes))
                    ListTile(
                      key: Key('visita_lote_${l.id}'),
                      leading: const Icon(Icons.home_work_outlined),
                      title: Text(l.galpaoNome),
                      subtitle: l.diasDeVida == null ? null : Text('${l.diasDeVida} dias'),
                      onTap: () => Navigator.pop(ctx, l),
                    ),
                ]),
              ),
            ),
          );
    if (escolhido == null || !mounted) return;
    context.pushNamed(RouteNames.visitaTecnica, pathParameters: {'loteId': escolhido.id});
  }

  Widget _buildSearchAndFilter() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Buscar por galpão…',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear),
                    tooltip: 'Limpar busca',
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                  )
                : null,
          ),
          onChanged: (value) => setState(() => _searchQuery = value),
        ),
        const SizedBox(height: GranjexEspaco.sm),
        Wrap(
          spacing: GranjexEspaco.sm,
          runSpacing: GranjexEspaco.xs,
          children: [
            _chip('Todos', _AlertFilter.todos),
            _chip('Com alertas', _AlertFilter.comAlertas),
            _chip('Sem alertas', _AlertFilter.semAlertas),
          ],
        ),
      ],
    );
  }

  Widget _chip(String label, _AlertFilter filter) {
    return FilterChip(
      label: Text(label),
      selected: _alertFilter == filter,
      onSelected: (_) => setState(() => _alertFilter = filter),
    );
  }
}
