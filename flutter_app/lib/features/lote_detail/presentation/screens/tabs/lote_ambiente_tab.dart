import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';
import '../../providers/ficha_b2_provider.dart';
import '../../utils/permissao_lote.dart';
import '../../widgets/ficha_widgets.dart';
import '../../widgets/lote_contexto_header.dart' show loteParaContexto;
import '../../widgets/registro_form_layout.dart';

/// Aba "Ambiente" (ficha do lote, página 3, D123/D124): mínima e máxima do
/// dia registradas à mão, gráficos de temperatura (sobre a faixa de conforto
/// por idade) e de umidade (referência de 55%) do dia 0 ao 56, completados
/// pelo IoT do galpão quando há sinal, e a grade dia × equipamento das ações
/// sobre o desvio. Tudo do aparelho, exceto o IoT.
class LoteAmbienteTab extends ConsumerStatefulWidget {
  const LoteAmbienteTab({super.key, required this.loteId, this.hoje});

  final String loteId;

  /// Data de hoje (testes).
  final DateTime? hoje;

  @override
  ConsumerState<LoteAmbienteTab> createState() => _LoteAmbienteTabState();
}

class _LoteAmbienteTabState extends ConsumerState<LoteAmbienteTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Future<void> _registrarDia(DateTime alojamento, List<Map<String, dynamic>> registros, {DateTime? data}) async {
    final hoje = widget.hoje ?? DateTime.now();
    final r = await showDialog<_MinMax>(
      context: context,
      builder: (_) => _MinMaxDialog(
        alojamento: alojamento,
        hoje: hoje,
        inicial: data ?? hoje,
        registros: registros,
      ),
    );
    if (r == null || !mounted) return;
    try {
      await ref.read(fichaB2RepoProvider).registrarAmbiencia(
            loteId: widget.loteId,
            data: dataIso(r.data),
            tempMin: r.tempMin,
            tempMax: r.tempMax,
            umidMin: r.umidMin,
            umidMax: r.umidMax,
            idExistente: r.idExistente,
          );
      if (mounted) mostrarSucessoRegistro(context, 'Ambiente do dia salvo no aparelho. O envio ao servidor é automático.');
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível salvar o ambiente do dia.');
    }
  }

  Future<void> _alternar(DateTime data, String equipamento, List<Map<String, dynamic>> acoes, String? motivo) async {
    final iso = dataIso(data);
    final existentes = [
      for (final a in acoes)
        if ((a['data'] ?? '').toString().startsWith(iso) && a['equipamento'] == equipamento) a['id'] as String,
    ];
    try {
      await ref.read(fichaB2RepoProvider).alternarAcao(
            loteId: widget.loteId,
            data: iso,
            equipamento: equipamento,
            existentes: existentes,
            motivo: motivo,
          );
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível marcar a ação.');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final lote = loteParaContexto(ref, widget.loteId);
    final alojamento = DateTime.tryParse(lote?.dataAlojamento ?? '');
    if (lote == null || alojamento == null) return const Center(child: CircularProgressIndicator());

    final registros = ref.watch(registrosAmbienciaProvider(widget.loteId)).valueOrNull ?? const <Map<String, dynamic>>[];
    final acoes = ref.watch(acoesAmbienteProvider(widget.loteId)).valueOrNull ?? const <Map<String, dynamic>>[];
    final iotAsync = ref.watch(iotAmbienteProvider(widget.loteId));
    final iot = iotAsync.valueOrNull ?? const <int, IotDia>{};
    final hoje = widget.hoje ?? DateTime.now();
    final idadeHoje = idadeNaData(alojamento, hoje);
    final dias = montarAmbiente(alojamento, registros, acoes, iot: iot);
    final podeRegistrar = podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro) && lote.status == 'ativo';
    final ultimoDiaGrade = idadeHoje.clamp(0, 56);
    final foraDaFaixa = [
      for (final d in dias)
        if (d.dia <= ultimoDiaGrade && (d.desvio != null || d.desvioUr != null)) d,
    ].reversed.toList();
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.rodapeFab),
      children: [
        FichaCard(
          key: const Key('card_ambiente_hoje'),
          titulo: 'Temperatura e umidade do dia',
          icone: Icons.thermostat_outlined,
          acao: podeRegistrar
              ? TextButton.icon(
                  key: const Key('ambiente_registrar'),
                  onPressed: () => _registrarDia(alojamento, registros),
                  icon: const Icon(Icons.add),
                  label: const Text('Registrar'),
                )
              : null,
          children: [
            _ResumoHoje(dia: idadeHoje >= 0 && idadeHoje < dias.length ? dias[idadeHoje] : null),
            const SizedBox(height: GranjexEspaco.sm),
            Text(
              'Faixa de conforto e umidade de referência: padrão a validar pelo veterinário.'
              '${iotAsync.hasError ? ' Sem conexão: os dados do IoT aparecem quando houver sinal.' : ''}',
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
        FichaCard(
          key: const Key('card_grafico_temperatura'),
          titulo: 'Temperatura (°C) × faixa de conforto',
          icone: Icons.show_chart,
          children: [
            GraficoTemperatura(dias: dias),
            const SizedBox(height: GranjexEspaco.sm),
            const _Legenda(itens: [
              (cor: AppColors.successLight, texto: 'Faixa de conforto'),
              (cor: AppColors.danger, texto: 'Máxima'),
              (cor: AppColors.info, texto: 'Mínima'),
              (cor: AppColors.gray400, texto: 'Ponto cinza: IoT'),
            ]),
          ],
        ),
        FichaCard(
          key: const Key('card_grafico_umidade'),
          titulo: 'Umidade relativa (%)',
          icone: Icons.water_outlined,
          children: [
            GraficoUmidade(dias: dias),
            const SizedBox(height: GranjexEspaco.sm),
            _Legenda(itens: [
              (cor: AppColors.secondary, texto: 'Referência ${kUrReferencia.toStringAsFixed(0)}%'),
              (cor: AppColors.tertiary, texto: 'Máxima'),
              (cor: AppColors.tertiaryLight, texto: 'Mínima'),
            ]),
          ],
        ),
        FichaCard(
          key: const Key('card_desvios'),
          titulo: 'Dias fora da faixa',
          icone: Icons.warning_amber_rounded,
          children: [
            if (foraDaFaixa.isEmpty)
              Text('Nenhum dia fora da faixa até agora.', style: theme.textTheme.bodySmall)
            else
              for (final d in foraDaFaixa.take(10))
                _DesvioTile(
                  dia: d,
                  podeRegistrar: podeRegistrar,
                  onMarcar: (e) => _alternar(d.data, e, acoes, _motivo(d)),
                ),
          ],
        ),
        FichaCard(
          key: const Key('card_grade_equipamentos'),
          titulo: 'Ações por equipamento',
          icone: Icons.grid_on_outlined,
          children: [
            Text(
              '${podeRegistrar ? 'Toque na célula para marcar ou desmarcar o X do dia.' : 'X: equipamento acionado no dia.'}'
              ' Célula âmbar: sugestão para o dia fora da faixa.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: GranjexEspaco.sm),
            GradeEquipamentos(
              dias: dias.take(ultimoDiaGrade + 1).toList(),
              onToggle: podeRegistrar ? (d, e) => _alternar(d.data, e, acoes, _motivo(d)) : null,
            ),
          ],
        ),
      ],
    );
  }

  static String? _motivo(DiaAmbiente d) => switch ((d.desvio, d.desvioUr)) {
        ('acima', _) => 'temperatura_alta',
        ('abaixo', _) => 'temperatura_baixa',
        (_, 'alta') => 'umidade_alta',
        (_, 'baixa') => 'umidade_baixa',
        _ => null,
      };
}

String _fmt(double? v, {int casas = 1}) => v == null ? '—' : NumberUtils.formatDecimal(v, casas);

class _ResumoHoje extends StatelessWidget {
  const _ResumoHoje({required this.dia});

  final DiaAmbiente? dia;

  @override
  Widget build(BuildContext context) {
    final d = dia;
    final theme = Theme.of(context);
    if (d == null) return Text('Fora do período do lote.', style: theme.textTheme.bodySmall);
    final semMedicao = d.fonte == null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Dia ${d.dia}: conforto de ${_fmt(d.faixaMin)} a ${_fmt(d.faixaMax)} °C',
          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text(
        semMedicao
            ? 'Sem medição hoje.'
            : 'Temperatura ${_fmt(d.tempMin)} a ${_fmt(d.tempMax)} °C · umidade ${_fmt(d.umidMin, casas: 0)} a '
                '${_fmt(d.umidMax, casas: 0)}%${d.fonte == 'iot' ? ' (IoT)' : ''}',
        key: const Key('ambiente_hoje_texto'),
      ),
      if (d.desvio != null || d.desvioUr != null) ...[
        const SizedBox(height: 4),
        Text(
          [
            if (d.desvio == 'acima') 'Acima da faixa de conforto',
            if (d.desvio == 'abaixo') 'Abaixo da faixa de conforto',
            if (d.desvioUr == 'alta') 'umidade alta',
            if (d.desvioUr == 'baixa') 'umidade baixa',
          ].join(' · '),
          style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.danger, fontWeight: FontWeight.w600),
        ),
      ],
    ]);
  }
}

