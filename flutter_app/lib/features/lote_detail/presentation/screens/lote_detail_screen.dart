import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/config/app_config.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/area_segura.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/linha_do_tempo_screen.dart';
import '../providers/lote_detail_provider.dart';
import '../utils/permissao_lote.dart';
import '../widgets/lote_detalhe_cabecalho.dart';
import 'tabs/lote_agua_tab.dart';
import 'tabs/lote_ambiente_tab.dart';
import 'tabs/lote_ficha_tab.dart';
import 'tabs/lote_mortalidade_tab.dart';
import 'tabs/lote_pesagens_tab.dart';
import 'tabs/lote_racao_tab.dart';
import 'tabs/lote_resumo_tab.dart';

/// Detalhe de um lote: cabeçalho informativo (galpão, linhagem e sexo,
/// idade, aves vivas, alojamento e apanha) e as abas Resumo, Pesagens,
/// Mortalidade, Ração, Ficha (páginas 2 e 3 da ficha da integradora), Água, Ambiente e Linha do tempo. As abas carregam os dados ao
/// abrir. O botão de ações rápidas só oferece registro para quem pode
/// registrar no lote.
class LoteDetailScreen extends ConsumerStatefulWidget {
  const LoteDetailScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<LoteDetailScreen> createState() => _LoteDetailScreenState();
}

class _LoteDetailScreenState extends ConsumerState<LoteDetailScreen> with TickerProviderStateMixin {
  late final TabController _tabController;

  /// Celular: o cabeçalho verde vira uma barra de uma linha ao rolar a aba
  /// para baixo e volta inteiro quando a aba chega ao topo.
  bool _compacto = false;

  /// Largura abaixo da qual o cabeçalho empilha (e pode recolher). Igual ao
  /// corte do [LoteDetalheCabecalho]; no desktop ele é uma linha só e fica fixo.
  static const _larguraCelular = 760.0;

  /// Só recolhe se, mesmo depois de ganhar a altura do cabeçalho, a lista
  /// ainda rolar: evita o vai e vem em abas curtas.
  static const _sobraMinima = 240.0;

