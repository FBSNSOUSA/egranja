import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Entrada numérica pt-BR para os formulários. [UX-001]
///
/// Uso típico num `TextFormField`:
///
/// ```dart
/// TextFormField(
///   keyboardType: NumericInput.decimalKeyboard,
///   inputFormatters: NumericInput.decimal(decimalDigits: 2),
///   validator: Validators.decimal(min: 0, allowZero: false),
/// );
/// final kg = NumberUtils.parseDecimal(controller.text);
/// ```
class NumericInput {
  NumericInput._();

  /// Teclado numérico com separador decimal (no Android pt-BR é a vírgula).
  static const TextInputType decimalKeyboard =
      TextInputType.numberWithOptions(decimal: true);

  /// Teclado só com dígitos.
  static const TextInputType integerKeyboard = TextInputType.number;

  /// Formatadores para decimal com até [decimalDigits] casas.
  static List<TextInputFormatter> decimal({
    int decimalDigits = 3,
    bool allowNegative = false,
  }) =>
      [
        DecimalInputFormatter(
          decimalDigits: decimalDigits,
          allowNegative: allowNegative,
        ),
      ];

  /// Formatadores para inteiro (só dígitos).
  static List<TextInputFormatter> integer() =>
      [FilteringTextInputFormatter.digitsOnly];
}

/// Formatador de decimal pt-BR.
///
/// - Aceita dígitos e **um** separador decimal; o ponto digitado vira
///   vírgula (o usuário sempre vê "12,5").
/// - Limita as casas decimais a [decimalDigits].
/// - Com [allowNegative], aceita um "-" inicial (ex.: longitude).
/// - Qualquer outra tecla é ignorada (o texto anterior é mantido).
class DecimalInputFormatter extends TextInputFormatter {
  DecimalInputFormatter({this.decimalDigits = 3, this.allowNegative = false})
      : assert(decimalDigits >= 0);

  final int decimalDigits;
  final bool allowNegative;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text.replaceAll('.', ',');
    if (text.isEmpty) return newValue.copyWith(text: text);

    final sign = allowNegative ? '-?' : '';
    final decimals = decimalDigits == 0 ? '' : '(,\\d{0,$decimalDigits})?';
    final valid = RegExp('^$sign\\d*$decimals\$');
    if (!valid.hasMatch(text)) return oldValue;

    return TextEditingValue(
      text: text,
      selection: _clampSelection(newValue.selection, text.length),
      composing: TextRange.empty,
    );
  }

  static TextSelection _clampSelection(TextSelection s, int length) {
    int clamp(int v) => v < 0 ? length : (v > length ? length : v);
    return TextSelection(
      baseOffset: clamp(s.baseOffset),
      extentOffset: clamp(s.extentOffset),
    );
  }
}
