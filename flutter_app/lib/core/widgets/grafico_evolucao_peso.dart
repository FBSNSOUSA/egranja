import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../theme/granjex_tokens.dart';
import '../utils/number_utils.dart';

/// Ponto de dados para gráficos.
class PontoGrafico {
  const PontoGrafico({
    required this.label,
    required this.valor,
  });

  /// Rótulo do eixo X (ex.: "D7").
  final String label;

  /// Valor numérico do ponto.
  final double valor;
}

/// Cores das séries de peso (marca Granjex): real em verde sólido, padrão em
/// âmbar queimado tracejado. A legenda sempre diz o que é cada linha.
const _corReal = GranjexCores.verdeCampo;
const _corPadrao = GranjexCores.ambarQueimado;

String _gramas(double g) => '${NumberUtils.formatInt(g)} g';

/// Gráfico de evolução de peso por pesagem, comparado ao padrão da linhagem
/// (resumo do lote). Eixo X: uma posição por pesagem.
class GraficoEvolucaoPeso extends StatelessWidget {
  const GraficoEvolucaoPeso({
    super.key,
    required this.pesoReal,
    required this.pesoBenchmark,
    this.linhagem = '',
  });

  /// Pontos de peso real medido.
  final List<PontoGrafico> pesoReal;

  /// Pontos de peso esperado (padrão da linhagem).
  final List<PontoGrafico> pesoBenchmark;

  /// Nome da linhagem, para o subtítulo.
  final String linhagem;

  bool get _hasData => pesoReal.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      label: _hasData
          ? 'Gráfico de evolução de peso com ${pesoReal.length} ${pesoReal.length == 1 ? 'pesagem' : 'pesagens'}; '
              'última ${_gramas(pesoReal.last.valor)}'
          : 'Gráfico de evolução de peso, sem pesagens',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Curva de peso', style: theme.textTheme.titleLarge),
              Text(
                linhagem.isNotEmpty ? 'Peso (g) por idade · $linhagem' : 'Peso (g) por idade',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              if (!_hasData)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Row(
                    children: [
                      Icon(Icons.show_chart, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('A curva aparece depois da primeira pesagem.',
                            style: theme.textTheme.bodyMedium),
                      ),
                    ],
                  ),
                )
              else ...[
                SizedBox(height: 220, child: ExcludeSemantics(child: _buildChart(theme))),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    const LegendaSerie(cor: _corReal, texto: 'Peso médio pesado'),
                    if (pesoBenchmark.isNotEmpty)
                      const LegendaSerie(cor: _corPadrao, texto: 'Padrão da linhagem', tracejada: true),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChart(ThemeData theme) {
    final realSpots = [
      for (var i = 0; i < pesoReal.length; i++) FlSpot(i.toDouble(), pesoReal[i].valor)
    ];
    final benchmarkSpots = [
      for (var i = 0; i < pesoBenchmark.length; i++) FlSpot(i.toDouble(), pesoBenchmark[i].valor)
    ];
    var maxY = 0.0;
    for (final p in [...pesoReal, ...pesoBenchmark]) {
      maxY = math.max(maxY, p.valor);
    }
    maxY = maxY <= 0 ? 100 : (maxY * 1.1).ceilToDouble();
    final intervaloX = pesoReal.length <= 7 ? 1.0 : (pesoReal.length / 7).ceilToDouble();

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: maxY / 4,
          getDrawingHorizontalLine: (_) => const FlLine(color: GranjexCores.linha, strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: intervaloX,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= pesoReal.length || value != idx.toDouble()) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(pesoReal[idx].label, style: theme.textTheme.labelSmall),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              interval: maxY / 4,
              getTitlesWidget: (value, meta) =>
                  Text(NumberUtils.formatInt(value), style: theme.textTheme.labelSmall),
            ),
          ),
        ),
        borderData: FlBorderData(show: false),
        minX: 0,
        maxX: math.max(0, pesoReal.length - 1).toDouble(),
        minY: 0,
        maxY: maxY,
        lineBarsData: [
          LineChartBarData(
            spots: realSpots,
            color: _corReal,
            barWidth: 3,
            dotData: const FlDotData(show: true),
          ),
          if (benchmarkSpots.isNotEmpty)
            LineChartBarData(
              spots: benchmarkSpots,
              color: _corPadrao,
              barWidth: 2,
              dashArray: const [8, 4],
              dotData: const FlDotData(show: false),
            ),
        ],
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => [
              for (final s in spots)
                LineTooltipItem(
                  '${s.barIndex == 0 ? 'Pesado' : 'Padrão'}: ${_gramas(s.y)}',
                  const TextStyle(color: GranjexCores.branco, fontWeight: FontWeight.w600, fontSize: 13),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Item de legenda: amostra da linha (sólida ou tracejada) + texto.
class LegendaSerie extends StatelessWidget {
  const LegendaSerie({
    super.key,
    required this.cor,
    required this.texto,
    this.tracejada = false,
  });

  final Color cor;
  final String texto;
  final bool tracejada;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 24,
          height: 12,
          child: CustomPaint(painter: _AmostraLinha(cor, tracejada)),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(texto, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
  }
}

class _AmostraLinha extends CustomPainter {
  _AmostraLinha(this.cor, this.tracejada);
  final Color cor;
  final bool tracejada;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = cor
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!tracejada) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
      canvas.drawCircle(Offset(size.width / 2, y), 4, p);
      return;
    }
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(_AmostraLinha old) => old.cor != cor || old.tracejada != tracejada;
}

