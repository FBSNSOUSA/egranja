import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos.dart';

/// Rótulo do botão que leva ao próximo passo.
String rotuloBotaoPasso(PassoInicial p) => switch (p) {
  PassoInicial.granja => 'Cadastrar minha granja',
  PassoInicial.galpao => 'Cadastrar meu galpão',
  PassoInicial.lote => 'Colocar o primeiro lote',
};

/// Cartão "Vamos começar" do início (D143): os três passos com o que já está
/// feito marcado e um botão grande para o próximo.
class AssistenteComecarCard extends StatelessWidget {
  const AssistenteComecarCard({super.key, required this.progresso});

  final ProgressoPrimeiroUso progresso;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final proximo = progresso.proximo;
    return Material(
      key: const Key('assistente_comecar'),
      color: GranjexCores.branco,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
        side: const BorderSide(color: GranjexCores.linha),
      ),
      child: Padding(
        padding: const EdgeInsets.all(GranjexEspaco.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Vamos começar',
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: GranjexCores.tinta),
            ),
            // Fonte grande: sem a frase de apoio (o botão fica à vista).
            if (MediaQuery.textScalerOf(context).scale(100) <= 125) ...[
              const SizedBox(height: GranjexEspaco.xs),
              Text(
                'Três passos e você já pode registrar o dia a dia.',
                style: theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.cinzaTexto),
              ),
            ],
            const SizedBox(height: GranjexEspaco.lg),
            for (final p in PassoInicial.values) _LinhaPasso(passo: p, feito: progresso.feito(p), atual: p == proximo),
            if (proximo != null) ...[
              const SizedBox(height: GranjexEspaco.md),
              FilledButton.icon(
                key: const Key('assistente_comecar_botao'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 56),
                  textStyle: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                onPressed: () => context.pushNamed(RouteNames.primeirosPassos),
                icon: const Icon(Icons.arrow_forward),
                label: Text(rotuloBotaoPasso(proximo)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LinhaPasso extends StatelessWidget {
  const _LinhaPasso({required this.passo, required this.feito, required this.atual});

  final PassoInicial passo;
  final bool feito;
  final bool atual;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final numero = passo.index + 1;
    return Padding(
      key: Key('passo_${passo.name}_${feito ? 'feito' : 'falta'}'),
      padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
      child: Semantics(
        label: '${tituloPasso(passo)}: ${feito ? 'pronto' : 'falta fazer'}',
        excludeSemantics: true,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: feito ? GranjexCores.verdeCampo : (atual ? GranjexCores.verdeBroto : GranjexCores.papel),
                border: feito
                    ? null
                    : Border.all(color: atual ? GranjexCores.verdeCampo : GranjexCores.cinzaBorda, width: 2),
              ),
              child: feito
                  ? const Icon(Icons.check, color: GranjexCores.branco, size: 22)
                  : FittedBox(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Text(
                          '$numero',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: atual ? GranjexCores.verdeMata : GranjexCores.cinzaTexto,
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: GranjexEspaco.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tituloPasso(passo),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: feito ? GranjexCores.cinzaTexto : GranjexCores.tinta,
                      decoration: feito ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  // Fonte grande: a dica só no passo da vez (o botão verde
                  // continua à vista sem rolar).
                  if (atual || MediaQuery.textScalerOf(context).scale(100) <= 125)
                    Text(
                      feito ? 'Pronto' : dicaPasso(passo),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: feito ? GranjexCores.verdeCampo : GranjexCores.cinzaTexto,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
