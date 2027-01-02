import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import '../providers/pesagens_provider.dart';

GranjexEstado estadoDe(NivelPesagem n) => switch (n) {
      NivelPesagem.ok => GranjexEstado.ok,
      NivelPesagem.atencao => GranjexEstado.atencao,
      NivelPesagem.critico => GranjexEstado.critico,
    };

/// "+12" / "−36" / "0" (sinal tipográfico, legível no sol).
String comSinal(double v, String Function(double) fmt) {
  if (v > 0) return '+${fmt(v)}';
  if (v < 0) return '−${fmt(-v)}';
  return fmt(0);
}

String gramas(double g) => '${NumberUtils.formatInt(g)} g';

/// Texto do estado da diferença para o padrão.
String rotuloDesvio(double pct) {
  final n = nivelDesvio(pct);
  return switch (n) {
    NivelPesagem.ok => 'Dentro do esperado',
    NivelPesagem.critico => 'Bem abaixo do padrão',
    NivelPesagem.atencao => pct > 0
        ? 'Muito acima do padrão: confira a data e os pesos'
        : 'Abaixo do padrão',
  };
}

/// Selo de estado: cor de fundo + ícone + texto (nunca só a cor).
class EstadoSelo extends StatelessWidget {
  const EstadoSelo({super.key, required this.estado, required this.texto});

  final GranjexEstado estado;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: GranjexEspaco.sm, vertical: GranjexEspaco.xs),
      decoration: BoxDecoration(
        color: estado.fundo,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(estado.icone, size: 18, color: estado.cor),
          const SizedBox(width: GranjexEspaco.xs),
          Flexible(
            child: Text(
              texto,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: estado.cor),
            ),
          ),
        ],
      ),
    );
  }
}

/// Painel ao vivo da pesagem: média, diferença para o padrão, uniformidade,
/// CV e o histograma das aves. [compacto] é a versão do celular (acima da
/// lista); a completa fica na coluna direita no desktop.
class PesagemPainel extends StatefulWidget {
  const PesagemPainel({
    super.key,
    required this.resumo,
    this.pesosAves = const [],
    this.aveAAve = true,
    this.compacto = false,
    this.semCurva = false,
  });

  final ResumoPesagem resumo;

  /// Pesos individuais (g) para o histograma; vazio na pesagem por lote.
  final List<double> pesosAves;
  final bool aveAAve;
  final bool compacto;

  /// A linhagem não tem curva de referência.
  final bool semCurva;

  @override
  State<PesagemPainel> createState() => _PesagemPainelState();
}

class _PesagemPainelState extends State<PesagemPainel> {
  bool _verDistribuicao = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = widget.resumo;