  bool _aoRolar(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final m = n.metrics;
    bool? compacto;
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      if (!_compacto && delta > 0 && m.pixels > 48 && m.maxScrollExtent > _sobraMinima) compacto = true;
      if (_compacto && delta < 0 && m.pixels <= m.minScrollExtent) compacto = false;
    } else if (n is OverscrollNotification && n.overscroll < 0 && _compacto) {
      compacto = false;
    }
    if (compacto != null && compacto != _compacto) setState(() => _compacto = compacto!);
    return false;
  }

  void _aoTrocarAba() {
    // Cada aba tem sua rolagem: ao trocar, o cabeçalho volta inteiro.
    if (_compacto && !_tabController.indexIsChanging) setState(() => _compacto = false);
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 8, vsync: this)..addListener(_aoTrocarAba);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(loteDetailProvider(widget.loteId).notifier).fetchIndicadores();
    });
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_aoTrocarAba)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(loteDetailProvider(widget.loteId));
    final isAtivo = state.lote?.status == 'ativo';
    final podeRegistrar = podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro);
    final podeVisita = podeGravarNoLote(ref, widget.loteId, NivelEscrita.visita);
    // Visualizador só consulta: sem atalhos (WhatsApp e IA de campo também gravam).
    final soConsulta = ref.watch(papelNoLoteProvider(widget.loteId)).valueOrNull == 'visualizador';

    Widget aba(Widget filho) => LarguraConteudo(child: filho);

    return Stack(
      children: [
        Column(
          children: [
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                alignment: Alignment.topCenter,
                child: LoteDetalheCabecalho(
                  lote: state.lote,
                  indicadores: state.indicadores,
                  compacto: _compacto && MediaQuery.sizeOf(context).width < _larguraCelular,
                ),
              ),
            ),
            // Faixa verde de ponta a ponta, contínua com o cabeçalho; as abas
            // começam alinhadas ao texto do cabeçalho (16 px no celular, borda
            // da coluna de 1080 no desktop): o recuo vem do labelPadding.
            Material(
              key: const Key('lote_abas_faixa'),
              color: GranjexCores.verdeCampo,
              child: LarguraConteudo(
                larguraMaxima: GranjexEspaco.larguraConteudo + 2 * GranjexEspaco.lg,
                child: SizedBox(
                  // A TabBar rolável encolhe para o tamanho das abas; ocupa a
                  // coluna toda para que as abas fiquem à esquerda.
                  width: double.infinity,
                  child: TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    padding: EdgeInsets.zero,
                    labelPadding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.lg),
                    tabs: const [
                      Tab(text: 'Resumo'),
                      Tab(text: 'Pesagens'),
                      Tab(text: 'Mortalidade'),
                      Tab(text: 'Ração'),
                      Tab(text: 'Ficha'),
                      Tab(text: 'Água'),
                      Tab(text: 'Ambiente'),
                      Tab(text: 'Linha do tempo'),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: _aoRolar,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    aba(LoteResumoTab(loteId: widget.loteId)),
                    aba(LotePesagensTab(loteId: widget.loteId)),
                    aba(LoteMortalidadeTab(loteId: widget.loteId)),
                    aba(LoteRacaoTab(loteId: widget.loteId)),
                    aba(LoteFichaTab(loteId: widget.loteId)),
                    aba(LoteAguaTab(loteId: widget.loteId)),
                    aba(LoteAmbienteTab(loteId: widget.loteId)),
                    aba(LinhaDoTempoConteudo(loteId: widget.loteId)),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (isAtivo && !soConsulta)
          FabPosicionado(
            child: _QuickActionsFAB(loteId: widget.loteId, podeRegistrar: podeRegistrar, podeVisita: podeVisita),
          ),
      ],
    );
  }
}

/// FAB com ações rápidas: registro do dia (para quem pode registrar),
/// WhatsApp e IA de campo, sem precisar trocar de aba.
class _QuickActionsFAB extends StatefulWidget {
  const _QuickActionsFAB({required this.loteId, required this.podeRegistrar, this.podeVisita = false});

  /// Técnico (ou dono) registra a visita técnica (D129).
  final bool podeVisita;

  final String loteId;
  final bool podeRegistrar;

  @override
  State<_QuickActionsFAB> createState() => _QuickActionsFABState();
}

class _QuickActionsFABState extends State<_QuickActionsFAB> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _expandAnimation;
  bool _isOpen = false;

  /// As três do dia a dia ficam por último: logo acima do +, perto do
  /// polegar, na mesma ordem da tela inicial.
  static const _diarias = [
    (label: 'Receber ração', icon: Icons.local_shipping_outlined, route: RouteNames.novoRecebimento),
    (label: 'Pesagem', icon: Icons.monitor_weight_outlined, route: RouteNames.novaPesagem),
    (label: 'Mortalidade', icon: Icons.heart_broken_outlined, route: RouteNames.novaMortalidade),
  ];
  static const _registro = [
    (label: 'Consumo de ração', icon: Icons.grain, route: RouteNames.novoConsumo),
    (label: 'Água', icon: Icons.water_drop_outlined, route: RouteNames.novoConsumoAgua),
    (label: 'Foto de anotação', icon: Icons.document_scanner_outlined, route: RouteNames.fotoAnotacao), // D101
  ];
  static const _visita = (label: 'Visita técnica', icon: Icons.fact_check_outlined, route: RouteNames.visitaTecnica); // D126

  static const _outras = [
    (label: 'WhatsApp', icon: Icons.share, route: RouteNames.whatsapp), // P2-D (§4.12)
    if (AppConfig.iaCampo) (label: 'IA de campo (Beta)', icon: Icons.auto_awesome, route: RouteNames.iaCampo), // P3-B; D141
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 250));
    _expandAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _isOpen = !_isOpen;
      _isOpen ? _controller.forward() : _controller.reverse();
    });
  }

  void _close() {
    setState(() {
      _isOpen = false;
      _controller.reverse();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = [
      if (widget.podeVisita) _visita,
      if (widget.podeRegistrar) ..._registro,
      ..._outras,
      if (widget.podeRegistrar) ..._diarias,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Fechado, os itens não recebem toque nem aparecem na leitura de tela.
        IgnorePointer(
          ignoring: !_isOpen,
          child: ExcludeSemantics(
            excluding: !_isOpen,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(actions.length, (index) {
                final action = actions[index];
                final reverseIndex = actions.length - 1 - index;
                return FadeTransition(
                  opacity: _expandAnimation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: Offset(0, (reverseIndex + 1) * 0.3),
                      end: Offset.zero,
                    ).animate(_expandAnimation),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Material(
                            elevation: 2,
                            borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno),
                            color: GranjexCores.branco,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Text(
                                action.label,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                          const SizedBox(width: GranjexEspaco.sm),
                          FloatingActionButton(
                            heroTag: 'quick_action_${action.route}',
                            backgroundColor: GranjexCores.verdeCampo,
                            foregroundColor: GranjexCores.branco,
                            onPressed: () {
                              _close();
                              context.pushNamed(action.route, pathParameters: {'loteId': widget.loteId});
                            },
                            child: Icon(action.icon),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
        const SizedBox(height: GranjexEspaco.xs),
        FloatingActionButton(
          heroTag: 'quick_actions_main',
          backgroundColor: GranjexCores.ambarCampanula,
          foregroundColor: GranjexCores.tinta,
          onPressed: _toggle,
          tooltip: _isOpen ? 'Fechar ações rápidas' : 'Ações rápidas',
          child: AnimatedRotation(
            turns: _isOpen ? 0.125 : 0,
            duration: const Duration(milliseconds: 250),
            child: const Icon(Icons.add),
          ),
        ),
      ],
    );
  }
}