class _DesvioTile extends StatelessWidget {
  const _DesvioTile({required this.dia, required this.podeRegistrar, required this.onMarcar});

  final DiaAmbiente dia;
  final bool podeRegistrar;
  final void Function(String equipamento) onMarcar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desc = [
      if (dia.desvio == 'acima') 'máx. ${_fmt(dia.tempMax)} °C acima de ${_fmt(dia.faixaMax)}',
      if (dia.desvio == 'abaixo') 'mín. ${_fmt(dia.tempMin)} °C abaixo de ${_fmt(dia.faixaMin)}',
      if (dia.desvioUr == 'alta') 'umidade ${_fmt(dia.umidMax, casas: 0)}%',
      if (dia.desvioUr == 'baixa') 'umidade ${_fmt(dia.umidMin, casas: 0)}%',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Dia ${dia.dia} (${dataBr(dia.data)}): $desc', style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final e in dia.sugestoes)
            FilterChip(
              key: Key('sugestao_${dia.dia}_$e'),
              label: Text(rotuloEquipamento(e)),
              selected: dia.acoes.contains(e),
              tooltip: 'Sugestão: ${rotuloEquipamento(e).toLowerCase()}',
              onSelected: podeRegistrar ? (_) => onMarcar(e) : null,
            ),
        ]),
      ]),
    );
  }
}

