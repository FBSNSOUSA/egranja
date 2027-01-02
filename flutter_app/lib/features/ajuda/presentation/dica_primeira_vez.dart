import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';

/// Balão curto de boas-vindas no topo de um formulário do dia a dia (D143).
///
/// Aparece só enquanto o usuário não tocar em "Entendi"; depois não volta
/// (a menos que ele peça "Rever o tour" na Ajuda). Enquanto lê o
/// armazenamento não ocupa espaço: o formulário não pula.
class DicaPrimeiraVez extends ConsumerStatefulWidget {
  const DicaPrimeiraVez({super.key, required this.marca, required this.texto});

  /// Marca em [PrimeiroUsoStore] (ver [MarcaPrimeiroUso]).
  final String marca;

  /// Uma ou duas frases curtas, no imperativo e com o nome real do botão.
  final String texto;

  @override
  ConsumerState<DicaPrimeiraVez> createState() => _DicaPrimeiraVezState();
}

class _DicaPrimeiraVezState extends ConsumerState<DicaPrimeiraVez> {
  bool _mostrar = false;

  @override
  void initState() {
    super.initState();
    ref.read(primeiroUsoStoreProvider).visto(widget.marca).then((visto) {
      if (mounted && !visto) setState(() => _mostrar = true);
    });
  }

  void _fechar() {
    setState(() => _mostrar = false);
    ref.read(primeiroUsoStoreProvider).marcar(widget.marca);
  }

  @override
  Widget build(BuildContext context) {
    if (!_mostrar) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
      child: Semantics(
        container: true,
        label: 'Dica',
        child: Material(
          key: Key('dica_${widget.marca}'),
          color: GranjexCores.infoFundo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
            side: const BorderSide(color: GranjexCores.info),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(GranjexEspaco.md, GranjexEspaco.md, GranjexEspaco.sm, GranjexEspaco.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(Icons.lightbulb_outline, color: GranjexCores.info, size: 24),
                    ),
                    const SizedBox(width: GranjexEspaco.sm),
                    Expanded(
                      child: Text(widget.texto, style: theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.tinta)),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: Key('dica_${widget.marca}_ok'),
                    style: TextButton.styleFrom(minimumSize: const Size(64, 48), foregroundColor: GranjexCores.info),
                    onPressed: _fechar,
                    child: const Text('Entendi'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
