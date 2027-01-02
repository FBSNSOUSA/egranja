import 'package:flutter/material.dart';

import '../theme/granjex_tokens.dart';

/// Centraliza o conteúdo e limita a largura no desktop (nada esticado de
/// ponta a ponta numa tela de 1280 px). No celular ocupa a largura toda.
class LarguraConteudo extends StatelessWidget {
  const LarguraConteudo({super.key, required this.child, this.larguraMaxima = GranjexEspaco.larguraConteudo});

  final Widget child;
  final double larguraMaxima;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: larguraMaxima),
        child: child,
      ),
    );
  }
}

/// Quantas colunas cabem em [largura] sem que cada célula fique menor que
/// [larguraMinima] (limitado a [maximo]).
int colunasPara(double largura, {double larguraMinima = 160, double espaco = GranjexEspaco.md, int maximo = 4}) {
  if (!largura.isFinite || largura <= 0) return 1;
  final n = ((largura + espaco) / (larguraMinima + espaco)).floor();
  return n.clamp(1, maximo);
}

/// Grade de cartões com colunas pela largura disponível e linhas de mesma
/// altura (o cartão mais alto da linha manda). Diferente de um
/// `GridView` com altura fixa, o texto nunca é cortado; diferente de um
/// `Wrap`, os cartões da mesma linha ficam alinhados.
class GradeResponsiva extends StatelessWidget {
  const GradeResponsiva({
    super.key,
    required this.children,
    this.larguraMinima = 160,
    this.maximoColunas = 4,
    this.espaco = GranjexEspaco.md,
  });

  final List<Widget> children;

  /// Largura mínima de cada célula; abaixo disso cai uma coluna.
  final double larguraMinima;
  final int maximoColunas;
  final double espaco;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final colunas = colunasPara(
          constraints.maxWidth,
          larguraMinima: larguraMinima,
          espaco: espaco,
          maximo: maximoColunas,
        );
        final linhas = <Widget>[];
        for (var i = 0; i < children.length; i += colunas) {
          final celulas = <Widget>[];
          for (var c = 0; c < colunas; c++) {
            if (c > 0) celulas.add(SizedBox(width: espaco));
            final idx = i + c;
            celulas.add(Expanded(child: idx < children.length ? children[idx] : const SizedBox.shrink()));
          }
          if (linhas.isNotEmpty) linhas.add(SizedBox(height: espaco));
          linhas.add(
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: celulas),
            ),
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: linhas);
      },
    );
  }
}

/// Título curto de seção (Barlow), com ação opcional à direita.
class TituloSecao extends StatelessWidget {
  const TituloSecao(this.texto, {super.key, this.trailing, this.subtitulo});

  final String texto;
  final Widget? trailing;

  /// Linha curta abaixo do título (ex.: o lote das ações do dia).
  final String? subtitulo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
      child: Row(
        children: [
          Expanded(
            child: subtitulo == null
                ? Semantics(header: true, child: Text(texto, style: theme.textTheme.titleLarge))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(header: true, child: Text(texto, style: theme.textTheme.titleLarge)),
                      Text(subtitulo!, style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.cinzaTexto)),
                    ],
                  ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Selo de estado: ícone de forma própria + texto, nunca só a cor.
class EstadoSelo extends StatelessWidget {
  const EstadoSelo({super.key, required this.estado, this.texto, this.compacto = false});

  final GranjexEstado estado;

  /// Texto no lugar do rótulo padrão do estado.
  final String? texto;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compacto ? 6 : GranjexEspaco.sm,
        vertical: compacto ? 2 : GranjexEspaco.xs,
      ),
      decoration: BoxDecoration(color: estado.fundo, borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(estado.icone, size: compacto ? 16 : 18, color: estado.cor),
          const SizedBox(width: GranjexEspaco.xs),
          Flexible(
            child: Text(
              texto ?? estado.rotulo,
              style: theme.textTheme.bodySmall?.copyWith(color: estado.cor, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
