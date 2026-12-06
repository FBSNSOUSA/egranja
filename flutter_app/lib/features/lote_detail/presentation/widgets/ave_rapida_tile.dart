import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';

/// Posição da ave em relação à faixa de uniformidade (±10% da média).
enum FaixaAve { dentro, abaixo, acima }

/// Ave pesada na pesagem ave a ave, em formato compacto (cabe várias por
/// linha): número, peso e o botão de remover. Tocar no peso abre a edição.
///
/// Alvos de toque de 48 dp; rótulo semântico "Ave N: X g".
class AveRapidaTile extends StatelessWidget {
  const AveRapidaTile({
    super.key,
    required this.posicao,
    required this.pesoG,
    required this.onRemove,
    this.onEdit,
    this.faixa = FaixaAve.dentro,
    this.habilitado = true,
  });

  final int posicao;
  final double pesoG;
  final VoidCallback onRemove;
  final VoidCallback? onEdit;
  final FaixaAve faixa;
  final bool habilitado;

  static String texto(int posicao, double pesoG) {
    final casas = pesoG == pesoG.roundToDouble() ? 0 : 1;
    return 'Ave $posicao: ${NumberUtils.formatDecimal(pesoG, casas)} g';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final casas = pesoG == pesoG.roundToDouble() ? 0 : 1;
    final peso = '${NumberUtils.formatDecimal(pesoG, casas)} g';
    final fora = faixa != FaixaAve.dentro;
    final descricaoFaixa = switch (faixa) {
      FaixaAve.dentro => '',
      FaixaAve.abaixo => ', abaixo da faixa de uniformidade',
      FaixaAve.acima => ', acima da faixa de uniformidade',
    };

    return Semantics(
      container: true,
      label: '${texto(posicao, pesoG)}$descricaoFaixa',
      child: Container(
        // Sem altura fixa: os filhos têm 48 dp e a borda soma por fora.
        decoration: BoxDecoration(
          color: fora ? GranjexCores.ambarClaro : theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno),
          border: Border.all(
            color: fora ? GranjexCores.ambarQueimado : theme.colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              key: Key('pesagem_ave_editar_$posicao'),
              onTap: habilitado ? onEdit : null,
              borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(GranjexEspaco.raioPequeno)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Padding(
                  padding: const EdgeInsets.only(left: GranjexEspaco.sm),
                  child: ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$posicao',
                            style: theme.textTheme.labelSmall),
                        const SizedBox(width: GranjexEspaco.xs + 2),
                        if (fora) ...[
                          Icon(
                            faixa == FaixaAve.abaixo
                                ? Icons.arrow_downward
                                : Icons.arrow_upward,
                            size: 16,
                            color: GranjexCores.ambarQueimado,
                          ),
                          const SizedBox(width: 2),
                        ],
                        Text(
                          peso,
                          style: theme.textTheme.titleSmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              key: Key('pesagem_ave_remover_$posicao'),
              constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
              padding: EdgeInsets.zero,
              tooltip: 'Remover ave $posicao',
              onPressed: habilitado ? onRemove : null,
              icon: const Icon(Icons.close, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
