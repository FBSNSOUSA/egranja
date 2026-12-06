import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/granjex_tokens.dart';

/// Símbolo, logotipo e slogan da Granjex (desenhos de `brand/logo`).
///
/// Os SVGs vêm embutidos em `assets/brand` (funcionam sem internet). O nome
/// em texto vai para a semântica, porque o logotipo é desenho.
class GranjexLogo extends StatelessWidget {
  const GranjexLogo({
    super.key,
    this.altura = 40,
    this.negativo = false,
    this.tipo = GranjexLogoTipo.horizontal,
  });

  /// Altura do desenho (o logotipo horizontal fica ~5,9 vezes mais largo).
  final double altura;

  /// Versão para fundo escuro (branco e âmbar).
  final bool negativo;
  final GranjexLogoTipo tipo;

  @override
  Widget build(BuildContext context) {
    final asset = switch (tipo) {
      GranjexLogoTipo.simbolo =>
        negativo ? GranjexMarca.simboloNegativo : GranjexMarca.simbolo,
      GranjexLogoTipo.simboloPequeno => negativo
          ? GranjexMarca.simboloPequenoNegativo
          : GranjexMarca.simboloPequeno,
      GranjexLogoTipo.simboloMonoBranco => GranjexMarca.simboloMonoBranco,
      GranjexLogoTipo.horizontal =>
        negativo ? GranjexMarca.horizontalNegativo : GranjexMarca.horizontal,
      GranjexLogoTipo.empilhado =>
        negativo ? GranjexMarca.empilhadoNegativo : GranjexMarca.empilhado,
    };
    return Semantics(
      label: GranjexMarca.nome,
      image: true,
      child: ExcludeSemantics(
        child: SvgPicture.asset(
          asset,
          height: altura,
          fit: BoxFit.contain,
          // Sem o asset (testes de widget sem bundle), não quebra a tela.
          errorBuilder: (_, _, _) => SizedBox(height: altura),
        ),
      ),
    );
  }
}

enum GranjexLogoTipo { simbolo, simboloPequeno, simboloMonoBranco, horizontal, empilhado }

/// Slogan e frase de apoio, na tipografia da marca.
class GranjexSlogan extends StatelessWidget {
  const GranjexSlogan({
    super.key,
    this.cor = GranjexCores.tinta,
    this.corApoio,
    this.alinhamento = TextAlign.center,
    this.tamanho = 20,
  });

  final Color cor;
  final Color? corApoio;
  final TextAlign alinhamento;
  final double tamanho;

  @override
  Widget build(BuildContext context) {
    final cross = switch (alinhamento) {
      TextAlign.left || TextAlign.start => CrossAxisAlignment.start,
      TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: cross,
      children: [
        Text(
          GranjexMarca.slogan,
          textAlign: alinhamento,
          style: TextStyle(
            fontFamily: GranjexFontes.titulo,
            fontSize: tamanho,
            fontWeight: FontWeight.w600,
            height: 1.2,
            color: cor,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          GranjexMarca.apoio,
          textAlign: alinhamento,
          style: TextStyle(
            fontFamily: GranjexFontes.texto,
            fontSize: 16,
            height: 1.35,
            color: corApoio ?? cor.withValues(alpha: 0.85),
          ),
        ),
      ],
    );
  }
}
