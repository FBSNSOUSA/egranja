import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';
import 'package:egranja_flutter/features/operacional/domain/regras_operacionais.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/op_widgets.dart' show SemaforoChip;
import 'package:egranja_flutter/features/sanidade/domain/entities/medicamento.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/medicamentos_provider.dart';
import '../providers/ficha_b2_provider.dart';
import 'ficha_widgets.dart';
import 'registro_form_layout.dart';

/// Cards da página 3 da ficha do lote (Onda B2) na aba "Ficha": água
/// (grade dia 1..56), cloro e pH, produtos químicos, medicamentos
/// terapêuticos, intervalo entre lotes e observações do parceiro.

String _m3(double? v) => v == null ? '' : NumberUtils.formatDecimal(v, 3);

// ── Água (D118) ──────────────────────────────────────────────────────────

/// "Avaliação do consumo de água": dia 1 a 56 com a leitura do hidrômetro e
/// o consumo do dia (m³), montada com os registros do aparelho.
class AguaGradeCard extends ConsumerWidget {
  const AguaGradeCard({super.key, required this.loteId, required this.alojamento});

  final String loteId;
  final DateTime alojamento;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registros = ref.watch(registrosAguaProvider(loteId)).valueOrNull ?? const <Map<String, dynamic>>[];
    final grade = gradeAgua(alojamento, registros);
    final total = grade.fold<double>(0, (s, l) => s + (l.consumoM3 ?? 0));
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall;
    final negrito = estilo?.copyWith(fontWeight: FontWeight.w700);

    Widget celula(String t, {TextStyle? s, Color? fundo, double w = 64}) => Container(
          width: w,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: fundo, border: Border.all(color: AppColors.divider, width: 0.5)),
          child: Text(t, style: s ?? estilo),
        );

    return FichaCard(
      key: const Key('card_agua_grade'),
      titulo: 'Consumo de água (hidrômetro)',
      icone: Icons.speed_outlined,
      children: [
        Text(
          registros.isEmpty
              ? 'Nenhuma leitura registrada. Registre pela aba Água ou pelo botão de ações rápidas.'
              : 'Total do lote: ${_m3(total)} m³. O consumo do dia é a diferença para a leitura anterior.',
          key: const Key('agua_grade_total'),
          style: estilo,
        ),
        const SizedBox(height: GranjexEspaco.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              celula('Dia', s: negrito, w: 96, fundo: AppColors.gray100),
              for (final l in grade) celula('${l.dia}', s: negrito, fundo: AppColors.gray100),
            ]),
            Row(children: [
              celula('Leitura m³', s: negrito, w: 96),
              for (final l in grade) celula(_m3(l.leituraM3)),
            ]),
            Row(children: [
              celula('Consumo m³', s: negrito, w: 96),
              for (final l in grade) celula(_m3(l.consumoM3), s: negrito),
            ]),
          ]),
        ),
      ],
    );
  }
}

// ── Cloro e pH (D120) ────────────────────────────────────────────────────

class CloroPhCard extends ConsumerWidget {
  const CloroPhCard({super.key, required this.galpaoId});

  final String galpaoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final medicoes = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.medicaoCloro, parentId: galpaoId, campoData: 'medido_em')))
            .valueOrNull ??
        const <Map<String, dynamic>>[];
    final r = ref.watch(resumoAguaProvider(galpaoId)).valueOrNull;
    double f(String k, double padrao) => (r?[k] as num?)?.toDouble() ?? padrao;
    final cMin = f('faixa_min_ppm', kCloroMinPadraoPpm), cMax = f('faixa_max_ppm', kCloroMaxPadraoPpm);
    final pMin = f('faixa_min_ph', kPhMinPadrao), pMax = f('faixa_max_ph', kPhMaxPadrao);
    final theme = Theme.of(context);
    return FichaCard(
      key: const Key('card_cloro_ph'),
      titulo: 'Cloro e pH da água',
      icone: Icons.science_outlined,
      children: [
        Text('Faixa: cloro ${NumberUtils.formatDecimal(cMin, 1)} a ${NumberUtils.formatDecimal(cMax, 1)} ppm · '
            'pH ${NumberUtils.formatDecimal(pMin, 1)} a ${NumberUtils.formatDecimal(pMax, 1)} (a validar).',
            style: theme.textTheme.bodySmall),
        if (medicoes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: GranjexEspaco.sm),
            child: Text('Nenhuma medição no galpão. Registre em Operação › Água.', style: theme.textTheme.bodySmall),
          ),
        for (final m in medicoes.take(6))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${dataIsoParaBr((m['medido_em'] ?? '').toString())} · '
                '${NumberUtils.formatDecimal((m['ppm'] as num).toDouble(), 2)} ppm'
                '${m['ph'] != null ? ' · pH ${NumberUtils.formatDecimal((m['ph'] as num).toDouble(), 1)}' : ''}'),
            subtitle: m['acao_corretiva'] == null ? null : Text('Ação: ${m['acao_corretiva']}'),
            trailing: SemaforoChip(
              semaforo: _pior(
                semaforoCloro((m['ppm'] as num).toDouble(), min: cMin, max: cMax),
                m['ph'] == null ? 'verde' : semaforoPh((m['ph'] as num).toDouble(), min: pMin, max: pMax),
              ),
            ),
          ),
      ],
    );
  }

  static String _pior(String a, String b) {
    const ordem = ['verde', 'amarelo', 'vermelho'];
    return ordem.indexOf(a) >= ordem.indexOf(b) ? a : b;
  }
}

