import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/data/ficha_api.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_mortalidade.dart';
import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';
import '../../providers/ficha_provider.dart';
import '../../providers/lote_detail_provider.dart';
import '../../providers/mortalidade_provider.dart';
import '../../utils/permissao_lote.dart';
import '../../widgets/ficha_completude_card.dart';
import '../../widgets/ficha_pagina3_cards.dart';
import '../../widgets/ficha_pagina4_cards.dart';
import '../../widgets/ficha_widgets.dart';
import '../../widgets/lote_contexto_header.dart' show loteParaContexto;
import '../../widgets/registro_form_layout.dart';

/// Aba "Ficha": completude por página e o PDF para a integradora (Onda C2);
/// as páginas 2 (Onda B1), 3 (Onda B2) e 4 (Onda C1) da Ficha de
/// Acompanhamento do Lote. Página 4: matriz de visitas do técnico (só
/// leitura), orientações com "Ciente" e o fechamento da ficha. Página 3: água, cloro e pH, produtos químicos,
/// medicamentos, intervalo entre lotes e observações do parceiro.
/// A grade semanal de mortalidade e os frangos para consumo próprio vêm do
/// aparelho (funcionam sem rede); o balanço de ração e a pesagem programada
/// × realizada vêm do servidor.
class LoteFichaTab extends ConsumerStatefulWidget {
  const LoteFichaTab({super.key, required this.loteId, this.hoje});

  final String loteId;

  /// Data de hoje (testes).
  final DateTime? hoje;

  @override
  ConsumerState<LoteFichaTab> createState() => _LoteFichaTabState();
}