class _Legenda extends StatelessWidget {
  const _Legenda({required this.itens});

  final List<({Color cor, String texto})> itens;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 16, runSpacing: 4, children: [
        for (final i in itens)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: i.cor, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Text(i.texto, style: Theme.of(context).textTheme.bodySmall),
          ]),
      ]);
}

FlTitlesData _titulos({required double intervaloY}) => FlTitlesData(
      topTitles: const AxisTitles(),
      rightTitles: const AxisTitles(),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          interval: 7,
          reservedSize: 24,
          getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, child: Text(v.toInt().toString())),
        ),
      ),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          interval: intervaloY,
          reservedSize: 40, // "100" da umidade numa linha só
          getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, child: Text(v.toInt().toString())),
        ),
      ),
    );

List<FlSpot> _serie(List<DiaAmbiente> dias, double? Function(DiaAmbiente) f) =>
    [for (final d in dias) f(d) == null ? FlSpot.nullSpot : FlSpot(d.dia.toDouble(), f(d)!)];

FlDotData _pontos(List<DiaAmbiente> dias, Color cor) => FlDotData(
      show: true,
      getDotPainter: (spot, _, _, i) => FlDotCirclePainter(
        radius: 3,
        color: dias[spot.x.toInt()].fonte == 'iot' ? AppColors.gray400 : cor,
        strokeWidth: 0,
      ),
    );