/// Curva de peso por idade (dias) do lote: pesagens reais x curva padrão
/// diária da linhagem. Usado no topo da aba de pesagens.
class GraficoCurvaPeso extends StatelessWidget {
  const GraficoCurvaPeso({
    super.key,
    required this.pontosReais,
    this.curvaPadrao = const [],
    this.rotuloPadrao,
    this.altura = 220,
    this.ateDia,
  });

  /// Último dia do eixo X (ex.: idade atual do lote). Sem ele, vai até
  /// 3 dias depois da última pesagem.
  final int? ateDia;

  /// (idade em dias, peso médio em g), em qualquer ordem.
  final List<(int, double)> pontosReais;

  /// Curva diária (dia, g). Vazia quando a linhagem não tem curva.
  final List<(int, double)> curvaPadrao;

  /// Ex.: "Cobb 500 · curva mista · a validar".
  final String? rotuloPadrao;
  final double altura;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reais = [...pontosReais]..sort((a, b) => a.$1.compareTo(b.$1));
    if (reais.isEmpty) return const SizedBox.shrink();
    final maxDia = math.max(7, math.max(ateDia ?? 0, reais.last.$1 + (ateDia == null ? 3 : 0)));
    final padrao = [for (final p in curvaPadrao) if (p.$1 <= maxDia) p];
    var maxY = 0.0;
    for (final p in [...reais, ...padrao]) {
      maxY = math.max(maxY, p.$2);
    }
    maxY = maxY <= 0 ? 100 : (maxY * 1.1 / 500).ceilToDouble() * 500;
    final intervaloY = maxY <= 1000 ? 250.0 : (maxY <= 2500 ? 500.0 : 1000.0);
    final ultimo = reais.last;
    double? padraoNoDia(int d) {
      for (final p in curvaPadrao) {
        if (p.$1 == d) return p.$2;
      }
      return null;
    }

    final padUlt = padraoNoDia(ultimo.$1);
    final descricao = StringBuffer(
        'Gráfico de peso por idade com ${reais.length} ${reais.length == 1 ? 'pesagem' : 'pesagens'}. '
        'Última: ${_gramas(ultimo.$2)} aos ${ultimo.$1} dias');
    if (padUlt != null) descricao.write(', padrão ${_gramas(padUlt)}');
    descricao.write('.');

    return Semantics(
      container: true,
      label: descricao.toString(),
      child: Column(
        key: const Key('grafico_curva_peso'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: altura,
            child: ExcludeSemantics(
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: maxDia.toDouble(),
                  minY: 0,
                  maxY: maxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: true,
                    verticalInterval: 7,
                    horizontalInterval: intervaloY,
                    getDrawingHorizontalLine: (_) => const FlLine(color: GranjexCores.linha, strokeWidth: 1),
                    getDrawingVerticalLine: (_) =>
                        const FlLine(color: GranjexCores.linha, strokeWidth: 1, dashArray: [2, 4]),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 26,
                        interval: 7,
                        getTitlesWidget: (v, meta) => Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('${v.toInt()}d', style: theme.textTheme.labelSmall),
                        ),
                      ),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 48,
                        interval: intervaloY,
                        getTitlesWidget: (v, meta) =>
                            Text(NumberUtils.formatInt(v), style: theme.textTheme.labelSmall),
                      ),
                    ),
                  ),
                  lineBarsData: [
                    if (padrao.isNotEmpty)
                      LineChartBarData(
                        spots: [for (final p in padrao) FlSpot(p.$1.toDouble(), p.$2)],
                        color: _corPadrao,
                        barWidth: 2.5,
                        dashArray: const [8, 5],
                        dotData: const FlDotData(show: false),
                      ),
                    LineChartBarData(
                      spots: [for (final p in reais) FlSpot(p.$1.toDouble(), p.$2)],
                      color: _corReal,
                      barWidth: 3,
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (s, _, _, _) => FlDotCirclePainter(
                          radius: 4.5,
                          color: _corReal,
                          strokeWidth: 2,
                          strokeColor: GranjexCores.branco,
                        ),
                      ),
                    ),
                  ],
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipItems: (spots) => [
                        for (final s in spots)
                          LineTooltipItem(
                            '${s.bar.color == _corReal ? 'Pesado' : 'Padrão'} aos ${s.x.toInt()} dias: ${_gramas(s.y)}',
                            const TextStyle(
                                color: GranjexCores.branco, fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              const LegendaSerie(cor: _corReal, texto: 'Peso médio pesado'),
              if (padrao.isNotEmpty)
                LegendaSerie(
                  cor: _corPadrao,
                  texto: 'Padrão${rotuloPadrao != null ? ': $rotuloPadrao' : ''}',
                  tracejada: true,
                )
              else
                Text('Sem curva de referência para esta linhagem',
                    key: const Key('grafico_sem_curva'), style: theme.textTheme.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}