class _LoteFichaTabState extends ConsumerState<LoteFichaTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  bool _exportando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(mortalidadeProvider(widget.loteId).notifier).fetch();
    });
  }

  Future<void> _exportarCsv() async {
    setState(() => _exportando = true);
    try {
      final svc = ref.read(relatorioArquivoServiceProvider);
      final arq = await svc.baixarMortalidadeSemanalCsv(widget.loteId);
      await svc.compartilhar(arq, texto: 'Ficha do lote: mortalidade semanal');
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível exportar a grade. Confira a conexão.');
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  Future<void> _novaRetirada() async {
    final r = await showDialog<({DateTime data, int quantidade, String? obs})>(
      context: context,
      builder: (_) => const _RetiradaDialog(),
    );
    if (r == null || !mounted) return;
    try {
      await ref.read(retiradasRepoProvider).registrar(
            loteId: widget.loteId,
            data: dataIso(r.data),
            quantidade: r.quantidade,
            observacao: r.obs,
          );
      ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
      if (mounted) mostrarSucessoRegistro(context, 'Retirada salva no aparelho. O envio ao servidor é automático.');
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível salvar a retirada.');
    }
  }

  Future<void> _editarRacaoFinal(String? atual) async {
    final inicial = DateTime.tryParse(atual ?? '') ?? (widget.hoje ?? DateTime.now());
    final data = await showDatePicker(
      context: context,
      initialDate: inicial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      helpText: 'Início do consumo da ração final',
    );
    if (data == null || !mounted) return;
    try {
      await ref.read(fichaApiProvider).atualizarFicha(widget.loteId, dataInicioRacaoFinal: dataIso(data));
      ref.invalidate(balancoRacaoProvider(widget.loteId));
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível salvar a data. Confira a conexão.');
    }
  }

  Future<void> _trocarPerfil(String? perfil) async {
    try {
      await ref.read(fichaApiProvider).atualizarFicha(widget.loteId,
          perfilPesagem: perfil, limparPerfil: perfil == null);
      ref.invalidate(planoPesagemProvider(widget.loteId));
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível trocar o perfil. Confira a conexão.');
    }
  }

  Widget _semRede(String texto, VoidCallback tentar) => Row(children: [
        Expanded(child: Text(texto, style: Theme.of(context).textTheme.bodySmall)),
        TextButton(onPressed: tentar, child: const Text('Tentar de novo')),
      ]);

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final lote = loteParaContexto(ref, widget.loteId);
    final mortes = ref.watch(mortalidadeProvider(widget.loteId)).mortalidades;
    final causas = ref.watch(causasMortalidadeProvider).valueOrNull;
    final retiradas = ref.watch(retiradasAvesProvider(widget.loteId)).valueOrNull ?? const <RetiradaAves>[];
    final podeRegistrar = podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro);
    final podeGerir = podeGravarNoLote(ref, widget.loteId, NivelEscrita.escrita);
    final podeVisita = podeGravarNoLote(ref, widget.loteId, NivelEscrita.visita);
    final papel = ref.watch(papelNoLoteProvider(widget.loteId)).valueOrNull;
    final alojamento = DateTime.tryParse(lote?.dataAlojamento ?? '');

    return ListView(
      padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.rodapeFab),
      children: [
        // Onda C2 (D136, D139): o que falta por página e o PDF da ficha.
        CompletudeFichaCard(loteId: widget.loteId),
        FichaCard(
          key: const Key('card_grade_mortalidade'),
          titulo: 'Mortalidade semanal',
          icone: Icons.grid_on_outlined,
          acao: IconButton(
            key: const Key('ficha_exportar_csv'),
            tooltip: 'Exportar a grade em CSV',
            onPressed: _exportando ? null : _exportarCsv,
            icon: _exportando
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.ios_share),
          ),
          children: [
            if (lote == null || alojamento == null)
              const LinearProgressIndicator()
            else
              GradeMortalidadeView(
                grade: gradeDosRegistros(alojamento, lote.quantidade, mortes, causas: causas),
                hoje: widget.hoje ?? DateTime.now(),
                ate: lote.status == 'finalizado' ? DateTime.tryParse(lote.dataFinalizacao ?? '') : null,
              ),
          ],
        ),
        FichaCard(
          key: const Key('card_consumo_proprio'),
          titulo: 'Frangos para consumo próprio',
          icone: Icons.restaurant_outlined,
          acao: podeRegistrar
              ? TextButton.icon(
                  key: const Key('ficha_nova_retirada'),
                  onPressed: _novaRetirada,
                  icon: const Icon(Icons.add),
                  label: const Text('Registrar'),
                )
              : null,
          children: [
            Text(
              retiradas.isEmpty
                  ? 'Nenhuma ave retirada. As retiradas reduzem as aves vivas, mas não contam como mortalidade.'
                  : 'Total: ${NumberUtils.formatInt(retiradas.fold<int>(0, (s, r) => s + r.quantidade))} aves. '
                      'Reduzem as aves vivas, mas não contam como mortalidade.',
              key: const Key('consumo_proprio_total'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            for (final r in retiradas)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${dataIsoParaBr(r.data)} · ${NumberUtils.formatInt(r.quantidade)} '
                    '${NumberUtils.pluralizar(r.quantidade, 'ave', 'aves')}'),
                subtitle: r.observacao == null ? null : Text(r.observacao!),
                trailing: podeRegistrar
                    ? IconButton(
                        tooltip: 'Excluir a retirada',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => ref.read(retiradasRepoProvider).excluir(r.id),
                      )
                    : null,
              ),
          ],
        ),
        ref.watch(balancoRacaoProvider(widget.loteId)).when(
              data: (b) => BalancoRacaoCard(
                balanco: b,
                onEditarRacaoFinal: podeGerir ? () => _editarRacaoFinal(b.dataInicioRacaoFinal) : null,
              ),
              loading: () => const FichaCard(
                  titulo: 'Balanço de ração', icone: Icons.balance_outlined, children: [LinearProgressIndicator()]),
              error: (_, _) => FichaCard(titulo: 'Balanço de ração', icone: Icons.balance_outlined, children: [
                _semRede('O balanço vem do servidor. Sem conexão agora.',
                    () => ref.invalidate(balancoRacaoProvider(widget.loteId))),
              ]),
            ),
        ref.watch(planoPesagemProvider(widget.loteId)).when(
              data: (p) => FichaCard(
                key: const Key('card_plano_pesagem'),
                titulo: 'Pesagem programada × realizada',
                icone: Icons.monitor_weight_outlined,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        'Perfil ${p.perfil == 'leve' ? 'leve' : 'pesado'}'
                        '${p.perfilFonte == 'derivado' ? ' (pela data prevista de abate)' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (podeGerir)
                      PopupMenuButton<String>(
                        key: const Key('ficha_perfil_pesagem'),
                        tooltip: 'Trocar o perfil de pesagem',
                        onSelected: (v) => _trocarPerfil(v == 'auto' ? null : v),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'leve', child: Text('Leve (7, 14, 21, 23, 25, 27, 28, 29 dias)')),
                          PopupMenuItem(value: 'pesado', child: Text('Pesado (7, 14, 21, 28, 35, 42, 49, 56 dias)')),
                          PopupMenuItem(value: 'auto', child: Text('Pela data prevista de abate')),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Icon(Icons.tune),
                        ),
                      ),
                  ]),
                  const SizedBox(height: GranjexEspaco.sm),
                  PlanoPesagemTable(plano: p),
                ],
              ),
              loading: () => const FichaCard(
                  titulo: 'Pesagem programada × realizada',
                  icone: Icons.monitor_weight_outlined,
                  children: [LinearProgressIndicator()]),
              error: (_, _) => FichaCard(
                  titulo: 'Pesagem programada × realizada',
                  icone: Icons.monitor_weight_outlined,
                  children: [
                    _semRede('O planejado × realizado vem do servidor. Sem conexão agora.',
                        () => ref.invalidate(planoPesagemProvider(widget.loteId))),
                  ]),
            ),
        // Página 3 (Onda B2).
        if (lote != null && alojamento != null) ...[
          AguaGradeCard(loteId: widget.loteId, alojamento: alojamento),
          CloroPhCard(galpaoId: lote.galpaoId),
          ProdutosQuimicosCard(loteId: widget.loteId, podeRegistrar: podeRegistrar, alojamento: alojamento),
          MedicamentosFichaCard(loteId: widget.loteId, podeRegistrar: podeRegistrar, hoje: widget.hoje),
          IntervaloLotesCard(loteId: widget.loteId),
          ObservacoesParceiroCard(
            loteId: widget.loteId,
            texto: lote.observacoesParceiro,
            podeEditar: podeGerir,
            onSalvo: () =>
                ref.read(loteDetailProvider(widget.loteId).notifier).fetchIndicadores(forceRefresh: true),
          ),
        ],
        // Página 4 (Onda C1): avaliação técnica, orientações e fechamento.
        if (lote != null) ...[
          MatrizVisitasCard(loteId: widget.loteId, podeRegistrar: podeVisita, loteAtivo: lote.status == 'ativo'),
          OrientacoesCard(
            loteId: widget.loteId,
            podeOrientar: podeVisita,
            podeDarCiencia: papel == 'proprietario' || papel == 'editor',
            loteAtivo: lote.status == 'ativo',
          ),
          FechamentoFichaCard(loteId: widget.loteId, papel: papel),
        ],
      ],
    );
  }
}

