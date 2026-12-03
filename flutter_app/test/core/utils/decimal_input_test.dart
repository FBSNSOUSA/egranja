import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';

TextEditingValue _type(TextInputFormatter f, String oldText, String newText) {
  return f.formatEditUpdate(
    TextEditingValue(
        text: oldText, selection: TextSelection.collapsed(offset: oldText.length)),
    TextEditingValue(
        text: newText, selection: TextSelection.collapsed(offset: newText.length)),
  );
}

void main() {
  group('NumberUtils.parseDecimal [UX-001]', () {
    test('aceita virgula decimal', () {
      expect(NumberUtils.parseDecimal('12,5'), 12.5);
      expect(NumberUtils.parseDecimal('2,350'), 2.35);
      expect(NumberUtils.parseDecimal('0,85'), 0.85);
    });

    test('aceita ponto decimal (teclado sem virgula)', () {
      expect(NumberUtils.parseDecimal('12.5'), 12.5);
    });

    test('aceita inteiro, espacos e separador nas pontas', () {
      expect(NumberUtils.parseDecimal(' 12 '), 12);
      expect(NumberUtils.parseDecimal('12,'), 12);
      expect(NumberUtils.parseDecimal(',5'), 0.5);
      expect(NumberUtils.parseDecimal('-3,2'), -3.2);
    });

    test('aceita milhar pt-BR', () {
      expect(NumberUtils.parseDecimal('1.234,5'), 1234.5);
      expect(NumberUtils.parseDecimal('12.345.678'), 12345678);
      expect(NumberUtils.parseDecimal('1.234.567,89'), 1234567.89);
    });

    test('rejeita formatos ambiguos ou de outro locale', () {
      expect(NumberUtils.parseDecimal('1,234.5'), isNull);
      expect(NumberUtils.parseDecimal('1.2.3'), isNull);
      expect(NumberUtils.parseDecimal('12,5,1'), isNull);
      expect(NumberUtils.parseDecimal('12.34,5'), isNull);
      expect(NumberUtils.parseDecimal('abc'), isNull);
      expect(NumberUtils.parseDecimal('1e3'), isNull);
      expect(NumberUtils.parseDecimal(''), isNull);
      expect(NumberUtils.parseDecimal(null), isNull);
      expect(NumberUtils.parseDecimal(','), isNull);
    });
  });

  group('NumberUtils.parseInt', () {
    test('aceita digitos e milhar pt-BR', () {
      expect(NumberUtils.parseInt('29500'), 29500);
      expect(NumberUtils.parseInt('29.500'), 29500);
    });

    test('rejeita decimal, negativo e lixo', () {
      expect(NumberUtils.parseInt('12,5'), isNull);
      expect(NumberUtils.parseInt('-3'), isNull);
      expect(NumberUtils.parseInt('2.95'), isNull);
      expect(NumberUtils.parseInt(''), isNull);
    });
  });

  group('NumberUtils formatacao', () {
    test('formatInput usa virgula sem milhar nem zeros a direita', () {
      expect(NumberUtils.formatInput(12.5), '12,5');
      expect(NumberUtils.formatInput(3.0), '3');
      expect(NumberUtils.formatInput(1234.567), '1234,567');
      expect(NumberUtils.formatInput(null), '');
    });

    test('formatInt usa milhar pt-BR', () {
      expect(NumberUtils.formatInt(29500), '29.500');
      expect(NumberUtils.formatInt(150), '150');
    });

    test('formatPercentage com casas configuraveis', () {
      expect(NumberUtils.formatPercentage(1.666, decimals: 2), '1,67%');
      expect(NumberUtils.formatPercentage(2.0, decimals: 2), '2%');
    });

    test('round-trip formatInput → parseDecimal', () {
      for (final v in [0.5, 12.5, 2.35, 1234.567, 7.0]) {
        expect(NumberUtils.parseDecimal(NumberUtils.formatInput(v)), v);
      }
    });
  });

  group('DecimalInputFormatter', () {
    final f = DecimalInputFormatter(decimalDigits: 2);

    test('troca ponto por virgula', () {
      expect(_type(f, '12', '12.').text, '12,');
    });

    test('aceita digitos e uma virgula', () {
      expect(_type(f, '12', '12,5').text, '12,5');
    });

    test('rejeita segundo separador', () {
      expect(_type(f, '12,5', '12,5,').text, '12,5');
      expect(_type(f, '12,5', '12,5.').text, '12,5');
    });

    test('limita as casas decimais', () {
      expect(_type(f, '12,55', '12,555').text, '12,55');
    });

    test('rejeita letras e sinal quando nao permitido', () {
      expect(_type(f, '12', '12a').text, '12');
      expect(_type(f, '', '-').text, '');
    });

    test('aceita sinal quando permitido', () {
      final neg = DecimalInputFormatter(decimalDigits: 6, allowNegative: true);
      expect(_type(neg, '', '-').text, '-');
      expect(_type(neg, '-23', '-23.5').text, '-23,5');
    });

    test('sem casas decimais vira inteiro', () {
      final i = DecimalInputFormatter(decimalDigits: 0);
      expect(_type(i, '12', '12,').text, '12');
    });
  });

  group('Validators.decimal / integer', () {
    test('mensagem orienta o uso da virgula', () {
      expect(Validators.decimal()('1,234.5'), Validators.msgNumeroInvalido);
      expect(Validators.msgNumeroInvalido, contains('12,5'));
    });

    test('12,5 e valido; 0 e negativo nao, por padrao', () {
      final v = Validators.decimal();
      expect(v('12,5'), isNull);
      expect(v('0'), Validators.msgMaiorQueZero);
      expect(v('0,0'), Validators.msgMaiorQueZero);
    });

    test('allowZero aceita zero e rejeita negativo', () {
      final v = Validators.decimal(allowZero: true);
      expect(v('0'), isNull);
      expect(v('-1'), 'Não pode ser negativo');
    });

    test('limites min/max com unidade', () {
      final v = Validators.decimal(min: 0.5, max: 50, unit: 'kg');
      expect(v('0,4'), 'Mínimo: 0,5 kg');
      expect(v('50,1'), 'Máximo: 50 kg');
      expect(v('50'), isNull);
    });

    test('campo opcional vazio e valido', () {
      expect(Validators.decimal(required: false)(''), isNull);
      expect(Validators.decimal()(''), Validators.msgObrigatorio);
    });

    test('integer aceita milhar e rejeita virgula', () {
      final v = Validators.integer();
      expect(v('29.500'), isNull);
      expect(v('12,5'), Validators.msgInteiroInvalido);
      expect(v('0'), Validators.msgMaiorQueZero);
      expect(Validators.integer(max: 100)('101'), 'Máximo: 100');
    });
  });

  testWidgets('campo com o helper aceita "12,5" digitado (widget)',
      (tester) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.decimal(decimalDigits: 2),
            validator: Validators.decimal(),
          ),
        ),
      ),
    ));

    await tester.enterText(find.byType(TextFormField), '12.5');
    expect(controller.text, '12,5');
    expect(formKey.currentState!.validate(), isTrue);
    expect(NumberUtils.parseDecimal(controller.text), 12.5);
  });
}