// ── Produtos químicos (D122) ─────────────────────────────────────────────

const kFinalidadesQuimico = {
  'desinfeccao': 'Desinfecção',
  'limpeza': 'Limpeza',
  'tratamento_agua': 'Tratamento da água',
  'controle_pragas': 'Controle de pragas',
  'cama': 'Tratamento da cama',
  'outro': 'Outro',
};

const kUnidadesQuimico = ['L', 'mL', 'kg', 'g', 'un'];

class ProdutosQuimicosCard extends ConsumerWidget {
  const ProdutosQuimicosCard({super.key, required this.loteId, required this.podeRegistrar, required this.alojamento});

  final String loteId;
  final bool podeRegistrar;
  final DateTime alojamento;

  Future<void> _novo(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ProdutoQuimicoDialog(alojamento: alojamento),
    );
    if (r == null) return;
    try {
      await ref.read(fichaB2RepoProvider).registrarProdutoQuimico(
            loteId: loteId,
            data: r['data'] as String,
            produto: r['produto'] as String,
            finalidade: r['finalidade'] as String,
            quantidade: r['quantidade'] as double?,
            unidade: r['unidade'] as String?,
            partida: r['partida'] as String?,
            diluicao: r['diluicao'] as String?,
            responsavel: r['responsavel'] as String?,
          );
      if (context.mounted) mostrarSucessoRegistro(context, 'Produto salvo no aparelho. O envio ao servidor é automático.');
    } catch (_) {
      if (context.mounted) mostrarErroRegistro(context, 'Não foi possível salvar o produto.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final produtos = ref.watch(produtosQuimicosProvider(loteId)).valueOrNull ?? const <Map<String, dynamic>>[];
    final theme = Theme.of(context);
    return FichaCard(
      key: const Key('card_produtos_quimicos'),
      titulo: 'Produtos químicos',
      icone: Icons.sanitizer_outlined,
      acao: podeRegistrar
          ? TextButton.icon(
              key: const Key('ficha_novo_quimico'),
              onPressed: () => _novo(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Registrar'),
            )
          : null,
      children: [
        if (produtos.isEmpty)
          Text('Nenhum produto registrado (desinfetantes, tratamento da água, cama).', style: theme.textTheme.bodySmall),
        for (final p in produtos)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${p['produto']} · ${kFinalidadesQuimico[p['finalidade']] ?? p['finalidade'] ?? ''}'),
            subtitle: Text([
              dataIsoParaBr((p['data'] ?? '').toString()),
              if (p['quantidade'] != null)
                '${NumberUtils.formatDecimal((p['quantidade'] as num).toDouble(), 2)} ${p['unidade'] ?? ''}'.trim(),
              if (p['diluicao'] != null) 'diluição ${p['diluicao']}',
              if (p['partida'] != null) 'partida ${p['partida']}',
              if (p['responsavel'] != null) p['responsavel'],
            ].join(' · ')),
            trailing: podeRegistrar
                ? IconButton(
                    tooltip: 'Excluir o produto',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => ref.read(fichaB2RepoProvider).excluir(SyncEntity.produtoQuimico, p['id'] as String),
                  )
                : null,
          ),
      ],
    );
  }
}

class _ProdutoQuimicoDialog extends StatefulWidget {
  const _ProdutoQuimicoDialog({required this.alojamento});

  final DateTime alojamento;

  @override
  State<_ProdutoQuimicoDialog> createState() => _ProdutoQuimicoDialogState();
}

class _ProdutoQuimicoDialogState extends State<_ProdutoQuimicoDialog> {
  final _produto = TextEditingController();
  final _qtd = TextEditingController();
  final _partida = TextEditingController();
  final _diluicao = TextEditingController();
  final _resp = TextEditingController();
  DateTime _data = DateTime.now();
  String _finalidade = 'desinfeccao';
  String _unidade = 'L';
  String? _erro;

