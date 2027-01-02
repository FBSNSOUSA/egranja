import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/area_segura.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../data/operacional_api.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Categorias do caixa (valor do servidor, rótulo pt-BR).
const Map<String, String> kCategoriasCaixa = {
  'mao_de_obra': 'Mão de obra',
  'energia': 'Energia',
  'aquecimento': 'Aquecimento',
  'cama': 'Cama',
  'manutencao': 'Manutenção',
  'depreciacao': 'Depreciação',
  'agua': 'Água',
  'venda_cama_esterco': 'Venda de cama ou esterco',
  'insumos': 'Insumos',
  'outros': 'Outros',
};

/// Soma dos percentuais do rateio (precisa fechar 100).
double somaRateio(Iterable<double> percentuais) => percentuais.fold(0.0, (a, b) => a + b);

/// Caixa geral da propriedade (L1): lançamentos do mês, resumo por categoria e
/// rateio da despesa entre os lotes (gera o custo do lote sem duplicar).
class CaixaScreen extends StatelessWidget {
  const CaixaScreen({super.key, this.granjaId});

  final String? granjaId;

  @override
  Widget build(BuildContext context) {
    return ComGranjaSelecionada(
      granjaId: granjaId,
      icone: Icons.account_balance_wallet_outlined,
      nivel: NivelEscrita.escrita,
      builder: (context, id) => CaixaConteudo(key: ValueKey(id), granjaId: id),
    );
  }
}

