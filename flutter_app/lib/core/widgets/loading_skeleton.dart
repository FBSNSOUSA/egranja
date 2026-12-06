import 'dart:async';

import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../theme/granjex_tokens.dart';
import 'grade_responsiva.dart';

const _base = Color(0xFFE4E9E3);
const _brilho = Color(0xFFF4F6F2);

/// Brilho suave que atravessa os blocos do esqueleto da esquerda para a
/// direita. Parado quando o sistema pede menos animação (ou no E2E).
class ShimmerEffect extends StatefulWidget {
  const ShimmerEffect({super.key, required this.child});

  /// Widget filho que recebe o brilho.
  final Widget child;

  @override
  State<ShimmerEffect> createState() => _ShimmerEffectState();
}

class _ShimmerEffectState extends State<ShimmerEffect> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final parado = AppConfig.disableAnimations || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (parado) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_controller.value);
        return ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            colors: const [_base, _brilho, _base],
            stops: const [0.35, 0.5, 0.65],
            transform: _Deslize(t),
          ).createShader(bounds),
          blendMode: BlendMode.srcATop,
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// Desloca o gradiente de fora à esquerda até fora à direita.
class _Deslize extends GradientTransform {
  const _Deslize(this.t);
  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}

/// Bloco retangular base para compor esqueletos.
class _Bloco extends StatelessWidget {
  const _Bloco({required this.largura, required this.altura, this.raio = 6});

  final double largura;
  final double altura;
  final double raio;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: largura,
      height: altura,
      decoration: BoxDecoration(color: _base, borderRadius: BorderRadius.circular(raio)),
    );
  }
}

/// Moldura branca com borda fina, igual aos cartões reais.
class _Moldura extends StatelessWidget {
  const _Moldura({required this.child, this.padding = const EdgeInsets.all(GranjexEspaco.md + 2)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        side: const BorderSide(color: GranjexCores.linha),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Esqueleto no formato do cartão de indicador (rótulo, valor grande,
/// comparação e selo de estado).
class SkeletonIndicator extends StatelessWidget {
  const SkeletonIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShimmerEffect(
      child: _Moldura(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _Bloco(largura: 96, altura: 14),
            SizedBox(height: 10),
            _Bloco(largura: 72, altura: 28),
            SizedBox(height: 8),
            _Bloco(largura: 120, altura: 12),
            SizedBox(height: 10),
            _Bloco(largura: 84, altura: 20, raio: GranjexEspaco.raioPequeno),
          ],
        ),
      ),
    );
  }
}

/// Esqueleto no formato do [LoteCard]: galpão e selo, linha de detalhes e
/// quatro números.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    Widget numero(double w) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Bloco(largura: w, altura: 24),
          const SizedBox(height: 6),
          const _Bloco(largura: 52, altura: 12),
        ],
      ),
    );
    return ShimmerEffect(
      child: _Moldura(
        padding: const EdgeInsets.all(GranjexEspaco.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              children: [
                Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: _Bloco(largura: 130, altura: 20)),
                ),
                _Bloco(largura: 92, altura: 22, raio: GranjexEspaco.raioPequeno),
              ],
            ),
            const SizedBox(height: 8),
            const _Bloco(largura: 190, altura: 12),
            const SizedBox(height: 16),
            Row(children: [numero(36), numero(64), numero(52), numero(56)]),
          ],
        ),
      ),
    );
  }
}

/// Lista de [SkeletonCard] para uso como placeholder de listas.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.itemCount = 3});

  /// Quantidade de cartões.
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final cards = [
      for (var i = 0; i < itemCount; i++)
        const Padding(
          padding: EdgeInsets.only(bottom: GranjexEspaco.md),
          child: SkeletonCard(),
        ),
    ];
    // Em telas baixas (ou com fonte grande) o esqueleto não pode estourar.
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight) return Column(children: cards);
        return ListView(physics: const NeverScrollableScrollPhysics(), children: cards);
      },
    );
  }
}

/// Grade de [SkeletonIndicator] com as mesmas colunas dos indicadores reais.
class SkeletonGrade extends StatelessWidget {
  const SkeletonGrade({super.key, this.itemCount = 6});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return GradeResponsiva(
      larguraMinima: 160,
      children: [for (var i = 0; i < itemCount; i++) const SkeletonIndicator()],
    );
  }
}

/// Esqueleto da tela inicial: resumo do dia (3 números) e cartões de lote.
class SkeletonDashboard extends StatelessWidget {
  const SkeletonDashboard({super.key, this.lotes = 2});

  final int lotes;

  @override
  Widget build(BuildContext context) {
    const resumo = ShimmerEffect(
      child: _Moldura(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [_Bloco(largura: 36, altura: 26), SizedBox(height: 6), _Bloco(largura: 70, altura: 12)],
        ),
      ),
    );
    return Column(
      key: const Key('skeleton_dashboard'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const GradeResponsiva(
          larguraMinima: 96,
          maximoColunas: 3,
          espaco: GranjexEspaco.sm,
          children: [resumo, resumo, resumo],
        ),
        const SizedBox(height: GranjexEspaco.xl),
        const ShimmerEffect(child: _Bloco(largura: 120, altura: 20)),
        const SizedBox(height: GranjexEspaco.md),
        GradeResponsiva(
          larguraMinima: 320,
          maximoColunas: 3,
          children: [for (var i = 0; i < lotes; i++) const SkeletonCard()],
        ),
      ],
    );
  }
}

/// Esqueleto da aba Resumo do lote: faixa de situação e grade de indicadores.
class SkeletonResumoLote extends StatelessWidget {
  const SkeletonResumoLote({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      key: Key('skeleton_resumo_lote'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ShimmerEffect(
          child: _Bloco(largura: double.infinity, altura: 44, raio: GranjexEspaco.raioMedio),
        ),
        SizedBox(height: GranjexEspaco.xl),
        SkeletonGrade(itemCount: 6),
      ],
    );
  }
}

/// Mensagem curta acima do esqueleto ("Carregando seus lotes…",
/// "Sincronizando dados… 3 de 8"). Se passar de [demora], acrescenta uma
/// explicação calma para não parecer travado.
class MensagemCarregando extends StatefulWidget {
  const MensagemCarregando({
    super.key,
    required this.mensagem,
    this.demora = const Duration(seconds: 6),
    this.textoDemora = 'Sinal fraco pode deixar mais lento. O que já está no aparelho continua disponível.',
  });

  final String mensagem;
  final Duration demora;
  final String textoDemora;

  @override
  State<MensagemCarregando> createState() => _MensagemCarregandoState();
}

class _MensagemCarregandoState extends State<MensagemCarregando> {
  Timer? _timer;
  bool _demorou = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.demora, () {
      if (mounted) setState(() => _demorou = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: GranjexEspaco.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: GranjexCores.verdeCampo),
                ),
                const SizedBox(width: GranjexEspaco.sm + 2),
                Expanded(
                  child: Text(
                    widget.mensagem,
                    key: const Key('mensagem_carregando'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: GranjexCores.cinzaTexto,
                    ),
                  ),
                ),
              ],
            ),
            if (_demorou)
              Padding(
                padding: const EdgeInsets.only(top: GranjexEspaco.xs, left: 28),
                child: Text(widget.textoDemora, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}
