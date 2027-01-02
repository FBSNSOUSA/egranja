import 'package:flutter/material.dart';

import '../theme/granjex_tokens.dart';

/// Áreas seguras do Android (barra de navegação e de gestos).
///
/// Desde o Android 15 o app desenha de ponta a ponta (edge-to-edge): sem
/// cuidado, o botão flutuante e os botões fixos no rodapé ficam atrás dos
/// botões nativos (voltar, início, recentes). O [AppShell] já recorta a
/// parte de baixo para todas as telas autenticadas; os widgets daqui repetem
/// a conta sobre o `MediaQuery` local, que vale também fora do shell e em
/// testes. Como o [SafeArea] do shell zera o padding que consome, a soma
/// nunca conta a barra duas vezes.

/// Distância da borda de baixo para um botão flutuante: [base] mais a
/// altura da barra de navegação ainda não descontada (0 com o teclado
/// aberto, que já cobre a barra).
double margemInferiorSegura(BuildContext context, {double base = GranjexEspaco.lg}) =>
    base + MediaQuery.paddingOf(context).bottom;

/// Botão flutuante posicionado num [Stack], sempre acima da barra de
/// navegação do sistema. Use no lugar de `Positioned(bottom: 16, ...)`.
class FabPosicionado extends StatelessWidget {
  const FabPosicionado({
    super.key,
    required this.child,
    this.direita = GranjexEspaco.lg,
    this.esquerda,
    this.base = GranjexEspaco.lg,
  });

  final Widget child;
  final double? direita;
  final double? esquerda;

  /// Folga acima da área segura.
  final double base;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: esquerda == null ? direita : null,
      left: esquerda,
      bottom: margemInferiorSegura(context, base: base),
      child: child,
    );
  }
}

/// Faixa fixa no rodapé da tela (botão Salvar dos formulários): fundo
/// branco, sombra leve e o conteúdo sempre acima da barra de navegação.
class RodapeFixo extends StatelessWidget {
  const RodapeFixo({super.key, required this.child, this.larguraMaxima = GranjexEspaco.larguraFormulario});

  final Widget child;

  /// Largura máxima do conteúdo (centralizado no desktop).
  final double larguraMaxima;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const Key('rodape_fixo'),
      color: GranjexCores.branco,
      elevation: 6,
      shadowColor: GranjexCores.tinta.withValues(alpha: 0.25),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.sm, GranjexEspaco.lg, GranjexEspaco.md),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: larguraMaxima),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
