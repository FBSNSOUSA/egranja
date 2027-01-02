import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart' hide PesagemItem;
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/grafico_evolucao_peso.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/features/lote_detail/domain/curva_padrao.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/pesagem.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import '../../providers/pesagens_provider.dart';
import '../../utils/permissao_lote.dart';
import '../../widgets/lote_contexto_header.dart';
import '../../widgets/pesagem_painel.dart';

/// Largura máxima do conteúdo da aba no desktop.
const double kLarguraAbaPesagens = 900;

String _dataBr(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Pesagem com idade e padrão resolvidos (do servidor ou, offline, pela curva
/// embarcada e data de alojamento do lote).
class PesagemComPadrao {
  PesagemComPadrao(this.pesagem, {this.idadeDias, this.padraoG});

  factory PesagemComPadrao.de(Pesagem p, {String? dataAlojamento, CurvaPadrao? curva}) {
    final data = DateTime.tryParse(p.data);
    final idade = p.idadeDias ?? (data == null ? null : idadeNaData(dataAlojamento, data));
    final padrao = (p.pesoPadraoG != null && p.pesoPadraoG! > 0)
        ? p.pesoPadraoG
        : (curva != null && idade != null ? curva.pesoNoDia(idade) : null);
    return PesagemComPadrao(p, idadeDias: idade, padraoG: padrao);
  }

  final Pesagem pesagem;
  final int? idadeDias;
  final double? padraoG;

  bool get aveAAve => pesagem.metodo == 'ave_a_ave';
  double? get diferencaG => padraoG == null ? null : pesagem.pesoMedio - padraoG!;
  double? get diferencaPct {
    if (padraoG == null || padraoG! <= 0) return null;
    return pesagem.desvioPct ?? ((pesagem.pesoMedio - padraoG!) / padraoG! * 1000).round() / 10;
  }

  String get metodoRotulo {
    final n = pesagem.quantidadeTotal;
    final aves = '${NumberUtils.formatInt(n)} ${n == 1 ? 'ave' : 'aves'}';
    return aveAAve ? 'Ave a ave ($aves)' : 'Por lote ($aves)';
  }
}

/// Aba de pesagens do lote: curva real x padrão no topo e lista compacta.
class LotePesagensTab extends ConsumerStatefulWidget {
  const LotePesagensTab({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<LotePesagensTab> createState() => _LotePesagensTabState();
}

class _LotePesagensTabState extends ConsumerState<LotePesagensTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final ScrollController _scrollController = ScrollController();

  Pesagen? _draft;
  int _draftItemCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(pesagensProvider(widget.loteId).notifier).fetch();
      _checkDraft();
    });
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _checkDraft() async {
    try {
      final dao = ref.read(pesagensDaoProvider);
      final draft = await dao.getDraft(widget.loteId, DateTime.now());
      if (!mounted) return;
      final count = draft == null ? 0 : (await dao.getItemsByPesagemId(draft.id.toString())).length;
      if (!mounted) return;
      setState(() {
        _draft = draft;
        _draftItemCount = count;
      });
    } catch (_) {
      // Sem banco local (ex.: testes): segue sem rascunho.
    }
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      ref.read(pesagensProvider(widget.loteId).notifier).loadMore();
    }
  }

  Future<void> _navigateToForm() async {
    await context.pushNamed(RouteNames.novaPesagem, pathParameters: {'loteId': widget.loteId});
    if (mounted) _checkDraft();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = ref.watch(pesagensProvider(widget.loteId));
    final podeGravar = podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro);
    final lote = loteParaContexto(ref, widget.loteId);
    final curva = CurvaPadrao.daLinhagem(lote?.linhagem);
    // Lote ativo: o gráfico vai até hoje; finalizado: até a finalização.
    final fim = lote == null
        ? null
        : (lote.status == 'ativo' ? DateTime.now() : DateTime.tryParse(lote.dataFinalizacao ?? ''));
    final idadeAtual = fim == null ? null : idadeNaData(lote?.dataAlojamento, fim);
    // Primeira carga do aparelho: o pull chega em páginas, por data de
    // alteração; pesagens recentes podem ainda não ter chegado.
    final sync = ref.watch(syncProvider);
    final recebendo = sync.isSyncing && sync.lastSync == null;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kLarguraAbaPesagens),
        child: _buildBody(state, podeGravar, lote?.dataAlojamento, curva,
            idadeAtual: idadeAtual, recebendo: recebendo),
      ),
    );
  }

  Widget _avisoRecebendo(ThemeData theme) {
    return Padding(
      key: const Key('pesagens_sincronizando'),
      padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: GranjexEspaco.xs),
          Text('Recebendo dados do servidor. Pesagens recentes podem levar alguns segundos para aparecer.',
              style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _buildDraftBanner(ThemeData theme) {
    const estado = GranjexEstado.atencao;
    final amostras = '$_draftItemCount ${_draftItemCount == 1 ? 'registro salvo' : 'registros salvos'}';
    return Card(
      key: const Key('pesagens_rascunho'),
      margin: const EdgeInsets.only(bottom: GranjexEspaco.md),
      color: estado.fundo,
      child: Padding(
        padding: const EdgeInsets.all(GranjexEspaco.md),
        child: Row(
          children: [
            Icon(Icons.edit_note, color: estado.cor, size: 28),
            const SizedBox(width: GranjexEspaco.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pesagem em andamento', style: theme.textTheme.titleSmall),
                  Text(amostras, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: GranjexEspaco.sm),
            FilledButton(
              key: const Key('pesagens_continuar'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _navigateToForm,
              child: const Text('Continuar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PesagensState state, bool podeGravar, String? dataAlojamento, CurvaPadrao? curva,
      {int? idadeAtual, bool recebendo = false}) {
    final theme = Theme.of(context);
    if (state.isLoading && state.pesagens.isEmpty) {
      return const Padding(padding: EdgeInsets.all(16), child: SkeletonList(itemCount: 3));
    }
    if (state.errorMessage != null && state.pesagens.isEmpty) {
      return AppErrorWidget(
        message: state.errorMessage!,
        onRetry: () => ref.read(pesagensProvider(widget.loteId).notifier).fetch(),
      );
    }

    if (state.pesagens.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(GranjexEspaco.md, GranjexEspaco.md, GranjexEspaco.md, GranjexEspaco.rodapeFab),
        children: [
          if (recebendo) _avisoRecebendo(theme),
          if (_draft != null && podeGravar) _buildDraftBanner(theme),
          EmptyState(
            key: const Key('pesagens_vazio'),
            icon: Icons.monitor_weight_outlined,
            titulo: 'Nenhuma pesagem ainda',
            descricao: podeGravar
                ? 'Pese uma amostra de aves (30 é o recomendado) para acompanhar a curva '
                    'de crescimento contra o padrão da linhagem.'
                : 'Quando a equipe registrar pesagens, a curva de crescimento aparece aqui.',
            actionLabel: podeGravar ? 'Nova pesagem' : null,
            actionIcon: Icons.add,
            onAction: podeGravar ? _navigateToForm : null,
          ),
        ],
      );
    }

    final itens = [
      for (final p in state.pesagens)
        PesagemComPadrao.de(p, dataAlojamento: dataAlojamento, curva: curva),
    ];
    final cabecalho = <Widget>[
      if (recebendo) _avisoRecebendo(theme),
      if (_draft != null && podeGravar) _buildDraftBanner(theme),
      _CardCurva(itens: itens, curva: curva, idadeAtual: idadeAtual),
      const SizedBox(height: GranjexEspaco.lg),
      Padding(
        padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
        child: Text(
          '${itens.length} ${itens.length == 1 ? 'pesagem' : 'pesagens'}',
          style: theme.textTheme.titleMedium,
        ),
      ),
    ];

    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(pesagensProvider(widget.loteId).notifier).fetch();
        await _checkDraft();
      },
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, GranjexEspaco.rodapeFab),
        itemCount: cabecalho.length + itens.length + (state.isLoading ? 1 : 0),
        itemBuilder: (context, index) {
          if (index < cabecalho.length) return cabecalho[index];
          final i = index - cabecalho.length;
          if (i >= itens.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return PesagemLinha(
            item: itens[i],
            onTap: () => _showPesagemDetail(context, itens[i]),
          );
        },
      ),
    );
  }
}

class _CardCurva extends StatelessWidget {
  const _CardCurva({required this.itens, required this.curva, this.idadeAtual});

  final List<PesagemComPadrao> itens;
  final CurvaPadrao? curva;

  /// Idade do lote hoje (ou na finalização): o eixo X vai até ela.
  final int? idadeAtual;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pontos = [
      for (final i in itens)
        if (i.idadeDias != null) (i.idadeDias!, i.pesagem.pesoMedio),
    ];
    final ultimaPesagem = pontos.fold<int>(0, (m, p) => p.$1 > m ? p.$1 : m);
    final maxDia = math.max(ultimaPesagem, math.min(idadeAtual ?? 0, CurvaPadrao.diaMaximo));
    return Card(
      key: const Key('pesagens_curva'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Curva de crescimento', style: theme.textTheme.titleLarge),
            Text('Peso médio (g) por idade do lote', style: theme.textTheme.bodySmall),
            const SizedBox(height: GranjexEspaco.md),
            if (pontos.isEmpty)
              Text(
                'Sem a data de alojamento não dá para posicionar as pesagens por idade.',
                style: theme.textTheme.bodyMedium,
              )
            else
              GraficoCurvaPeso(
                pontosReais: pontos,
                curvaPadrao: curva?.diaria(maxDia) ?? const [],
                rotuloPadrao: curva?.rotulo,
                ateDia: maxDia,
              ),
          ],
        ),
      ),
    );
  }
}

/// Linha compacta da lista: data, idade, método, média e diferença ao padrão.
class PesagemLinha extends StatelessWidget {
  const PesagemLinha({super.key, required this.item, this.onTap});

  final PesagemComPadrao item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = item.pesagem;
    final idade = item.idadeDias == null
        ? null
        : '${item.idadeDias} ${item.idadeDias == 1 ? 'dia' : 'dias'}';
    final pct = item.diferencaPct;
    final difG = item.diferencaG;
    return Card(
      key: Key('pesagem_linha_${p.id}'),
      margin: const EdgeInsets.only(bottom: GranjexEspaco.sm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [_dataBr(p.data), ?idade].join(' · '),
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(item.metodoRotulo, style: theme.textTheme.bodySmall),
                      // Wrap: no celular "CV 8%" desce inteiro para a linha de
                      // baixo, em vez de quebrar "Uniformidade 82% · CV" no meio.
                      if (item.aveAAve && (p.cvPct != null || p.uniformidadePct != null))
                        Wrap(
                          key: Key('pesagem_linha_${p.id}_uniformidade'),
                          spacing: GranjexEspaco.md,
                          children: [
                            if (p.uniformidadePct != null)
                              Text('Uniformidade ${NumberUtils.formatPercentage(p.uniformidadePct!)}',
                                  style: theme.textTheme.bodySmall),
                            if (p.cvPct != null)
                              Text('CV ${NumberUtils.formatPercentage(p.cvPct!)}', style: theme.textTheme.bodySmall),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: GranjexEspaco.md),
                // Sem flex: valor e selo ficam colados à direita da linha.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        gramas(p.pesoMedio),
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (pct != null && difG != null)
                        EstadoSelo(
                          key: Key('pesagem_linha_${p.id}_desvio'),
                          estado: estadoDe(nivelDesvio(pct)),
                          texto: '${comSinal(difG, gramas)} (${comSinal(pct, (v) => NumberUtils.formatPercentage(v))})',
                        )
                      else
                        Text('Sem padrão', style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _showPesagemDetail(BuildContext context, PesagemComPadrao item) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SafeArea(top: false, child: _PesagemDetailSheet(item: item)),
  );
}

class _PesagemDetailSheet extends StatelessWidget {
  const _PesagemDetailSheet({required this.item});

  final PesagemComPadrao item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = item.pesagem;
    final items = p.items;
    final pesosAves = [
      for (final i in items)
        if (i.quantidade == 1) i.peso,
    ];
    final pct = item.diferencaPct;
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) {
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              key: const Key('pesagem_detalhe'),
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              children: [
                Text(
                  [_dataBr(p.data), if (item.idadeDias != null) '${item.idadeDias} dias'].join(' · '),
                  style: theme.textTheme.titleMedium,
                ),
                Text(item.metodoRotulo, style: theme.textTheme.bodySmall),
                const SizedBox(height: GranjexEspaco.md),
                Text('Peso médio', style: theme.textTheme.labelLarge),
                Text(
                  gramas(p.pesoMedio),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: GranjexCores.verdeCampo,
                  ),
                ),
                if (pct != null && item.diferencaG != null) ...[
                  const SizedBox(height: GranjexEspaco.xs),
                  Text('Padrão: ${gramas(item.padraoG!)}', style: theme.textTheme.bodyMedium),
                  const SizedBox(height: GranjexEspaco.xs),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: EstadoSelo(
                      estado: estadoDe(nivelDesvio(pct)),
                      texto: '${comSinal(item.diferencaG!, gramas)} · ${rotuloDesvio(pct)}',
                    ),
                  ),
                ],
                const SizedBox(height: GranjexEspaco.md),
                Wrap(
                  spacing: GranjexEspaco.lg,
                  runSpacing: GranjexEspaco.sm,
                  children: [
                    _Dado('Aves pesadas', NumberUtils.formatInt(p.quantidadeTotal)),
                    _Dado('Peso total', NumberUtils.formatWeight(p.pesoTotal)),
                    if (p.uniformidadePct != null)
                      _Dado('Uniformidade', NumberUtils.formatPercentage(p.uniformidadePct!)),
                    if (p.cvPct != null) _Dado('CV', NumberUtils.formatPercentage(p.cvPct!)),
                  ],
                ),
                if (pesosAves.length >= 3) ...[
                  const SizedBox(height: GranjexEspaco.lg),
                  Text('Distribuição dos pesos', style: theme.textTheme.titleSmall),
                  const SizedBox(height: GranjexEspaco.sm),
                  PesagemHistograma(pesosG: pesosAves, mediaG: p.pesoMedio, padraoG: item.padraoG),
                ],
                if (items.isNotEmpty && !item.aveAAve) ...[
                  const Divider(height: 32),
                  Text('Grupos pesados', style: theme.textTheme.titleSmall),
                  for (var i = 0; i < items.length; i++)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Grupo ${i + 1}: ${NumberUtils.formatInt(items[i].quantidade)} aves'),
                      subtitle: Text('Total ${NumberUtils.formatWeight(items[i].peso)}'),
                      trailing: Text('média ${gramas(items[i].pesoMedio)}',
                          style: theme.textTheme.bodyMedium),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Dado extends StatelessWidget {
  const _Dado(this.rotulo, this.valor);
  final String rotulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(rotulo, style: theme.textTheme.labelMedium),
        Text(valor, style: theme.textTheme.titleMedium),
      ],
    );
  }
}