  @override
  void dispose() {
    for (final c in [_produto, _qtd, _partida, _diluicao, _resp]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const espaco = SizedBox(height: GranjexEspaco.md);
    return AlertDialog(
      // Margem menor no celular e largura fixa (limitada pela tela): sem isso
      // o diálogo encolhe e corta "Quantidade" e "Unidade".
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: const Text('Produto químico'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _data,
                firstDate: widget.alojamento.subtract(const Duration(days: 30)),
                lastDate: DateTime.now(),
              );
              if (d != null) setState(() => _data = d);
            },
            icon: const Icon(Icons.event),
            label: Text('Data: ${dataBr(_data)}'),
          ),
          espaco,
          TextField(
            key: const Key('quimico_produto'),
            controller: _produto,
            decoration: InputDecoration(labelText: 'Produto', errorText: _erro),
          ),
          espaco,
          DropdownButtonFormField<String>(
            key: const Key('quimico_finalidade'),
            initialValue: _finalidade,
            decoration: const InputDecoration(labelText: 'Finalidade'),
            items: [
              for (final e in kFinalidadesQuimico.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _finalidade = v ?? _finalidade),
          ),
          espaco,
          Row(children: [
            Expanded(
              flex: 3,
              child: TextField(
                key: const Key('quimico_quantidade'),
                controller: _qtd,
                keyboardType: NumericInput.decimalKeyboard,
                inputFormatters: NumericInput.grouped(decimalDigits: 3),
                decoration: const InputDecoration(labelText: 'Quantidade'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                initialValue: _unidade,
                decoration: const InputDecoration(labelText: 'Unidade'),
                items: [for (final u in kUnidadesQuimico) DropdownMenuItem(value: u, child: Text(u))],
                onChanged: (v) => setState(() => _unidade = v ?? _unidade),
              ),
            ),
          ]),
          espaco,
          TextField(
              key: const Key('quimico_diluicao'),
              controller: _diluicao,
              decoration: const InputDecoration(labelText: 'Diluição (ex.: 1:200)')),
          espaco,
          TextField(controller: _partida, decoration: const InputDecoration(labelText: 'Partida')),
          espaco,
          TextField(controller: _resp, decoration: const InputDecoration(labelText: 'Responsável')),
        ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('quimico_salvar'),
          onPressed: () {
            if (_produto.text.trim().isEmpty) {
              setState(() => _erro = 'Informe o produto');
              return;
            }
            final q = NumberUtils.parseGrouped(_qtd.text);
            Navigator.pop(context, {
              'data': dataIso(_data),
              'produto': _produto.text.trim(),
              'finalidade': _finalidade,
              'quantidade': q,
              'unidade': q == null ? null : _unidade,
              'partida': _partida.text,
              'diluicao': _diluicao.text,
              'responsavel': _resp.text,
            });
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

// ── Medicamentos terapêuticos (D121) ─────────────────────────────────────

class MedicamentosFichaCard extends ConsumerWidget {
  const MedicamentosFichaCard({super.key, required this.loteId, required this.podeRegistrar, this.hoje});

  final String loteId;
  final bool podeRegistrar;
  final DateTime? hoje;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meds = ref.watch(medicamentosProvider(loteId)).medicamentos;
    final theme = Theme.of(context);
    final agora = hoje ?? DateTime.now();
    String br(DateTime d) => dataBr(d);
    return FichaCard(
      key: const Key('card_medicamentos_ficha'),
      titulo: 'Medicamentos terapêuticos',
      icone: Icons.medication_outlined,
      acao: podeRegistrar
          ? TextButton.icon(
              key: const Key('ficha_novo_medicamento'),
              onPressed: () => context.pushNamed(RouteNames.novoMedicamento, queryParameters: {'loteId': loteId}),
              icon: const Icon(Icons.add),
              label: const Text('Registrar'),
            )
          : null,
      children: [
        if (meds.isEmpty) Text('Nenhum medicamento registrado.', style: theme.textTheme.bodySmall),
        for (final Medicamento m in meds)
          ListTile(
            key: Key('ficha_med_${m.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text([m.medicamento, ?m.quantidadeTexto].join(' · ')),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text([
                '${dataIsoParaBr(m.dataInicio)} a ${m.dataFim == null ? 'em andamento' : dataIsoParaBr(m.dataFim)}',
                if (m.partida != null) 'partida ${m.partida}',
                if (m.veterinarioTexto != null) m.veterinarioTexto!,
              ].join(' · ')),
              if (m.temCarencia)
                Text(
                  m.liberacaoEm == null
                      ? 'Carência de ${m.periodoCarenciaDias} dias: libera ao fim do tratamento.'
                      : 'Liberação da carência: ${br(m.liberacaoEm!)}',
                  style: TextStyle(
                      color: m.emCarenciaEm(agora) ? AppColors.danger : AppColors.textSecondary,
                      fontWeight: m.emCarenciaEm(agora) ? FontWeight.w600 : null),
                ),
              if (m.validadeVencida)
                const Text('Validade vencida antes do último dia de uso.',
                    style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w600)),
            ]),
          ),
      ],
    );
  }
}

// ── Intervalo entre lotes (D125) ─────────────────────────────────────────

class IntervaloLotesCard extends ConsumerWidget {
  const IntervaloLotesCard({super.key, required this.loteId});

