import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';

import '../../domain/regras_operacionais.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Cloro e higienização da caixa d'água (L5), com semáforo. Registra no
/// aparelho e sincroniza depois.
class AguaScreen extends StatelessWidget {
  const AguaScreen({super.key, this.galpaoId});

  final String? galpaoId;

  @override
  Widget build(BuildContext context) {
    return ComGalpaoSelecionado(
      galpaoId: galpaoId,
      icone: Icons.water_drop_outlined,
      nivel: NivelEscrita.registro,
      builder: (context, id, granjaId) => AguaConteudo(key: ValueKey(id), galpaoId: id),
    );
  }
}

class AguaConteudo extends ConsumerStatefulWidget {
  const AguaConteudo({super.key, required this.galpaoId});

  final String galpaoId;

  @override
  ConsumerState<AguaConteudo> createState() => _AguaConteudoState();
}

class _AguaConteudoState extends ConsumerState<AguaConteudo> {
  final _form = GlobalKey<FormState>();
  final _ppm = TextEditingController();
  final _obs = TextEditingController();
  final _ph = TextEditingController();
  final _acao = TextEditingController();
  String _ponto = 'caixa';
  double? _ppmPrevia;
  double? _phPrevia;
  bool _salvando = false;

  @override
  void dispose() {
    _ppm.dispose();
    _obs.dispose();
    _ph.dispose();
    _acao.dispose();
    super.dispose();
  }

  ({double min, double max}) _faixa(AsyncValue<Map<String, dynamic>> resumo) {
    final r = resumo.valueOrNull;
    return (
      min: r == null ? kCloroMinPadraoPpm : numDe(r['faixa_min_ppm']),
      max: r == null ? kCloroMaxPadraoPpm : numDe(r['faixa_max_ppm']),
    );
  }

  /// Faixa de pH da granja (D120); sem o resumo, o padrão a validar.
  ({double min, double max}) _faixaPh(AsyncValue<Map<String, dynamic>> resumo) {
    final r = resumo.valueOrNull;
    final min = r?['faixa_min_ph'] as num?;
    final max = r?['faixa_max_ph'] as num?;
    return (min: min?.toDouble() ?? kPhMinPadrao, max: max?.toDouble() ?? kPhMaxPadrao);
  }