/// Temperatura mínima e máxima do dia 0 ao 56 sobre a faixa de conforto.
class GraficoTemperatura extends StatelessWidget {
  const GraficoTemperatura({super.key, required this.dias});

  final List<DiaAmbiente> dias;

  @override
  Widget build(BuildContext context) {
    final medidos = dias.where((d) => d.tempMax != null || d.tempMin != null).length;
    return Semantics(
      label: 'Gráfico de temperatura do lote, dia 0 ao ${dias.last.dia}, com $medidos dias medidos sobre a faixa de conforto',
      child: SizedBox(
        height: 220,
        child: LineChart(LineChartData(
          minX: 0,
          maxX: dias.last.dia.toDouble(),
          minY: 10,
          maxY: 40,
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(intervaloY: 5),
          lineTouchData: const LineTouchData(enabled: false),
          betweenBarsData: [BetweenBarsData(fromIndex: 0, toIndex: 1, color: AppColors.successLight)],
          lineBarsData: [
            LineChartBarData(
                spots: [for (final d in dias) FlSpot(d.dia.toDouble(), d.faixaMin)],
                color: AppColors.success.withValues(alpha: 0.4),
                barWidth: 1,
                dotData: const FlDotData(show: false)),
            LineChartBarData(
                spots: [for (final d in dias) FlSpot(d.dia.toDouble(), d.faixaMax)],
                color: AppColors.success.withValues(alpha: 0.4),
                barWidth: 1,
                dotData: const FlDotData(show: false)),
            LineChartBarData(
                spots: _serie(dias, (d) => d.tempMax),
                color: AppColors.danger,
                barWidth: 2,
                dotData: _pontos(dias, AppColors.danger)),
            LineChartBarData(
                spots: _serie(dias, (d) => d.tempMin),
                color: AppColors.info,
                barWidth: 2,
                dotData: _pontos(dias, AppColors.info)),
          ],
        )),
      ),
    );
  }
}

/// Umidade relativa mínima e máxima com a referência de 55%.
class GraficoUmidade extends StatelessWidget {
  const GraficoUmidade({super.key, required this.dias});

  final List<DiaAmbiente> dias;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Gráfico de umidade relativa do lote, dia 0 ao ${dias.last.dia}, referência de ${kUrReferencia.toStringAsFixed(0)}%',
      child: SizedBox(
        height: 200,
        child: LineChart(LineChartData(
          minX: 0,
          maxX: dias.last.dia.toDouble(),
          minY: 20,
          maxY: 100,
          gridData: const FlGridData(show: true, drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: _titulos(intervaloY: 20),
          lineTouchData: const LineTouchData(enabled: false),
          rangeAnnotations: RangeAnnotations(horizontalRangeAnnotations: [
            HorizontalRangeAnnotation(y1: kUrMinAceitavel, y2: kUrMaxAceitavel, color: AppColors.gray100),
          ]),
          extraLinesData: ExtraLinesData(horizontalLines: [
            HorizontalLine(y: kUrReferencia, color: AppColors.secondary, strokeWidth: 2, dashArray: [6, 4]),
          ]),
          lineBarsData: [
            LineChartBarData(
                spots: _serie(dias, (d) => d.umidMax),
                color: AppColors.tertiary,
                barWidth: 2,
                dotData: _pontos(dias, AppColors.tertiary)),
            LineChartBarData(
                spots: _serie(dias, (d) => d.umidMin),
                color: AppColors.tertiaryLight,
                barWidth: 2,
                dotData: _pontos(dias, AppColors.tertiaryLight)),
          ],
        )),
      ),
    );
  }
}