  final String loteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ref.watch(intervaloLotesProvider(loteId)).when(
          data: (i) {
            Widget linha(String rotulo, String? data, {String? obs}) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(data == null ? Icons.radio_button_unchecked : Icons.check_circle,
                      color: data == null ? AppColors.warning : AppColors.success),
                  title: Text(rotulo, style: theme.textTheme.bodyMedium),
                  subtitle: obs == null ? null : Text(obs),
                  trailing: Text(data == null ? 'Pendente' : dataIsoParaBr(data),
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                );
            return FichaCard(
              key: const Key('card_intervalo'),
              titulo: 'Limpeza e desinfecção no intervalo',
              icone: Icons.cleaning_services_outlined,
              children: [
                Text(
                  i.inicio == null
                      ? 'Sem lote anterior no galpão: considerados os 60 dias antes do alojamento.'
                      : 'Do fim do lote anterior (${dataIsoParaBr(i.inicio)}) ao alojamento (${dataIsoParaBr(i.fim)})'
                          '${i.dias != null ? ': ${i.dias} dias' : ''}.',
                  style: theme.textTheme.bodySmall,
                ),
                linha('Limpeza do galpão', i.limpezaGalpao),
                linha('Desinfecção do galpão', i.desinfeccaoGalpao),
                linha('Desinfecção do silo', i.desinfeccaoSilo),
                linha("Desinfecção da caixa d'água", i.desinfeccaoCaixaAgua,
                    obs: i.caixaAguaFonte == 'higienizacao' ? 'Pela higienização da caixa' : null),
                if (i.produtos.isNotEmpty)
                  Text('Produtos: ${i.produtos.join(', ')}', style: theme.textTheme.bodySmall),
                Text('Registre as etapas em Operação › Ciclo do galpão.', style: theme.textTheme.bodySmall),
              ],
            );
          },
          loading: () => const FichaCard(
              titulo: 'Limpeza e desinfecção no intervalo',
              icone: Icons.cleaning_services_outlined,
              children: [LinearProgressIndicator()]),
          error: (_, _) => FichaCard(
            titulo: 'Limpeza e desinfecção no intervalo',
            icone: Icons.cleaning_services_outlined,
            children: [
              Row(children: [
                Expanded(
                    child: Text('O intervalo vem do servidor. Sem conexão agora.', style: theme.textTheme.bodySmall)),
                TextButton(
                    onPressed: () => ref.invalidate(intervaloLotesProvider(loteId)), child: const Text('Tentar de novo')),
              ]),
            ],
          ),
        );
  }
}

// ── Observações do parceiro (D125) ───────────────────────────────────────

class ObservacoesParceiroCard extends ConsumerWidget {
  const ObservacoesParceiroCard({super.key, required this.loteId, required this.texto, required this.podeEditar, this.onSalvo});

  final String loteId;
  final String? texto;
  final bool podeEditar;
  final VoidCallback? onSalvo;

  Future<void> _editar(BuildContext context, WidgetRef ref) async {
    final c = TextEditingController(text: texto ?? '');
    final novo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Observações do parceiro'),
        content: TextField(
          key: const Key('obs_parceiro_campo'),
          controller: c,
          minLines: 4,
          maxLines: 8,
          maxLength: 4000,
          decoration: const InputDecoration(hintText: 'Anotações do produtor sobre o lote'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
              key: const Key('obs_parceiro_salvar'),
              onPressed: () => Navigator.pop(ctx, c.text),
              child: const Text('Salvar')),
        ],
      ),
    );
    c.dispose();
    if (novo == null) return;
    try {
      await ref.read(fichaB2ApiProvider).salvarObservacoes(loteId, novo);
      onSalvo?.call();
      if (context.mounted) mostrarSucessoRegistro(context, 'Observações salvas.');
    } catch (_) {
      if (context.mounted) mostrarErroRegistro(context, 'Não foi possível salvar. As observações precisam de conexão.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = (texto ?? '').trim();
    return FichaCard(
      key: const Key('card_obs_parceiro'),
      titulo: 'Observações do parceiro',
      icone: Icons.edit_note_outlined,
      acao: podeEditar
          ? IconButton(
              key: const Key('obs_parceiro_editar'),
              tooltip: 'Editar as observações',
              onPressed: () => _editar(context, ref),
              icon: const Icon(Icons.edit_outlined),
            )
          : null,
      children: [
        Text(t.isEmpty ? 'Sem observações.' : t, key: const Key('obs_parceiro_texto')),
      ],
    );
  }
}
