import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/acoes_diarias.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/core/widgets/lote_card.dart';
import 'package:egranja_flutter/core/widgets/offline_indicator.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/ajuda/presentation/tour_screen.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/assistente_comecar_card.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos.dart';
import 'package:egranja_flutter/features/home/domain/entities/lote.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/home/presentation/widgets/home_widgets.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';

/// Tela inicial do produtor e do colaborador.
///
/// Feita para o celular no galpão: saudação curta, as três ações do dia a
/// dia em botões grandes (receber ração, pesagem, mortalidade; com um lote
/// ativo vão direto ao formulário dele) e os lotes com os quatro números
/// que importam. O resto (ficha, ambiente, GTA, financeiro…) fica no menu
/// e no detalhe do lote. No computador entra também o resumo do dia
/// (lotes, alertas, registros para enviar). Sem botão flutuante: nada
/// fica atrás da barra de navegação do Android. Ao carregar,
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _tourNaPrimeiraVez());
  }

  /// Tour de boas-vindas uma vez só, no primeiro acesso do produtor (D143).
  Future<void> _tourNaPrimeiraVez() async {
    if (!mounted || ref.read(authNotifierProvider).user?.tipo != 'produtor') return;
    final visto = await ref.read(primeiroUsoStoreProvider).visto(MarcaPrimeiroUso.tour);
    if (!visto && mounted) await abrirTour(context);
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

    return Column(
      children: [
        const OfflineIndicator(),
        Expanded(child: _buildContent(state, cabecalho, podeRegistrar, podeCriarLote)),
      ],
    );
  }

  static const _padding = EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.xxl);

  /// A partir desta largura (computador, tablet deitado) entra o resumo do dia.
  static const _larguraResumo = 760.0;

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

    // Primeiro uso (D143): enquanto falta granja, galpão ou o 1º lote, o
    // cartão "Vamos começar" entra no lugar do "Nenhum lote ativo".
    final progresso = state.lotesAtivos.isEmpty && podeCriarLote
        ? ref.watch(progressoPrimeiroUsoProvider).valueOrNull
        : null;
    if (progresso != null && !progresso.completo) {
      return SingleChildScrollView(
        padding: _padding,
        child: LarguraConteudo(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              cabecalho,
              const SizedBox(height: GranjexEspaco.md),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: GranjexEspaco.larguraFormulario),
                  child: AssistenteComecarCard(progresso: progresso),
                ),
              ),
            ],
          ),
        ),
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
    final largo = MediaQuery.sizeOf(context).width >= _larguraResumo;
    final umLote = lotes.length == 1 ? lotes.first : null;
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
              if (podeRegistrar) ...[
                TituloSecao(
                  'O que vai registrar?',
                  subtitulo: umLote != null
                      ? '${umLote.galpaoNome} · dia ${loteParaCard(umLote).diasDeVidaEfetivo}'
                      : 'Depois você escolhe o lote',
                ),
                BotoesAcoesDiarias(prefixoChave: 'home_acao', onAcao: (a) => _quickAction(context, state, a.rota)),
                const SizedBox(height: GranjexEspaco.xl),
              ],
              if (largo) ...[
                ResumoDoDia(lotesAtivos: lotes.length, alertas: lotes.where(loteComAlerta).length),
                const SizedBox(height: GranjexEspaco.xl),
              ] else
                const FaixaParaEnviar(),
              TituloSecao(lotes.length == 1 ? 'Seu lote' : 'Seus lotes'),
              GradeLotes(cards: [for (final l in lotes) _card(l)]),
              if (podeCriarLote) ...[
                const SizedBox(height: GranjexEspaco.lg),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    key: const Key('home_novo_lote'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                    onPressed: () => context.pushNamed(RouteNames.novoLote),
                    icon: const Icon(Icons.add),
                    label: const Text('Novo lote'),
                  ),
                ),
              ],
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

  /// Cartão do lote sem os atalhos: as ações do dia já estão nos botões
  /// grandes acima (um só lugar para registrar).
  Widget _card(Lote lote) {
    return LoteCard(
      data: loteParaCard(lote),
      onTap: () => context.pushNamed(RouteNames.loteDetail, pathParameters: {'loteId': lote.id}),
    );
  }

  /// Abre o formulário de registro (ração, pesagem ou mortalidade): com um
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
      // Muitos lotes ou fonte grande: a lista rola dentro da folha (até 85%
      // da tela) em vez de vazar.
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text('Escolha o lote', style: theme.textTheme.titleLarge),
                ),
                const Divider(),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ...lotes.map((lote) {
                        final card = loteParaCard(lote);
                        return ListTile(
                          minTileHeight: 56,
                          leading: CircleAvatar(
                            backgroundColor: GranjexCores.verdeBroto,
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: FittedBox(
                                child: Text(
                                  '${card.diasDeVidaEfetivo}d',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: GranjexCores.verdeMata,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          title: Text(lote.galpaoNome, key: Key('escolher_lote_${lote.id}')),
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
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }
}