  Future<void> _registrar() async {
    if (!_form.currentState!.validate()) return;
    final ppm = NumberUtils.parseDecimal(_ppm.text)!;
    final ph = NumberUtils.parseDecimal(_ph.text);
    setState(() => _salvando = true);
    try {
      final repo = ref.read(syncedRecordsProvider);
      final id = repo.newId();
      final agora = nowIsoUtc();
      final obs = _obs.text.trim().isEmpty ? null : _obs.text.trim();
      final acao = _acao.text.trim().isEmpty ? null : _acao.text.trim();
      final dados = {
        'galpao_id': widget.galpaoId,
        'ponto': _ponto,
        'ppm': ppm,
        'medido_em': agora,
        'origem': 'manual',
        'observacao': obs,
        'ph': ?ph,
        'acao_corretiva': ?acao,
      };
      await repo.save(entity: SyncEntity.medicaoCloro, id: id, record: dados, payload: dados);
      _ppm.clear();
      _obs.clear();
      _ph.clear();
      _acao.clear();
      setState(() {
        _ppmPrevia = null;
        _phPrevia = null;
      });
      if (mounted) mostrarSnack(context, msgSalvoNoAparelho('Medição de cloro salva'));
    } catch (e) {
      if (mounted) mostrarSnack(context, 'Não foi possível salvar: ${mensagemDoErro(e)}', erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _higienizar() async {
    final r = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _HigienizacaoDialog(),
    );
    if (r == null) return;
    final repo = ref.read(syncedRecordsProvider);
    final id = repo.newId();
    final registro = {'galpao_id': widget.galpaoId, ...r};
    await repo.save(entity: SyncEntity.higienizacaoCaixa, id: id, record: registro, payload: registro);
    if (mounted) mostrarSnack(context, msgSalvoNoAparelho('Higienização salva'));
  }

  @override
  Widget build(BuildContext context) {
    final resumo = ref.watch(resumoAguaProvider(widget.galpaoId));
    final faixa = _faixa(resumo);
    final medicoes = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.medicaoCloro, parentId: widget.galpaoId, campoData: 'medido_em')))
            .valueOrNull ??
        const <Map<String, dynamic>>[];
    final higien = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.higienizacaoCaixa, parentId: widget.galpaoId, campoData: 'data')))
            .valueOrNull ??
        const <Map<String, dynamic>>[];
    final r = resumo.valueOrNull;
    final faixaPh = _faixaPh(resumo);
    final foraDaFaixa = (_ppmPrevia != null && semaforoCloro(_ppmPrevia!, min: faixa.min, max: faixa.max) != 'verde') ||
        (_phPrevia != null && semaforoPh(_phPrevia!, min: faixaPh.min, max: faixaPh.max) != 'verde');
    String textoMedicao(Map<String, dynamic> m) =>
        '${fmtDec(numDe(m['ppm']), 2)} ppm${m['ph'] != null ? ' · pH ${fmtDec(numDe(m['ph']), 1)}' : ''}';

    return ListView(padding: const EdgeInsets.all(16), children: [
      const AvisoVeterinario(),
      const SizedBox(height: 12),
      SecaoCard(
        titulo: 'Registrar cloro (ppm)',
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Faixa-alvo: ${fmtDec(faixa.min, 1)} a ${fmtDec(faixa.max, 1)} ppm'
                '${r == null ? ' (padrão, sem conexão)' : ''}'),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              key: const Key('cloro_ponto'),
              segments: const [
                ButtonSegment(value: 'caixa', label: Text('Caixa'), icon: Icon(Icons.water)),
                ButtonSegment(value: 'ponta_linha', label: Text('Ponta de linha'), icon: Icon(Icons.linear_scale)),
              ],
              selected: {_ponto},
              onSelectionChanged: (s) => setState(() => _ponto = s.first),
            ),
            const SizedBox(height: 12),
            FormFieldWidget(
              key: const Key('cloro_ppm'),
              label: 'Cloro medido',
              suffix: 'ppm',
              controller: _ppm,
              required: true,
              keyboardType: NumericInput.decimalKeyboard,
              inputFormatters: NumericInput.decimal(decimalDigits: 2),
              onChanged: (t) => setState(() => _ppmPrevia = NumberUtils.parseDecimal(t)),
              validator: (t) {
                final v = NumberUtils.parseDecimal(t);
                if (v == null) return 'Informe o valor em ppm';
                if (v < 0 || v > 20) return 'Valor entre 0 e 20 ppm';
                return null;
              },
            ),
            const SizedBox(height: 8),
            if (_ppmPrevia != null)
              SemaforoChip(semaforo: semaforoCloro(_ppmPrevia!, min: faixa.min, max: faixa.max)),
            const SizedBox(height: 12),
            FormFieldWidget(
              key: const Key('cloro_ph'),
              label: 'pH da água (opcional)',
              helperText: 'Faixa da granja: ${fmtDec(faixaPh.min, 1)} a ${fmtDec(faixaPh.max, 1)}',
              controller: _ph,
              keyboardType: NumericInput.decimalKeyboard,
              inputFormatters: NumericInput.decimal(decimalDigits: 2),
              onChanged: (t) => setState(() => _phPrevia = NumberUtils.parseDecimal(t)),
              validator: (t) {
                if (t == null || t.trim().isEmpty) return null;
                final v = NumberUtils.parseDecimal(t);
                if (v == null || v < 0 || v > 14) return 'pH entre 0 e 14';
                return null;
              },
            ),
            if (_phPrevia != null) ...[
              const SizedBox(height: 8),
              SemaforoChip(
                  key: const Key('cloro_ph_semaforo'),
                  semaforo: semaforoPh(_phPrevia!, min: faixaPh.min, max: faixaPh.max)),
            ],
            if (foraDaFaixa) ...[
              const SizedBox(height: 12),
              FormFieldWidget(
                key: const Key('cloro_acao_corretiva'),
                label: 'Ação corretiva',
                placeholder: 'Ex.: ajustado o dosador de cloro',
                helperText: 'A medição está fora da faixa. Anote o que foi feito.',
                controller: _acao,
                multiline: true,
                numberOfLines: 2,
              ),
            ],
            const SizedBox(height: 8),
            FormFieldWidget(key: const Key('cloro_obs'), label: 'Observação', controller: _obs, multiline: true, numberOfLines: 2),
            const SizedBox(height: 12),
            OpBotao(key: const Key('cloro_salvar'), rotulo: 'Registrar medição', icone: Icons.save_outlined, carregando: _salvando, onPressed: _registrar),
          ]),
        ),
      ),
      SecaoCard(
        titulo: 'Última medição',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final ponto in const ['caixa', 'ponta_linha'])
            Builder(builder: (_) {
              final m = medicoes.where((e) => e['ponto'] == ponto).firstOrNull;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: 48,
                title: Text(ponto == 'caixa' ? 'Caixa' : 'Ponta de linha'),
                subtitle: Text(m == null ? 'Sem medição' : '${textoMedicao(m)} em ${fmtDataHora(m['medido_em'])}'),
                trailing: SemaforoChip(
                  key: Key('semaforo_$ponto'),
                  semaforo: m == null ? null : semaforoCloro(numDe(m['ppm']), min: faixa.min, max: faixa.max),
                ),
              );
            }),
        ]),
      ),
      if (medicoes.length > 1) SecaoCard(titulo: 'Histórico (ppm)', child: _GraficoCloro(medicoes: medicoes, faixa: faixa)),
      SecaoCard(
        titulo: 'Medições recentes',
        child: medicoes.isEmpty
            ? const Text('Nenhuma medição registrada.')
            : Column(children: [
                for (final m in medicoes.take(15))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    title: Text('${textoMedicao(m)}  -  ${m['ponto'] == 'caixa' ? 'Caixa' : 'Ponta de linha'}'),
                    subtitle: Text(m['acao_corretiva'] == null
                        ? fmtDataHora(m['medido_em'])
                        : '${fmtDataHora(m['medido_em'])}\nAção: ${m['acao_corretiva']}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      SyncBadge(status: m['sync_status'] as String?),
                      const SizedBox(width: 8),
                      SemaforoChip(semaforo: semaforoCloro(numDe(m['ppm']), min: faixa.min, max: faixa.max)),
                    ]),
                  ),
              ]),
      ),
      SecaoCard(
        titulo: "Higienização da caixa d'água",
        acao: OpBotao(key: const Key('higienizacao_nova'), rotulo: 'Registrar', icone: Icons.cleaning_services_outlined, secundario: true, onPressed: _higienizar),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_textoHigienizacao(r, higien)),
          const SizedBox(height: 8),
          for (final h in higien.take(8))
            ListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 48,
              title: Text('${h['produto']}'),
              subtitle: Text('${fmtData(h['data'])}${h['proxima_prevista'] != null ? '  -  próxima: ${fmtData(h['proxima_prevista'])}' : ''}'),
              trailing: SyncBadge(status: h['sync_status'] as String?),
            ),
        ]),
      ),
    ]);
  }

  String _textoHigienizacao(Map<String, dynamic>? r, List<Map<String, dynamic>> higien) {
    final status = r?['higienizacao_status'] as String? ?? (higien.isEmpty ? 'nunca' : null);
    return switch (status) {
      'nunca' => 'Nenhuma higienização registrada.',
      'atrasada' => 'Higienização ATRASADA. Programe a limpeza da caixa.',
      'em_dia' => 'Higienização em dia${r?['dias_para_proxima_limpeza'] != null ? ' (próxima em ${r!['dias_para_proxima_limpeza']} dias)' : ''}.',
      _ => 'Última higienização: ${higien.isEmpty ? '-' : fmtData(higien.first['data'])}.',
    };
  }
}