/// Grade da ficha: equipamentos × dias, com X nas ações do dia. Coluna de
/// dia fora da faixa destacada; sugestão sem X aparece com contorno.
class GradeEquipamentos extends StatelessWidget {
  const GradeEquipamentos({super.key, required this.dias, this.onToggle});

  final List<DiaAmbiente> dias;
  final void Function(DiaAmbiente dia, String equipamento)? onToggle;

  static const _larguraRotulo = 116.0;
  static const _celula = 40.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cab(DiaAmbiente d) {
      final fora = d.desvio != null || d.desvioUr != null;
      return Container(
        width: _celula,
        height: 32,
        alignment: Alignment.center,
        color: fora ? AppColors.dangerLight : null,
        child: Text('${d.dia}',
            style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700, color: fora ? AppColors.danger : AppColors.textSecondary)),
      );
    }

    Widget celula(DiaAmbiente d, String e) {
      final marcado = d.acoes.contains(e);
      final sugerido = !marcado && d.sugestoes.contains(e);
      return Semantics(
        label: 'Dia ${d.dia}, ${rotuloEquipamento(e)}: ${marcado ? 'acionado' : sugerido ? 'sugerido' : 'sem ação'}',
        button: onToggle != null,
        child: InkWell(
          key: Key('grade_${d.dia}_$e'),
          onTap: onToggle == null ? null : () => onToggle!(d, e),
          child: Container(
            width: _celula,
            height: _celula + 4,
            alignment: Alignment.center,
            // Sugestão sem X: fundo âmbar claro com contorno fino (o contorno
            // grosso somava com o vizinho e parecia uma caixa marcada).
            decoration: BoxDecoration(
              color: sugerido ? AppColors.warningLight : null,
              border: Border.all(color: sugerido ? AppColors.warning.withValues(alpha: 0.5) : AppColors.divider, width: 0.5),
            ),
            child: marcado
                ? Text('X', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: AppColors.primary))
                : null,
          ),
        ),
      );
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: _larguraRotulo,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(height: 32, child: Align(alignment: Alignment.centerLeft, child: Text('Dia', style: theme.textTheme.labelSmall))),
          for (final e in kEquipamentosAmbiente)
            SizedBox(
              height: _celula + 4,
              child: Align(alignment: Alignment.centerLeft, child: Text(rotuloEquipamento(e), style: theme.textTheme.bodySmall)),
            ),
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [for (final d in dias) cab(d)]),
            for (final e in kEquipamentosAmbiente) Row(children: [for (final d in dias) celula(d, e)]),
          ]),
        ),
      ),
    ]);
  }
}

class _MinMax {
  final DateTime data;
  final double? tempMin;
  final double? tempMax;
  final double? umidMin;
  final double? umidMax;
  final String? idExistente;

  const _MinMax(this.data, this.tempMin, this.tempMax, this.umidMin, this.umidMax, this.idExistente);
}

/// Diálogo da mínima e máxima do dia. Se já há registro manual no dia, edita.
class _MinMaxDialog extends StatefulWidget {
  const _MinMaxDialog({required this.alojamento, required this.hoje, required this.inicial, required this.registros});

  final DateTime alojamento;
  final DateTime hoje;
  final DateTime inicial;
  final List<Map<String, dynamic>> registros;

  @override
  State<_MinMaxDialog> createState() => _MinMaxDialogState();
}