    if (!r.temDados) {
      return Container(
        key: const Key('pesagem_painel'),
        padding: const EdgeInsets.all(GranjexEspaco.lg),
        decoration: _caixa(theme),
        child: Row(
          children: [
            Icon(Icons.monitor_weight_outlined,
                color: theme.colorScheme.primary, size: 28),
            const SizedBox(width: GranjexEspaco.md),
            Expanded(
              child: Text(
                widget.aveAAve
                    ? 'Pese a primeira ave para ver média e uniformidade.'
                    : 'Informe o primeiro grupo para ver o peso médio.',
                key: const Key('pesagem_painel_vazio'),
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }

    final temHistograma = widget.aveAAve && widget.pesosAves.length >= 2;
    final histograma = temHistograma
        ? PesagemHistograma(
            key: const Key('pesagem_histograma'),
            pesosG: widget.pesosAves,
            mediaG: r.mediaG,
            padraoG: r.padraoG,
            altura: widget.compacto ? 120 : 170,
          )
        : null;

    return Container(
      key: const Key('pesagem_painel'),
      padding: EdgeInsets.all(widget.compacto ? GranjexEspaco.md : GranjexEspaco.lg),
      decoration: _caixa(theme),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.compacto) ...[
            Text('Resultado da pesagem', style: theme.textTheme.titleLarge),
            const SizedBox(height: GranjexEspaco.md),
          ],
          _Media(resumo: r, compacto: widget.compacto),
          const SizedBox(height: GranjexEspaco.sm),
          _Comparacao(resumo: r, semCurva: widget.semCurva),
          const SizedBox(height: GranjexEspaco.md),
          if (widget.aveAAve)
            _Uniformidade(resumo: r)
          else
            Text('CV e uniformidade só na pesagem ave a ave.',
                style: theme.textTheme.bodySmall),
          if (widget.aveAAve &&
              r.aves >= 2 &&
              r.aves < FaixasPesagem.amostraRecomendada) ...[
            const SizedBox(height: GranjexEspaco.sm),
            Text(
              'Amostra pequena: pese pelo menos ${FaixasPesagem.amostraRecomendada} aves, em pontos diferentes do galpão, para a uniformidade valer.',
              key: const Key('pesagem_amostra_pequena'),
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (histograma != null) ...[
            const SizedBox(height: GranjexEspaco.md),
            if (widget.compacto)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('pesagem_ver_distribuicao'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () =>
                      setState(() => _verDistribuicao = !_verDistribuicao),
                  icon: Icon(_verDistribuicao
                      ? Icons.expand_less
                      : Icons.bar_chart),
                  label: Text(_verDistribuicao
                      ? 'Esconder distribuição'
                      : 'Ver distribuição das aves'),
                ),
              )
            else
              Text('Distribuição das aves', style: theme.textTheme.titleSmall),
            if (!widget.compacto || _verDistribuicao) ...[
              const SizedBox(height: GranjexEspaco.sm),
              histograma,
            ],
          ],
        ],
      ),
    );
  }

  BoxDecoration _caixa(ThemeData theme) => BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      );
}

class _Media extends StatelessWidget {
  const _Media({required this.resumo, required this.compacto});
  final ResumoPesagem resumo;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = resumo;
    final aves =
        '${NumberUtils.formatInt(r.aves)} ${r.aves == 1 ? 'ave' : 'aves'}';
    return Semantics(
      container: true,
      label: 'Peso médio ${gramas(r.mediaG)}, $aves',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Peso médio', style: theme.textTheme.labelMedium),
                  Text(
                    gramas(r.mediaG),
                    key: const Key('pesagem_painel_media'),
                    style: (compacto
                            ? theme.textTheme.headlineLarge
                            : theme.textTheme.displaySmall)
                        ?.copyWith(color: theme.colorScheme.onSurface),
                  ),
                ],
              ),
            ),
            // Flexible: com fonte grande "20 aves" quebra em vez de vazar.
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Pesadas', style: theme.textTheme.labelMedium),
                  Text(aves,
                      key: const Key('pesagem_painel_aves'),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.titleLarge),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Comparacao extends StatelessWidget {
  const _Comparacao({required this.resumo, required this.semCurva});
  final ResumoPesagem resumo;
  final bool semCurva;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dg = resumo.diferencaG;
    final dp = resumo.diferencaPct;
    if (dg == null || dp == null) {
      return Text(
        semCurva
            ? 'Sem curva de referência para esta linhagem.'
            : 'Sem peso padrão para esta idade.',
        style: theme.textTheme.bodySmall,
      );
    }
    final estado = estadoDe(nivelDesvio(dp));
    final texto =
        '${comSinal(dg, gramas)} (${comSinal(dp, (v) => NumberUtils.formatPercentage(v))}) em relação ao padrão de ${gramas(resumo.padraoG!)}';
    return Semantics(
      container: true,
      label: '${estado.rotulo}. ${rotuloDesvio(dp)}. $texto',
      child: ExcludeSemantics(
        child: Container(
          key: const Key('pesagem_painel_desvio'),
          padding: const EdgeInsets.all(GranjexEspaco.md),
          decoration: BoxDecoration(
            color: estado.fundo,
            borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(estado.icone, color: estado.cor, size: 24),
              const SizedBox(width: GranjexEspaco.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(rotuloDesvio(dp),
                        style: theme.textTheme.titleSmall
                            ?.copyWith(color: estado.cor)),
                    Text(texto,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: GranjexCores.tinta)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Uniformidade extends StatelessWidget {
  const _Uniformidade({required this.resumo});
  final ResumoPesagem resumo;

  @override
  Widget build(BuildContext context) {
    final u = resumo.uniformidadePct;
    final cv = resumo.cvPct;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _Metrica(
            chave: 'pesagem_painel_uniformidade',
            rotulo: 'Uniformidade',
            valor: u == null ? '—' : NumberUtils.formatPercentage(u),
            ajuda: u == null ? 'a partir de 2 aves' : 'aves a ±10% da média',
            estado: u == null ? null : estadoDe(nivelUniformidade(u)),
          ),
        ),
        const SizedBox(width: GranjexEspaco.md),
        Expanded(
          child: _Metrica(
            chave: 'pesagem_painel_cv',
            rotulo: 'CV',
            valor: cv == null ? '—' : NumberUtils.formatPercentage(cv),
            ajuda: cv == null ? 'a partir de 2 aves' : 'quanto menor, mais uniforme',
            estado: cv == null ? null : estadoDe(nivelCv(cv)),
          ),
        ),
      ],
    );
  }
}

class _Metrica extends StatelessWidget {
  const _Metrica({
    required this.chave,
    required this.rotulo,
    required this.valor,
    required this.ajuda,
    this.estado,
  });

  final String chave;
  final String rotulo;
  final String valor;
  final String ajuda;
  final GranjexEstado? estado;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = estado;
    return Semantics(
      container: true,
      label: '$rotulo $valor${e != null ? ', ${e.rotulo}' : ''}, $ajuda',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(rotulo, style: theme.textTheme.labelMedium),
            Row(
              children: [
                Flexible(child: Text(valor,
                    key: Key(chave), style: theme.textTheme.headlineSmall)),
                if (e != null) ...[
                  const SizedBox(width: GranjexEspaco.xs),
                  Tooltip(
                    message: e.rotulo,
                    child: Icon(e.icone, size: 20, color: e.cor),
                  ),
                ],
              ],
            ),
            if (e != null)
              Text(
                e == GranjexEstado.ok ? 'Bom' : e.rotulo,
                style: theme.textTheme.labelSmall?.copyWith(color: e.cor),
              ),
            Text(ajuda, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// Histograma das aves pesadas: barras por faixa de peso, faixa de
/// uniformidade (±10% da média), linha da média e linha tracejada do padrão.
class PesagemHistograma extends StatelessWidget {
  const PesagemHistograma({
    super.key,
    required this.pesosG,
    required this.mediaG,
    this.padraoG,
    this.altura = 160,
  });

  final List<double> pesosG;
  final double mediaG;
  final double? padraoG;
  final double altura;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faixas = histogramaPesos(pesosG);
    if (faixas.isEmpty) return const SizedBox.shrink();
    final largura = faixas.first.fimG - faixas.first.inicioG;
    final maior = faixas.reduce((a, b) => b.aves > a.aves ? b : a);
    final descricao =
        'Distribuição de ${NumberUtils.formatInt(pesosG.length)} aves em faixas de ${gramas(largura)}. '
        'Mais aves entre ${NumberUtils.formatInt(maior.inicioG)} e ${gramas(maior.fimG)}. '
        'Média ${gramas(mediaG)}${padraoG != null ? ', padrão ${gramas(padraoG!)}' : ''}.';

    return Semantics(
      container: true,
      label: descricao,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: altura,
              child: CustomPaint(
                painter: _HistogramaPainter(
                  faixas: faixas,
                  mediaG: mediaG,
                  padraoG: padraoG,
                  corBarra: theme.colorScheme.primary,
                  corFaixa: GranjexCores.verdeBroto,
                  corMedia: GranjexCores.tinta,
                  corPadrao: GranjexCores.ambarQueimado,
                  corEixo: GranjexCores.linha,
                ),
              ),
            ),
            const SizedBox(height: GranjexEspaco.xs),
            Row(
              children: [
                Text(gramas(faixas.first.inicioG),
                    style: theme.textTheme.bodySmall),
                const Spacer(),
                Text(gramas(faixas.last.fimG),
                    style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: GranjexEspaco.xs),
            Wrap(
              spacing: GranjexEspaco.md,
              runSpacing: GranjexEspaco.xs,
              children: [
                _Legenda(
                    amostra: _Amostra.barra(theme.colorScheme.primary),
                    texto: 'aves por faixa de ${gramas(largura)}'),
                _Legenda(
                    amostra: const _Amostra.linha(GranjexCores.tinta),
                    texto: 'média ${gramas(mediaG)}'),
                if (padraoG != null)
                  _Legenda(
                      amostra: const _Amostra.tracejada(GranjexCores.ambarQueimado),
                      texto: 'padrão ${gramas(padraoG!)}'),
                const _Legenda(
                    amostra: _Amostra.barra(GranjexCores.verdeBroto),
                    texto: 'faixa de uniformidade (±10%)'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _TipoAmostra { barra, linha, tracejada }

class _Amostra extends StatelessWidget {
  const _Amostra.barra(this.cor) : tipo = _TipoAmostra.barra;
  const _Amostra.linha(this.cor) : tipo = _TipoAmostra.linha;
  const _Amostra.tracejada(this.cor) : tipo = _TipoAmostra.tracejada;

  final Color cor;
  final _TipoAmostra tipo;

  @override
  Widget build(BuildContext context) {
    if (tipo == _TipoAmostra.barra) {
      return Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: cor,
          border: Border.all(color: GranjexCores.cinzaBorda, width: 0.5),
          borderRadius: BorderRadius.circular(2),
        ),
      );
    }
    return SizedBox(
      width: 18,
      height: 14,
      child: CustomPaint(
        painter: _LinhaPainter(cor, tracejada: tipo == _TipoAmostra.tracejada),
      ),
    );
  }
}

class _LinhaPainter extends CustomPainter {
  _LinhaPainter(this.cor, {required this.tracejada});
  final Color cor;
  final bool tracejada;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = cor
      ..strokeWidth = 2.5;
    final x = size.width / 2;
    if (!tracejada) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
      return;
    }
    for (var y = 0.0; y < size.height; y += 5) {
      canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 3, size.height)), p);
    }
  }

  @override
  bool shouldRepaint(_LinhaPainter old) =>
      old.cor != cor || old.tracejada != tracejada;
}

class _Legenda extends StatelessWidget {
  const _Legenda({required this.amostra, required this.texto});
  final Widget amostra;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        amostra,
        const SizedBox(width: GranjexEspaco.xs),
        Flexible(child: Text(texto, style: Theme.of(context).textTheme.bodySmall)),
      ],
    );
  }
}

class _HistogramaPainter extends CustomPainter {
  _HistogramaPainter({
    required this.faixas,
    required this.mediaG,
    required this.padraoG,
    required this.corBarra,
    required this.corFaixa,
    required this.corMedia,
    required this.corPadrao,
    required this.corEixo,
  });

  final List<FaixaHistograma> faixas;
  final double mediaG;
  final double? padraoG;
  final Color corBarra;
  final Color corFaixa;
  final Color corMedia;
  final Color corPadrao;
  final Color corEixo;

  @override
  void paint(Canvas canvas, Size size) {
    if (faixas.isEmpty) return;
    // Eixo X cobre as faixas e também a média ±10% e o padrão.
    var x0 = faixas.first.inicioG;
    var x1 = faixas.last.fimG;
    x0 = math.min(x0, mediaG * 0.9);
    x1 = math.max(x1, mediaG * 1.1);
    if (padraoG != null) {
      x0 = math.min(x0, padraoG!);
      x1 = math.max(x1, padraoG!);
    }
    final faixaX = (x1 - x0) <= 0 ? 1.0 : (x1 - x0);
    double px(double g) => (g - x0) / faixaX * size.width;
    const topo = 8.0;
    final base = size.height - 1;
    final maxAves = faixas.map((f) => f.aves).reduce(math.max).toDouble();

    // Faixa de uniformidade.
    canvas.drawRect(
      Rect.fromLTRB(px(mediaG * 0.9), 0, px(mediaG * 1.1), base),
      Paint()..color = corFaixa,
    );

    // Barras.
    final barra = Paint()..color = corBarra;
    for (final f in faixas) {
      if (f.aves == 0) continue;
      final h = (base - topo) * (f.aves / maxAves);
      final l = px(f.inicioG) + 1;
      final r = px(f.fimG) - 1;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(l, base - h, math.max(l + 1, r), base),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        barra,
      );
    }

    // Eixo.
    canvas.drawLine(Offset(0, base), Offset(size.width, base),
        Paint()
          ..color = corEixo
          ..strokeWidth = 1);

    // Média (sólida).
    final media = Paint()
      ..color = corMedia
      ..strokeWidth = 2.5;
    canvas.drawLine(Offset(px(mediaG), 0), Offset(px(mediaG), base), media);

    // Padrão (tracejada).
    if (padraoG != null) {
      final p = Paint()
        ..color = corPadrao
        ..strokeWidth = 2.5;
      final x = px(padraoG!);
      for (var y = 0.0; y < base; y += 8) {
        canvas.drawLine(Offset(x, y), Offset(x, math.min(y + 5, base)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_HistogramaPainter old) =>
      old.faixas != faixas || old.mediaG != mediaG || old.padraoG != padraoG;
}
