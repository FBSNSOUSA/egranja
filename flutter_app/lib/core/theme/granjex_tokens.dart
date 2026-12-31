import 'package:flutter/material.dart';

/// Tokens da marca Granjex (fonte única: `brand/tokens.json`).
///
/// Contraste conferido por `brand/src/contraste.mjs` e por
/// `test/core/theme/granjex_theme_test.dart`.
abstract final class GranjexCores {
  // Marca
  static const verdeCampo = Color(0xFF1B6E3A); // primária
  static const verdeMata = Color(0xFF0E3B21); // pressionado, negativo
  static const verdeBroto = Color(0xFFE3F1E6); // superfície de destaque
  static const ambarCampanula =
      Color(0xFFF2A51A); // destaque (nunca texto sobre branco)
  static const ambarQueimado = Color(0xFF8F4A00); // âmbar para texto
  static const ambarClaro = Color(0xFFFFF1D6);
  // Neutros
  static const tinta = Color(0xFF17201B);
  static const cinzaTexto = Color(0xFF525D56);
  static const cinzaBorda = Color(0xFF7A847E); // borda de campo, 3,6:1
  static const linha = Color(0xFFD3DAD5); // só divisória decorativa
  static const papel = Color(0xFFF6F7F3);
  static const branco = Color(0xFFFFFFFF);
  // Estados: SEMPRE com ícone e texto, nunca só a cor.
  static const erro = Color(0xFFB42318);
  static const erroFundo = Color(0xFFFDECEA);
  static const info = Color(0xFF1D5FA6);
  static const infoFundo = Color(0xFFE7F0FA);
}

/// Famílias tipográficas embutidas (assets/fonts, SIL OFL 1.1).
abstract final class GranjexFontes {
  static const titulo = 'Barlow';
  static const texto = 'Inter';
  static const fallback = ['Roboto', 'Noto Sans', 'Arial'];
}

/// Textos fixos da marca.
abstract final class GranjexMarca {
  static const nome = 'Granjex';
  static const modulo = 'Granjex Corte';
  static const slogan = 'Funciona onde o sinal não chega.';
  static const apoio = 'Sua granja sob controle.';

  static const simbolo = 'assets/brand/granjex-simbolo.svg';
  static const simboloNegativo = 'assets/brand/granjex-simbolo-negativo.svg';
  static const simboloPequeno = 'assets/brand/granjex-simbolo-pequeno.svg';
  static const simboloPequenoNegativo =
      'assets/brand/granjex-simbolo-pequeno-negativo.svg';
  static const simboloMonoBranco =
      'assets/brand/granjex-simbolo-mono-branco.svg';
  static const horizontal = 'assets/brand/granjex-horizontal.svg';
  static const horizontalNegativo =
      'assets/brand/granjex-horizontal-negativo.svg';
  static const empilhado = 'assets/brand/granjex-empilhado.svg';
  static const empilhadoNegativo = 'assets/brand/granjex-empilhado-negativo.svg';
  static const seloCorte = 'assets/brand/granjex-corte.svg';
}

/// Estado de um indicador ou alerta. A cor nunca é a única pista: cada estado
/// tem ícone de forma diferente e um rótulo em texto.
enum GranjexEstado {
  ok(GranjexCores.verdeCampo, GranjexCores.verdeBroto, Icons.check_circle,
      'Dentro do esperado'),
  atencao(GranjexCores.ambarQueimado, GranjexCores.ambarClaro,
      Icons.warning_amber_rounded, 'Atenção'),
  critico(GranjexCores.erro, GranjexCores.erroFundo, Icons.cancel,
      'Fora do esperado'),
  info(GranjexCores.info, GranjexCores.infoFundo, Icons.info, 'Informação');

  const GranjexEstado(this.cor, this.fundo, this.icone, this.rotulo);
  final Color cor;
  final Color fundo;
  final IconData icone;
  final String rotulo;
}

/// Espaçamentos e raios da marca (múltiplos de 4).
abstract final class GranjexEspaco {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  static const raioPequeno = 8.0;
  static const raioMedio = 12.0;
  static const raioGrande = 16.0;

  /// Largura máxima de leitura de conteúdo no desktop (nada esticado).
  static const larguraConteudo = 1080.0;
  static const larguraFormulario = 640.0;

  /// Respiro no fim das listas de telas com botão flutuante (FAB de 56 px
  /// a 16 px da borda, mais folga): o último botão da lista nunca fica
  /// coberto quando a lista chega ao fim.
  static const rodapeFab = 112.0;
}
