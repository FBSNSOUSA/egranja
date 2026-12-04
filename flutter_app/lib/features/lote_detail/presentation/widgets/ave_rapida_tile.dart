import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/utils/number_utils.dart';

/// Linha compacta de uma ave pesada pela entrada rápida da pesagem
/// (alvo de toque de 48 dp, rótulo semântico "Ave N: X g").
class AveRapidaTile extends StatelessWidget {
  const AveRapidaTile({
    super.key,
    required this.posicao,
    required this.pesoG,
    required this.onRemove,
  });

  final int posicao;
  final double pesoG;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final casas = pesoG == pesoG.roundToDouble() ? 0 : 1;
    final texto = 'Ave $posicao: ${NumberUtils.formatDecimal(pesoG, casas)} g';
    return Semantics(
      container: true,
      label: texto,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(child: ExcludeSemantics(child: Text(texto))),
            IconButton(
              key: Key('pesagem_ave_remover_$posicao'),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: 'Remover ave $posicao',
              onPressed: onRemove,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}
