import 'package:flutter/services.dart';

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

  /// Formatadores para valor com milhar pt-BR ("1.234,56").
  ///
  /// Use em dinheiro e em quantidades que passam de mil (kg entregues,
  /// litros). O ponto é sempre milhar (reagrupado a cada tecla) e a vírgula
  /// é o decimal. Leia com `NumberUtils.parseGrouped` e valide com
  /// `Validators.decimal(grouped: true)`.
  static List<TextInputFormatter> grouped({int decimalDigits = 2}) =>
      [GroupedDecimalInputFormatter(decimalDigits: decimalDigits)];

  /// Dinheiro em reais: milhar com ponto e duas casas com vírgula.
  static List<TextInputFormatter> money() => grouped(decimalDigits: 2);

  /// Quantidade inteira com milhar pt-BR ("24.624"): aves, pintos. Leia
  /// com `NumberUtils.parseInt` e valide com `Validators.integer`.
  static List<TextInputFormatter> quantidade() => grouped(decimalDigits: 0);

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

/// Formatador de valor com milhar pt-BR ("1.234,56").
///
/// Corrige o caso em que digitar "1.234,56" num campo de dinheiro virava
/// "1,23" (o [DecimalInputFormatter] troca o ponto por vírgula e depois
/// recusa a segunda vírgula). Os dígitos da parte inteira são reagrupados de
/// três em três a cada tecla, a vírgula abre as casas decimais (no máximo
/// [decimalDigits]) e o cursor mantém a posição em relação aos dígitos à
/// direita dele.
///
/// Ponto decimal: quem digita (ou cola) um ponto seguido de no máximo dois
/// dígitos, sem vírgula, quis decimal ("1500.75", "12.5"). O campo mostra o
/// que foi digitado, sem milhar ("1500.75"), e [NumberUtils.parseGrouped] lê
/// 1500,75. Se vier um terceiro dígito depois do ponto, ele era milhar e o
/// campo reagrupa ("1.234" → mil duzentos e trinta e quatro). Assim
/// "1500.75" nunca vira 150.075 e "1.234,56" digitado continua funcionando.
class GroupedDecimalInputFormatter extends TextInputFormatter {
  GroupedDecimalInputFormatter({this.decimalDigits = 2})
      : assert(decimalDigits >= 0);

  final int decimalDigits;

  static final _allowed = RegExp(r'^[\d.,]*$');

  /// Texto com ponto decimal pendente: um único ponto, sem vírgula, seguido
  /// de no máximo dois dígitos ("1500.", "1500.7", "12.34").
  static final _pendente = RegExp(r'^\d*\.\d{0,2}$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text.replaceAll(RegExp(r'[\s ]'), '');
    if (raw.isEmpty) return const TextEditingValue();
    if (!_allowed.hasMatch(raw)) return oldValue;

    final pontoDecimal = _pontoDecimal(oldValue, newValue, raw);
    if (pontoDecimal != null) return pontoDecimal;
    // vírgula depois de um ponto decimal: seriam dois separadores decimais
    if (raw.contains(',') && _pendente.hasMatch(oldValue.text)) {
      return oldValue;
    }

    final comma = raw.indexOf(',');
    if (comma != raw.lastIndexOf(',')) return oldValue; // duas vírgulas
    if (comma >= 0 && decimalDigits == 0) return oldValue;

    var intDigits =
        (comma >= 0 ? raw.substring(0, comma) : raw).replaceAll('.', '');
    final decDigits = comma >= 0 ? raw.substring(comma + 1) : '';
    if (decDigits.contains('.')) return oldValue; // ponto depois da vírgula
    if (decDigits.length > decimalDigits) return oldValue;

    intDigits = intDigits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (intDigits.isEmpty && comma >= 0) intDigits = '0';

    final text = _group(intDigits) + (comma >= 0 ? ',$decDigits' : '');

    // Cursor: mesma quantidade de dígitos/vírgula à direita dele.
    final right = newValue.text
        .substring(_cursor(newValue))
        .replaceAll(RegExp(r'[^\d,]'), '')
        .length;
    var offset = text.length;
    var seen = 0;
    while (offset > 0 && seen < right) {
      offset--;
      if (text[offset] != '.') seen++;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  /// Trata o ponto decimal digitado ou colado (ver a documentação da
  /// classe). Devolve `null` quando o texto não está nesse caso.
  TextEditingValue? _pontoDecimal(
    TextEditingValue oldValue,
    TextEditingValue newValue,
    String raw,
  ) {
    if (decimalDigits == 0 || raw.contains(',')) return null;
    final last = raw.lastIndexOf('.');
    if (last < 0) return null;
    final seg = raw.substring(last + 1);
    if (seg.length > 2 || !RegExp(r'^\d*$').hasMatch(seg)) return null;

    final antes = oldValue.text;
    final digitou = raw.length == antes.length + 1 &&
        raw.endsWith('.') &&
        raw.substring(0, raw.length - 1) == antes;
    final digitouNoMeio = !digitou &&
        newValue.text.length == antes.length + 1 &&
        '.'.allMatches(newValue.text).length ==
            '.'.allMatches(antes).length + 1 &&
        !_pendente.hasMatch(antes);
    final colou = newValue.text.length > antes.length + 1;
    if (!(_pendente.hasMatch(antes) || digitou || digitouNoMeio || colou)) {
      return null; // ex.: apagar o "4" de "1.234" não vira 1,23
    }

    var intDigits = raw.substring(0, last).replaceAll('.', '');
    intDigits = intDigits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (intDigits.isEmpty) intDigits = '0';
    final text = '$intDigits.$seg';

    // Cursor: mesma quantidade de dígitos (e do ponto decimal) à direita.
    final cursor = _cursor(newValue);
    final direita = newValue.text.substring(cursor);
    var right = direita.replaceAll(RegExp(r'\D'), '').length;
    if (cursor <= newValue.text.lastIndexOf('.')) right++;
    final offset = (text.length - right).clamp(0, text.length);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  static int _cursor(TextEditingValue v) {
    final sel = v.selection;
    return (sel.isValid ? sel.extentOffset : v.text.length)
        .clamp(0, v.text.length);
  }

  static String _group(String digits) {
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) b.write('.');
      b.write(digits[i]);
    }
    return b.toString();
  }
}