class _GraficoCloro extends StatelessWidget {
  const _GraficoCloro({required this.medicoes, required this.faixa});

  final List<Map<String, dynamic>> medicoes;
  final ({double min, double max}) faixa;

  @override
  Widget build(BuildContext context) {
    final pontos = medicoes.reversed.take(30).toList();
    final spots = [for (var i = 0; i < pontos.length; i++) FlSpot(i.toDouble(), numDe(pontos[i]['ppm']))];
    final maxY = [faixa.max * 1.5, ...spots.map((s) => s.y)].reduce((a, b) => a > b ? a : b) + 0.5;
    return Semantics(
      label: 'Gráfico do cloro em ppm nas últimas ${pontos.length} medições',
      child: SizedBox(
        height: 180,
        child: LineChart(LineChartData(
          minY: 0,
          maxY: maxY,
          gridData: const FlGridData(show: true),
          titlesData: const FlTitlesData(
            topTitles: AxisTitles(),
            rightTitles: AxisTitles(),
            bottomTitles: AxisTitles(),
          ),
          borderData: FlBorderData(show: false),
          rangeAnnotations: RangeAnnotations(horizontalRangeAnnotations: [
            HorizontalRangeAnnotation(y1: faixa.min, y2: faixa.max, color: AppColors.successLight),
          ]),
          lineBarsData: [
            LineChartBarData(spots: spots, isCurved: false, color: AppColors.tertiary, barWidth: 3, dotData: const FlDotData(show: true)),
          ],
        )),
      ),
    );
  }
}

class _HigienizacaoDialog extends StatefulWidget {
  const _HigienizacaoDialog();

  @override
  State<_HigienizacaoDialog> createState() => _HigienizacaoDialogState();
}

class _HigienizacaoDialogState extends State<_HigienizacaoDialog> {
  final _produto = TextEditingController();
  final _obs = TextEditingController();
  DateTime _data = DateTime.now();
  DateTime? _proxima;
  String? _erro;

  @override
  void dispose() {
    _produto.dispose();
    _obs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text("Higienização da caixa d'água"),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FormFieldWidget(key: const Key('higienizacao_produto'), label: 'Produto utilizado', controller: _produto, required: true, error: _erro),
          const SizedBox(height: 8),
          DatePickerField(key: const Key('higienizacao_data'), label: 'Data', value: _data, maximumDate: DateTime.now(), onChange: (d) => setState(() => _data = d)),
          const SizedBox(height: 8),
          DatePickerField(key: const Key('higienizacao_proxima'), label: 'Próxima prevista', value: _proxima, minimumDate: _data, onChange: (d) => setState(() => _proxima = d)),
          const SizedBox(height: 8),
          FormFieldWidget(key: const Key('higienizacao_obs'), label: 'Observação', controller: _obs, multiline: true, numberOfLines: 2),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('higienizacao_salvar'),
          onPressed: () {
            if (_produto.text.trim().isEmpty) {
              setState(() => _erro = 'Informe o produto');
              return;
            }
            Navigator.pop(context, {
              'data': hojeIso(_data),
              'produto': _produto.text.trim(),
              if (_proxima != null) 'proxima_prevista': hojeIso(_proxima),
              if (_obs.text.trim().isNotEmpty) 'observacao': _obs.text.trim(),
            });
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
