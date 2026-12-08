import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/fab_menu.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/core/widgets/lote_card.dart';
import 'package:egranja_flutter/core/widgets/offline_indicator.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/home/domain/entities/lote.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/home/presentation/widgets/home_widgets.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';

/// Tela inicial do produtor e do colaborador.
///
/// Saudação curta, resumo do dia (lotes ativos, alertas, registros para
/// enviar) e os lotes em cartões compactos, em grade no desktop. Atalhos de
/// registro só para quem pode registrar em alguma granja. Ao carregar,
/// mostra o esqueleto no formato do conteúdo; com dados do aparelho na tela,
/// só uma faixa fina de atualização.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _bloqueada = false;
  final ScrollController _scrollController = ScrollController();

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
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      ref.read(homeProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(homeProvider);
    final authState = ref.watch(authNotifierProvider);
    final nome = authState.user?.nome ?? '';

    // Papéis nas granjas: enquanto carrega, sem atalhos de gravação (nada de
    // botão que aparece e some); lista vazia (sem conexão): quem decide é o servidor.
    final papeis = ref.watch(papeisNasGranjasProvider).valueOrNull;
    bool pode(NivelEscrita n) => papeis != null && (papeis.isEmpty || papeis.any((p) => papelPodeEscrever(p, n)));
    // Inadimplência: a assinatura bloqueia novos registros (402 ESCRITA_BLOQUEADA).
    _bloqueada = ref.watch(estadoContaBannerProvider).valueOrNull?.escritaLiberada == false;
    final podeRegistrar = pode(NivelEscrita.registro) && !_bloqueada;
    final podeCriarLote = pode(NivelEscrita.escrita) && !_bloqueada;

    final cabecalho = CabecalhoInicio(nome: nome, onMensagens: () => context.goNamed(RouteNames.chatList));
    final temLotes = state.lotesAtivos.isNotEmpty;

    final acoes = [
      if (podeRegistrar && temLotes) ...[
        FABAction(
          label: 'Registrar Pesagem',
          icon: Icons.monitor_weight_outlined,
          onPress: () => _quickAction(context, state, RouteNames.novaPesagem),
        ),
        FABAction(
          label: 'Registrar Mortalidade',
          icon: Icons.heart_broken_outlined,
          onPress: () => _quickAction(context, state, RouteNames.novaMortalidade),
        ),
      ],
      if (podeCriarLote)
        FABAction(label: 'Novo lote', icon: Icons.add, onPress: () => context.pushNamed(RouteNames.novoLote)),
    ];

    return Stack(
      children: [
        Column(
          children: [
            const OfflineIndicator(),
            Expanded(child: _buildContent(state, cabecalho, podeRegistrar, podeCriarLote)),
          ],
        ),
        if (acoes.isNotEmpty)
          Positioned(
            right: GranjexEspaco.lg,
            bottom: GranjexEspaco.lg,
            child: FABMenu(actions: acoes),
          ),
      ],
    );
  }

  static const _padding = EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, 96);

  Widget _buildContent(HomeState state, Widget cabecalho, bool podeRegistrar, bool podeCriarLote) {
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

    if (state.error != null && state.lotesAtivos.isEmpty) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, 0),
            child: LarguraConteudo(child: cabecalho),
          ),
          Expanded(
            child: AppErrorWidget(message: state.error!, onRetry: () => ref.read(homeProvider.notifier).fetchLotes()),
          ),
        ],
      );
    }

    if (state.lotesAtivos.isEmpty) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, 0),
            child: LarguraConteudo(child: cabecalho),
          ),
          Expanded(
            child: EmptyState(
              icon: Icons.home_work_outlined,
              titulo: 'Nenhum lote ativo',
              descricao: podeCriarLote
                  ? 'Crie um lote para começar o acompanhamento.'
                  : _bloqueada
                  ? 'Novos lotes voltam a ser liberados quando a fatura em aberto for paga.'
                  : 'Quando houver lote ativo nas suas granjas, ele aparece aqui.',
              actionLabel: podeCriarLote ? 'Novo lote' : null,
              actionIcon: podeCriarLote ? Icons.add : null,
              onAction: podeCriarLote ? () => context.pushNamed(RouteNames.novoLote) : null,
            ),
          ),
        ],
      );
    }

    final lotes = state.lotesAtivos;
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
              const SizedBox(height: GranjexEspaco.xl),
              const TituloSecao('Seus lotes'),
              GradeLotes(cards: [for (final l in lotes) _card(l, podeRegistrar)]),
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

  Widget _card(Lote lote, bool podeRegistrar) {
    final ativo = lote.status == 'ativo' && podeRegistrar;
    return LoteCard(
      data: loteParaCard(lote),
      onTap: () => context.pushNamed(RouteNames.loteDetail, pathParameters: {'loteId': lote.id}),
      onPesagem: ativo ? () => context.pushNamed(RouteNames.novaPesagem, pathParameters: {'loteId': lote.id}) : null,
      onMortalidade: ativo
          ? () => context.pushNamed(RouteNames.novaMortalidade, pathParameters: {'loteId': lote.id})
          : null,
    );
  }

  /// Abre o formulário de registro rápido (pesagem ou mortalidade): com um
  /// lote, vai direto; com mais, pergunta qual.
  void _quickAction(BuildContext context, HomeState state, String routeName) {
    final lotes = state.lotesAtivos;
    if (lotes.isEmpty) return;

    if (lotes.length == 1) {
      context.pushNamed(routeName, pathParameters: {'loteId': lotes.first.id});
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text('Escolha o lote', style: theme.textTheme.titleLarge),
              ),
              const Divider(),
              ...lotes.map((lote) {
                final card = loteParaCard(lote);
                return ListTile(
                  minTileHeight: 56,
                  leading: CircleAvatar(
                    backgroundColor: GranjexCores.verdeBroto,
                    child: Text(
                      '${card.diasDeVidaEfetivo}d',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: GranjexCores.verdeMata,
                      ),
                    ),
                  ),
                  title: Text(lote.galpaoNome),
                  subtitle: Text(
                    [if (lote.linhagem != null) lote.linhagem!, '${card.diasDeVidaEfetivo} dias'].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    context.pushNamed(routeName, pathParameters: {'loteId': lote.id});
                  },
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