class _MinMaxDialogState extends State<_MinMaxDialog> {
  final _tmin = TextEditingController();
  final _tmax = TextEditingController();
  final _umin = TextEditingController();
  final _umax = TextEditingController();
  late DateTime _data;
  String? _id;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar(widget.inicial);
  }

  void _carregar(DateTime d) {
    _data = d;
    final iso = dataIso(d);
    final r = widget.registros.where((r) => (r['data'] ?? '').toString().startsWith(iso)).firstOrNull;
    _id = r?['id'] as String?;
    String t(dynamic v) => v == null ? '' : NumberUtils.formatDecimal((v as num).toDouble(), 1);
    _tmin.text = t(r?['temperatura_min']);
    _tmax.text = t(r?['temperatura_max']);
    _umin.text = t(r?['umidade_min']);
    _umax.text = t(r?['umidade_max']);
  }

  @override
  void dispose() {
    _tmin.dispose();
    _tmax.dispose();
    _umin.dispose();
    _umax.dispose();
    super.dispose();
  }

  void _salvar() {
    final tmin = NumberUtils.parseDecimal(_tmin.text);
    final tmax = NumberUtils.parseDecimal(_tmax.text);
    final umin = NumberUtils.parseDecimal(_umin.text);
    final umax = NumberUtils.parseDecimal(_umax.text);
    String? erro;
    if (tmin == null && tmax == null && umin == null && umax == null) {
      erro = 'Informe ao menos um valor.';
    } else if ([tmin, tmax].any((v) => v != null && (v < -10 || v > 60))) {
      erro = 'Temperatura entre -10 e 60 °C.';
    } else if ([umin, umax].any((v) => v != null && (v < 0 || v > 100))) {
      erro = 'Umidade entre 0 e 100%.';
    } else if (tmin != null && tmax != null && tmin > tmax) {
      erro = 'A mínima não pode ser maior que a máxima.';
    } else if (umin != null && umax != null && umin > umax) {
      erro = 'A umidade mínima não pode ser maior que a máxima.';
    }
    if (erro != null) {
      setState(() => _erro = erro);
      return;
    }
    Navigator.pop(context, _MinMax(_data, tmin, tmax, umin, umax, _id));
  }

  Widget _campo(Key key, String label, TextEditingController c, String sufixo) => Expanded(
        child: TextField(
          key: key,
          controller: c,
          keyboardType: NumericInput.decimalKeyboard,
          inputFormatters: NumericInput.decimal(decimalDigits: 1),
          decoration: InputDecoration(labelText: label, suffixText: sufixo),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final idade = idadeNaData(widget.alojamento, _data);
    final f = faixaConforto(idade);
    return AlertDialog(
      title: const Text('Ambiente do dia'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          OutlinedButton.icon(
            key: const Key('ambiente_data'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () async {
              final d = await showDatePicker(
                  context: context, initialDate: _data, firstDate: widget.alojamento, lastDate: widget.hoje);
              if (d != null) setState(() => _carregar(d));
            },
            icon: const Icon(Icons.event),
            label: Text('${dataBr(_data)} · dia $idade'),
          ),
          const SizedBox(height: GranjexEspaco.sm),
          Text('Conforto no dia $idade: ${_fmt(f.min)} a ${_fmt(f.max)} °C (a validar).',
              style: Theme.of(context).textTheme.bodySmall),
          if (_id != null)
            Text('Já há registro neste dia: os valores serão substituídos.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.warning)),
          const SizedBox(height: GranjexEspaco.md),
          Row(children: [
            _campo(const Key('ambiente_tmin'), 'Temp. mínima', _tmin, '°C'),
            const SizedBox(width: 12),
            _campo(const Key('ambiente_tmax'), 'Temp. máxima', _tmax, '°C'),
          ]),
          const SizedBox(height: GranjexEspaco.md),
          Row(children: [
            _campo(const Key('ambiente_umin'), 'Umidade mín.', _umin, '%'),
            const SizedBox(width: 12),
            _campo(const Key('ambiente_umax'), 'Umidade máx.', _umax, '%'),
          ]),
          if (_erro != null) ...[
            const SizedBox(height: GranjexEspaco.sm),
            Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(key: const Key('ambiente_salvar'), onPressed: _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