/// Diálogo de retirada para consumo próprio.
class _RetiradaDialog extends StatefulWidget {
  const _RetiradaDialog();

  @override
  State<_RetiradaDialog> createState() => _RetiradaDialogState();
}

class _RetiradaDialogState extends State<_RetiradaDialog> {
  final _qtd = TextEditingController();
  final _obs = TextEditingController();
  DateTime _data = DateTime.now();
  String? _erro;

  @override
  void dispose() {
    _qtd.dispose();
    _obs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Frangos para consumo próprio'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () async {
            final d = await showDatePicker(
                context: context, initialDate: _data, firstDate: DateTime(2020), lastDate: DateTime.now());
            if (d != null) setState(() => _data = d);
          },
          icon: const Icon(Icons.event),
          label: Text('Data: ${dataBr(_data)}'),
        ),
        const SizedBox(height: GranjexEspaco.md),
        TextField(
          key: const Key('retirada_quantidade'),
          controller: _qtd,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Quantidade de aves', errorText: _erro),
        ),
        const SizedBox(height: GranjexEspaco.md),
        TextField(
          key: const Key('retirada_observacao'),
          controller: _obs,
          decoration: const InputDecoration(labelText: 'Observação (opcional)'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('retirada_salvar'),
          onPressed: () {
            final q = int.tryParse(_qtd.text.trim());
            if (q == null || q <= 0) {
              setState(() => _erro = 'Informe um número inteiro maior que zero.');
              return;
            }
            Navigator.pop(context, (data: _data, quantidade: q, obs: _obs.text.trim().isEmpty ? null : _obs.text.trim()));
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
