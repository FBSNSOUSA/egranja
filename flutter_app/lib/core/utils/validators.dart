import 'number_utils.dart';

/// Validadores de formulário reutilizáveis.
///
/// Cada função retorna `null` quando o valor é válido ou a mensagem de erro
/// (pt-BR) para o `TextFormField.validator`.
class Validators {
  Validators._();

  static const msgObrigatorio = 'Campo obrigatório';
  static const msgNumeroInvalido =
      'Número inválido. Use vírgula para decimais: 12,5';
  static const msgInteiroInvalido = 'Digite um número inteiro, sem vírgula';
  static const msgMaiorQueZero = 'Deve ser maior que zero';

  /// Valida que o campo não está vazio.
  static String? requiredField(String? value) {
    if (value == null || value.trim().isEmpty) return msgObrigatorio;
    return null;
  }

  /// Número positivo (> 0), aceitando vírgula ou ponto decimal.
  static String? positiveNumber(String? value) =>
      decimal(allowZero: false)(value);

  /// Número qualquer (inteiro ou decimal), aceitando vírgula ou ponto.
  static String? numericValue(String? value) =>
      decimal(allowNegative: true, allowZero: true)(value);

  /// Validador de decimal pt-BR. [UX-001]
  ///
  /// - [required]: vazio é erro; se `false`, vazio é válido.
  /// - [allowZero]/[allowNegative]: por padrão exige valor > 0.
  /// - [min]/[max]: limites inclusivos.
  /// - [unit]: sufixo das mensagens de limite (ex.: "kg").
  /// - [grouped]: campo com milhar (`NumericInput.grouped`/`money`), lido
  ///   com [NumberUtils.parseGrouped].
  static String? Function(String?) decimal({
    bool grouped = false,
    bool required = true,
    bool allowZero = false,
    bool allowNegative = false,
    double? min,
    double? max,
    String? unit,
  }) {
    return (String? value) {
      if (value == null || value.trim().isEmpty) {
        return required ? msgObrigatorio : null;
      }
      final number = grouped
          ? NumberUtils.parseGrouped(value)
          : NumberUtils.parseDecimal(value);
      if (number == null) return msgNumeroInvalido;
      return _checkRange(number,
          allowZero: allowZero,
          allowNegative: allowNegative,
          min: min,
          max: max,
          unit: unit);
    };
  }

  /// Validador de inteiro (aceita "29500" e "29.500").
  static String? Function(String?) integer({
    bool required = true,
    bool allowZero = false,
    int? min,
    int? max,
    String? unit,
  }) {
    return (String? value) {
      if (value == null || value.trim().isEmpty) {
        return required ? msgObrigatorio : null;
      }
      final number = NumberUtils.parseInt(value);
      if (number == null) return msgInteiroInvalido;
      return _checkRange(number.toDouble(),
          allowZero: allowZero,
          allowNegative: false,
          min: min?.toDouble(),
          max: max?.toDouble(),
          unit: unit,
          decimals: 0);
    };
  }

  static String? _checkRange(
    double number, {
    required bool allowZero,
    required bool allowNegative,
    double? min,
    double? max,
    String? unit,
    int decimals = 3,
  }) {
    final suffix = unit == null ? '' : ' $unit';
    String fmt(double v) =>
        decimals == 0 ? NumberUtils.formatInt(v) : NumberUtils.formatInput(v);
    if (!allowNegative && number < 0) {
      return allowZero ? 'Não pode ser negativo' : msgMaiorQueZero;
    }
    if (!allowZero && number == 0) return msgMaiorQueZero;
    if (min != null && number < min) return 'Mínimo: ${fmt(min)}$suffix';
    if (max != null && number > max) return 'Máximo: ${fmt(max)}$suffix';
    return null;
  }

  /// Comprimento mínimo.
  static String? Function(String?) minLength(int min) {
    return (String? value) {
      if (value == null || value.trim().isEmpty) return msgObrigatorio;
      if (value.trim().length < min) return 'Mínimo de $min caracteres';
      return null;
    };
  }

  /// Formato de e-mail simplificado.
  static String? email(String? value) {
    if (value == null || value.trim().isEmpty) return msgObrigatorio;
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(value.trim())) return 'E-mail inválido';
    return null;
  }
}