class CaixaConteudo extends ConsumerStatefulWidget {
  const CaixaConteudo({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<CaixaConteudo> createState() => _CaixaState();
}

class _CaixaState extends ConsumerState<CaixaConteudo> {
  late DateTime _mes = DateTime(DateTime.now().year, DateTime.now().month);

  String get _mesIso => DateFormat('yyyy-MM').format(_mes);

  void _recarregar() {
    final q = (granjaId: widget.granjaId, mes: _mesIso);
    ref.invalidate(caixaListaProvider(q));
    ref.invalidate(caixaResumoProvider(q));
  }

  Future<void> _novo() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => NovoLancamentoScreen(granjaId: widget.granjaId)),
    );
    if (ok == true) _recarregar();
  }

  Future<void> _excluir(Map<String, dynamic> l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir lançamento?'),
        content: const Text('O rateio e os custos gerados nos lotes também saem.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Manter')),
          FilledButton(key: const Key('caixa_confirmar_exclusao'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(operacionalApiProvider).excluirCaixa('${l['id']}');
      _recarregar();
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = (granjaId: widget.granjaId, mes: _mesIso);
    final lista = ref.watch(caixaListaProvider(q));
    final resumo = ref.watch(caixaResumoProvider(q));
    return Stack(children: [
      Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            IconButton(
              key: const Key('caixa_mes_anterior'),
              tooltip: 'Mês anterior',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.chevron_left),
              onPressed: () => setState(() => _mes = DateTime(_mes.year, _mes.month - 1)),
            ),
            Expanded(
              child: Text(
                toBeginningOfSentenceCase(DateFormat("MMMM 'de' yyyy", 'pt_BR').format(_mes)),
                key: const Key('caixa_mes'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              key: const Key('caixa_mes_seguinte'),
              tooltip: 'Próximo mês',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.chevron_right),
              onPressed: () => setState(() => _mes = DateTime(_mes.year, _mes.month + 1)),
            ),
          ]),
        ),
        Expanded(
          child: lista.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => AppErrorWidget(message: mensagemErro(e), onRetry: _recarregar),
            data: (itens) => RefreshIndicator(
              onRefresh: () async => _recarregar(),
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 96), children: [
                resumo.maybeWhen(data: (r) => _ResumoMes(r: r), orElse: () => const SizedBox.shrink()),
                if (itens.isEmpty)
                  const EmptyState(icon: Icons.receipt_long_outlined, titulo: 'Sem lançamentos', descricao: 'Nenhum lançamento neste mês.'),
                for (final l in itens)
                  Card(
                    key: Key('caixa_${l['id']}'),
                    child: ListTile(
                      minTileHeight: 56,
                      leading: Icon(l['tipo'] == 'receita' ? Icons.arrow_circle_up : Icons.arrow_circle_down,
                          color: l['tipo'] == 'receita' ? AppColors.success : AppColors.danger),
                      title: Text('${kCategoriasCaixa[l['categoria']] ?? l['categoria']} - ${fmtMoeda(numDe(l['valor']))}'),
                      subtitle: Text([
                        fmtData(l['data']),
                        if (l['descricao'] != null) '${l['descricao']}',
                        if (((l['rateio'] as List?) ?? const []).isNotEmpty) 'rateado em ${(l['rateio'] as List).length} ${(l['rateio'] as List).length == 1 ? 'lote' : 'lotes'}',
                        if (l['midia_id'] != null) 'com comprovante',
                      ].join(' - ')),
                      trailing: IconButton(
                        key: Key('caixa_excluir_${l['id']}'),
                        tooltip: 'Excluir lançamento',
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: ModoLeitura.of(context) ? null : () => _excluir(l),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
      FabPosicionado(
            child: FloatingActionButton.extended(
          key: const Key('caixa_novo'),
          onPressed: ModoLeitura.of(context) ? null : _novo,
          icon: const Icon(Icons.add),
          label: const Text('Lançamento'),
        ),
      ),
    ]);
  }
}

class _ResumoMes extends StatelessWidget {
  const _ResumoMes({required this.r});

  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final cat = ((r['despesas_por_categoria'] as Map?) ?? const {}).cast<String, dynamic>();
    final entradas = cat.entries.where((e) => numDe(e.value) > 0).toList();
    final saldo = numDe(r['saldo']);
    return SecaoCard(
      titulo: 'Resumo do mês',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Receitas: ${fmtMoeda(numDe(r['receitas']))}', key: const Key('caixa_receitas')),
        Text('Despesas: ${fmtMoeda(numDe(r['despesas']))}', key: const Key('caixa_despesas')),
        Text('Saldo: ${fmtMoeda(saldo)}',
            key: const Key('caixa_saldo'), style: TextStyle(fontWeight: FontWeight.bold, color: saldo >= 0 ? AppColors.success : AppColors.danger)),
        Text('Rateado em lotes: ${fmtMoeda(numDe(r['despesas_rateadas_em_lotes']))}. Sem rateio: ${fmtMoeda(numDe(r['despesas_sem_rateio']))}.'),
        if (entradas.isNotEmpty) ...[
          const SizedBox(height: 12),
          Semantics(
            label: 'Gráfico de despesas por categoria',
            child: SizedBox(
              height: 160,
              child: BarChart(BarChartData(
                alignment: BarChartAlignment.spaceAround,
                borderData: FlBorderData(show: false),
                gridData: const FlGridData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: const AxisTitles(),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (v, _) {
                        final nome = kCategoriasCaixa[entradas[v.toInt()].key] ?? entradas[v.toInt()].key;
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(nome.length > 8 ? '${nome.substring(0, 7)}.' : nome, style: const TextStyle(fontSize: 10)),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < entradas.length; i++)
                    BarChartGroupData(x: i, barRods: [BarChartRodData(toY: numDe(entradas[i].value), color: AppColors.primary, width: 18)]),
                ],
              )),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Formulário de lançamento com comprovante e rateio por lote.
class NovoLancamentoScreen extends ConsumerStatefulWidget {
  const NovoLancamentoScreen({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<NovoLancamentoScreen> createState() => _NovoLancamentoState();
}

class _NovoLancamentoState extends ConsumerState<NovoLancamentoScreen> {
  final _form = GlobalKey<FormState>();
  final _valor = TextEditingController();
  final _desc = TextEditingController();
  String _tipo = 'despesa';
  String _categoria = 'energia';
  DateTime _data = DateTime.now();
  XFile? _foto;
  bool _ratear = false;
  final Map<String, TextEditingController> _pct = {};
  bool _salvando = false;

  @override
  void dispose() {
    _valor.dispose();
    _desc.dispose();
    for (final c in _pct.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Lotes ativos da granja (galpões e lotes do aparelho).
  List<({String id, String rotulo})> _lotes() {
    final galpoes = ref.watch(galpoesLocaisProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    final doGranja = {for (final g in galpoes.where((g) => g['granja_id'] == widget.granjaId)) '${g['id']}': '${g['nome']}'};
    final lotes = ref.watch(_lotesLocaisProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    return [
      for (final l in lotes)
        if (doGranja.containsKey('${l['galpao_id']}') && l['status'] == 'ativo')
          (id: '${l['id']}', rotulo: '${doGranja['${l['galpao_id']}']} - alojado em ${fmtData(l['data_alojamento'])}'),
    ];
  }

  void _distribuirIgual(List<({String id, String rotulo})> lotes) {
    final n = lotes.length;
    if (n == 0) return;
    final base = (10000 / n).floor() / 100;
    var resto = 100.0;
    for (var i = 0; i < n; i++) {
      final v = i == n - 1 ? double.parse(resto.toStringAsFixed(2)) : base;
      resto -= v;
      (_pct[lotes[i].id] ??= TextEditingController()).text = NumberUtils.formatInput(v, maxDecimals: 2);
    }
    setState(() {});
  }

  Future<void> _foto_() async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 80);
    if (x != null) setState(() => _foto = x);
  }

  Future<void> _salvar(List<({String id, String rotulo})> lotes) async {
    if (!_form.currentState!.validate()) return;
    final valor = NumberUtils.parseGrouped(_valor.text)!;
    final rateio = <Map<String, dynamic>>[];
    if (_ratear && _tipo == 'despesa') {
      for (final l in lotes) {
        final p = NumberUtils.parseDecimal(_pct[l.id]?.text ?? '') ?? 0;
        if (p > 0) rateio.add({'lote_id': l.id, 'percentual': p});
      }
      final soma = somaRateio(rateio.map((r) => r['percentual'] as double));
      if ((soma - 100).abs() > 0.01) {
        mostrarSnack(context, 'Os percentuais do rateio precisam somar 100% (hoje: ${fmtDec(soma, 2)}%).', erro: true);
        return;
      }
    }
    setState(() => _salvando = true);
    try {
      final api = ref.read(operacionalApiProvider);
      final criado = await api.criarCaixa(widget.granjaId, {
        'tipo': _tipo,
        'categoria': _categoria,
        'valor': valor,
        'data': hojeIso(_data),
        if (_desc.text.trim().isNotEmpty) 'descricao': _desc.text.trim(),
        if (rateio.isNotEmpty) 'rateio': rateio,
      });
      if (_foto != null) {
        try {
          final m = await ref.read(mediaUploadHelperProvider).enviarXFile(_foto!, granjaId: widget.granjaId, contexto: MidiaContexto.granja);
          await api.anexarCaixa('${criado['id']}', m.id);
        } catch (_) {
          if (mounted) mostrarSnack(context, 'Lançamento salvo, mas o comprovante não foi enviado.', erro: true);
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lotes = _lotes();
    return Scaffold(
      appBar: AppBar(title: const Text('Novo lançamento')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          SegmentedButton<String>(
            key: const Key('caixa_tipo'),
            segments: const [
              ButtonSegment(value: 'despesa', label: Text('Despesa'), icon: Icon(Icons.arrow_circle_down)),
              ButtonSegment(value: 'receita', label: Text('Receita'), icon: Icon(Icons.arrow_circle_up)),
            ],
            selected: {_tipo},
            onSelectionChanged: (s) => setState(() => _tipo = s.first),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const Key('caixa_categoria'),
            initialValue: _categoria,
            decoration: const InputDecoration(labelText: 'Categoria'),
            items: [for (final e in kCategoriasCaixa.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _categoria = v ?? 'outros'),
          ),
          const SizedBox(height: 12),
          FormFieldWidget(
            key: const Key('caixa_valor'),
            label: 'Valor',
            suffix: 'R\$',
            controller: _valor,
            required: true,
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.money(),
            validator: (t) {
              final v = NumberUtils.parseGrouped(t);
              return v == null || v <= 0 ? 'Informe um valor maior que zero' : null;
            },
          ),
          const SizedBox(height: 12),
          DatePickerField(key: const Key('caixa_data'), label: 'Data', value: _data, onChange: (d) => setState(() => _data = d)),
          const SizedBox(height: 12),
          FormFieldWidget(key: const Key('caixa_descricao'), label: 'Descrição', controller: _desc),
          const SizedBox(height: 12),
          OpBotao(
            key: const Key('caixa_foto'),
            rotulo: _foto == null ? 'Foto do comprovante' : 'Comprovante anexado (trocar)',
            icone: Icons.photo_camera_outlined,
            secundario: true,
            onPressed: _foto_,
          ),
          if (_tipo == 'despesa') ...[
            SwitchListTile(
              key: const Key('caixa_ratear'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Ratear entre lotes'),
              subtitle: const Text('Vira custo dos lotes escolhidos, sem duplicar o valor.'),
              value: _ratear,
              onChanged: (v) {
                setState(() => _ratear = v);
                if (v) _distribuirIgual(lotes);
              },
            ),
            if (_ratear) ...[
              if (lotes.isEmpty) const Text('Nenhum lote ativo nesta granja para ratear.'),
              for (final l in lotes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FormFieldWidget(
                    key: Key('rateio_${l.id}'),
                    label: l.rotulo,
                    suffix: '%',
                    controller: _pct[l.id] ??= TextEditingController(),
                    keyboardType: NumericInput.decimalKeyboard,
                    inputFormatters: NumericInput.decimal(decimalDigits: 2),
                  ),
                ),
              if (lotes.isNotEmpty)
                OpBotao(
                  key: const Key('rateio_igual'),
                  rotulo: 'Dividir igualmente',
                  icone: Icons.balance,
                  secundario: true,
                  onPressed: () => _distribuirIgual(lotes),
                ),
            ],
          ],
          const SizedBox(height: 16),
          OpBotao(key: const Key('caixa_salvar'), rotulo: 'Salvar lançamento', icone: Icons.save_outlined, carregando: _salvando, onPressed: () => _salvar(lotes)),
        ]),
      ),
    );
  }
}

final _lotesLocaisProvider = StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  return ref.watch(syncedRecordsProvider).watch(SyncEntity.lote);
});
