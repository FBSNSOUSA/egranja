import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/utils/number_utils.dart';

/// Teclado numérico de botões grandes (alvo de 72 dp) para o terminal.
///
/// [casasDecimais] 0 = só inteiros; maior que 0 mostra a vírgula. O texto
/// digitado sobe em [onChanged].
class TecladoNumerico extends StatelessWidget {
  const TecladoNumerico({
    super.key,
    required this.valor,
    required this.onChanged,
    this.casasDecimais = 0,
    this.mascarar = false,
    this.maxDigitos = 9,
  });

  final String valor;
  final ValueChanged<String> onChanged;
  final int casasDecimais;
  final bool mascarar;
  final int maxDigitos;

  void _digito(String d) {
    if (valor.replaceAll(',', '').length >= maxDigitos) return;
    if (casasDecimais > 0 && valor.contains(',') && valor.split(',')[1].length >= casasDecimais) return;
    // PIN aceita zeros à esquerda; número não (007 vira 7).
    final novo = mascarar ? '$valor$d' : (valor == '0' && d != '0' ? d : (valor == '0' ? '0' : '$valor$d'));
    onChanged(novo);
  }

  void _virgula() {
    if (casasDecimais == 0 || valor.contains(',')) return;
    onChanged(valor.isEmpty ? '0,' : '$valor,');
  }

  void _apagar() {
    if (valor.isNotEmpty) onChanged(valor.substring(0, valor.length - 1));
  }

  Widget _tecla(String rotulo, VoidCallback acao, {String? semantica, Key? chave, IconData? icone}) {
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Semantics(
        button: true,
        label: semantica ?? rotulo,
        child: SizedBox(
          width: 88,
          height: 72,
          child: FilledButton.tonal(
            key: chave,
            onPressed: acao,
            style: FilledButton.styleFrom(padding: EdgeInsets.zero),
            child: icone != null ? Icon(icone, size: 32) : Text(rotulo, style: const TextStyle(fontSize: 28)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final exibido = valor.isEmpty ? (mascarar ? '' : '0') : (mascarar ? '•' * valor.length : valor);
    // Em diálogos estreitos (celular), o teclado de 288 px encolhe por inteiro.
    return FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
      Semantics(
        label: mascarar ? 'PIN com ${valor.length} dígitos' : 'Valor digitado $exibido',
        child: Container(
          key: const Key('teclado_visor'),
          width: 288,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          alignment: Alignment.centerRight,
          decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(8)),
          child: Text(exibido, style: Theme.of(context).textTheme.displaySmall),
        ),
      ),
      const SizedBox(height: 8),
      for (final linha in const [
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
      ])
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final d in linha) _tecla(d, () => _digito(d), chave: Key('tecla_$d')),
        ]),
      Row(mainAxisSize: MainAxisSize.min, children: [
        casasDecimais > 0
            ? _tecla(',', _virgula, semantica: 'Vírgula', chave: const Key('tecla_virgula'))
            : const SizedBox(width: 96, height: 80),
        _tecla('0', () => _digito('0'), chave: const Key('tecla_0')),
        _tecla('<', _apagar, semantica: 'Apagar', chave: const Key('tecla_apagar'), icone: Icons.backspace_outlined),
      ]),
    ]));
  }
}

/// Valor decimal do texto do teclado (`null` se vazio ou inválido).
double? valorDoTeclado(String texto) => NumberUtils.parseDecimal(texto.endsWith(',') ? texto.substring(0, texto.length - 1) : texto);
