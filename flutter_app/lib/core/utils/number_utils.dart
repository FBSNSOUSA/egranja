import 'package:intl/intl.dart';

/// Formatação e leitura de números no padrão brasileiro.
///
/// Locale `pt_BR`: vírgula decimal e ponto de milhar. Toda entrada numérica
/// digitada pelo usuário passa por [parseDecimal]/[parseInt], e todo número
/// exibido passa pelos `format*` (nunca `toStringAsFixed` na UI). [UX-001,
/// UX-003]
class NumberUtils {
  NumberUtils._();

  static final _currencyFormat = NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$',
    decimalDigits: 2,
  );

  static final _intFormat = NumberFormat.decimalPattern('pt_BR');

  // ── Leitura (entrada do usuário) ─────────────────────────────────────

  /// Decimal com um único separador: "12,5", "12.5", "12", ",5", "12,".
  static final _simpleDecimal = RegExp(r'^-?(\d+[.,]?\d*|[.,]\d+)$');

  /// Decimal pt-BR com milhar: "1.234,5", "12.345.678", "1.234".
  static final _groupedDecimal = RegExp(r'^-?\d{1,3}(\.\d{3})+(,\d*)?$');

  /// Lê um decimal digitado em pt-BR.
  ///
  /// Aceita vírgula **ou** ponto como separador decimal quando há um único
  /// separador ("12,5" e "12.5" → 12.5) e o formato com milhar pt-BR
  /// ("1.234,5" → 1234.5). Rejeita formatos ambíguos ou de outro locale
  /// ("1,234.5", "1.2.3", "12,5,1") e devolve `null`.
  ///
  /// Observação: com um único ponto e três casas ("1.500") vale a regra do
  /// separador único (1,5). O [DecimalInputFormatter] troca o ponto por
  /// vírgula enquanto o usuário digita, então a tela mostra "1,500".
  static double? parseDecimal(String? input) {
    if (input == null) return null;
    final s = input.replaceAll(RegExp(r'[\s ]'), '');
    if (s.isEmpty || s == '-') return null;

    if (_simpleDecimal.hasMatch(s)) {
      return double.tryParse(s.replaceAll(',', '.'));
    }
    if (_groupedDecimal.hasMatch(s)) {
      return double.tryParse(s.replaceAll('.', '').replaceAll(',', '.'));
    }
    return null;
  }

  /// Lê um valor com milhar pt-BR, no formato que os campos de
  /// `NumericInput.grouped`/`NumericInput.money` mostram: o ponto é milhar e
  /// a vírgula é decimal ("1.234,56" → 1234.56; "1.234" → 1234;
  /// "12,5" → 12.5). Um único ponto sem milhar antes e com no máximo duas
  /// casas depois é decimal, como o campo mostra quem digita ponto
  /// ("1500.75" → 1500.75; "12.5" → 12.5; mas "1.500" → 1500). Devolve
  /// `null` fora desses formatos.
  static double? parseGrouped(String? input) {
    if (input == null) return null;
    final s = input
        .replaceAll(RegExp(r'[\s ]'), '')
        .replaceAll(r'R$', '');
    if (s.isEmpty) return null;
    final ponto = RegExp(r'^-?(\d+)\.(\d{0,2})$').firstMatch(s);
    if (ponto != null) {
      return double.tryParse('${s.startsWith('-') ? '-' : ''}'
          '${ponto.group(1)}.${ponto.group(2)!.isEmpty ? '0' : ponto.group(2)}');
    }
    final ok = RegExp(r'^-?(\d{1,3}(\.\d{3})+|\d+)(,\d*)?$').hasMatch(s) ||
        RegExp(r'^-?,\d+$').hasMatch(s);
    if (!ok) return null;
    return double.tryParse(s.replaceAll('.', '').replaceAll(',', '.'));
  }

  /// Valor para preencher um campo de `NumericInput.grouped`: milhar com
  /// ponto e vírgula decimal, sem zeros à direita (1234.5 → "1.234,5").
  static String formatGroupedInput(num? value, {int maxDecimals = 2}) {
    if (value == null) return '';
    final pattern = maxDecimals > 0 ? '#,##0.${'#' * maxDecimals}' : '#,##0';
    return NumberFormat(pattern, 'pt_BR').format(value);
  }

  /// Lê um inteiro não negativo digitado em pt-BR ("29500" ou "29.500").
  static int? parseInt(String? input) {
    if (input == null) return null;
    final s = input.replaceAll(RegExp(r'[\s ]'), '');
    if (RegExp(r'^\d+$').hasMatch(s)) return int.tryParse(s);
    if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
      return int.tryParse(s.replaceAll('.', ''));
    }
    return null;
  }

  /// Valor para preencher um campo de edição: vírgula decimal, sem milhar
  /// e sem zeros à direita (12.5 → "12,5"; 3.0 → "3").
  static String formatInput(num? value, {int maxDecimals = 3}) {
    if (value == null) return '';
    final pattern = maxDecimals > 0 ? '0.${'#' * maxDecimals}' : '0';
    return NumberFormat(pattern, 'pt_BR').format(value);
  }

  // ── Exibição ─────────────────────────────────────────────────────────

  /// Inteiro com milhar: 29500 → "29.500".
  static String formatInt(num value) => _intFormat.format(value.round());

  /// Peso em gramas ou quilogramas: 850 → "850 g"; 2450 → "2,45 kg".
  static String formatWeight(double grams) {
    if (grams < 1000) {
      return '${formatDecimal(grams, 0)} g';
    }
    final kg = grams / 1000;
    final formatted = NumberFormat('#,##0.##', 'pt_BR').format(kg);
    return '$formatted kg';
  }

  /// Porcentagem sem zeros à direita: 3.5 → "3,5%"; 10 → "10%";
  /// `formatPercentage(1.666, decimals: 2)` → "1,67%".
  static String formatPercentage(double value, {int decimals = 1}) {
    final pattern = decimals > 0 ? '#,##0.${'#' * decimals}' : '#,##0';
    return '${NumberFormat(pattern, 'pt_BR').format(value)}%';
  }

  /// Valor em reais: 1500 → "R$ 1.500,00".
  static String formatCurrency(double value) {
    return _currencyFormat.format(value);
  }

  /// Decimal com casas fixas: `formatDecimal(1234.567, 2)` → "1.234,57".
  static String formatDecimal(double value, int decimals) {
    final pattern = StringBuffer('#,##0');
    if (decimals > 0) {
      pattern.write('.');
      pattern.write('0' * decimals);
    }
    final formatter = NumberFormat(pattern.toString(), 'pt_BR');
    return formatter.format(value);
  }

  /// "1 lote" / "2 lotes": usa o singular só quando a quantidade é 1.
  static String pluralizar(int n, String singular, String plural) => n == 1 ? singular : plural;
}
