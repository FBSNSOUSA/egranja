import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';

/// Digita [text] tecla por tecla, como o usuário faz, e devolve o que o
/// campo mostra no fim.
String _digitar(TextInputFormatter f, String text) {
  var value = TextEditingValue.empty;
  for (final ch in text.split('')) {
    final novo = value.text + ch;
    value = f.formatEditUpdate(
      value,
      TextEditingValue(
        text: novo,
        selection: TextSelection.collapsed(offset: novo.length),
      ),
    );
  }
  return value.text;
}

void main() {
  group('GroupedDecimalInputFormatter (dinheiro, milhar pt-BR)', () {
    final f = GroupedDecimalInputFormatter(decimalDigits: 2);

    test('"1.234,56" digitado tecla a tecla fica 1.234,56 (bug do 1,23)', () {
      expect(_digitar(f, '1.234,56'), '1.234,56');
      expect(NumberUtils.parseGrouped(_digitar(f, '1.234,56')), 1234.56);
    });

    test('agrupa sozinho quem digita sem ponto', () {
      expect(_digitar(f, '1234567,8'), '1.234.567,8');
      expect(_digitar(f, '1500'), '1.500');
      expect(NumberUtils.parseGrouped('1.500'), 1500);
    });

    test('vírgula inicial vira 0, e zeros à esquerda somem', () {
      expect(_digitar(f, ',5'), '0,5');
      expect(_digitar(f, '0012'), '12');
    });

    test('recusa terceira casa, segunda vírgula e letras', () {
      expect(_digitar(f, '12,345'), '12,34');
      expect(_digitar(f, '12,3,4'), '12,34');
      expect(_digitar(f, '12a'), '12');
    });

    test('apagar o meio reagrupa e mantém o cursor', () {
      // "1.234" com o cursor depois do "2"; apaga o "2" -> "134".
      final r = f.formatEditUpdate(
        const TextEditingValue(
          text: '1.234',
          selection: TextSelection.collapsed(offset: 3),
        ),
        const TextEditingValue(
          text: '1.34',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      expect(r.text, '134');
      expect(r.selection.baseOffset, 1);
    });

    test('formatGroupedInput preenche o campo de edição', () {
      expect(NumberUtils.formatGroupedInput(1234.5), '1.234,5');
      expect(NumberUtils.formatGroupedInput(70000), '70.000');
    });

    test('parseGrouped recusa formato de outro locale', () {
      expect(NumberUtils.parseGrouped('1,234.56'), isNull);
      expect(NumberUtils.parseGrouped('1.234.5'), isNull);
      expect(NumberUtils.parseGrouped('12.345.67'), isNull);
      expect(NumberUtils.parseGrouped(r'R$ 1.234,56'), 1234.56);
    });

    test('ponto decimal digitado: "1500.75" vira 1500,75, nunca 150.075', () {
      expect(_digitar(f, '1500.75'), '1500.75');
      expect(NumberUtils.parseGrouped(_digitar(f, '1500.75')), 1500.75);
      expect(_digitar(f, '12.5'), '12.5');
      expect(NumberUtils.parseGrouped(_digitar(f, '12.5')), 12.5);
      expect(NumberUtils.parseGrouped(_digitar(f, '1500.')), 1500);
      expect(NumberUtils.parseGrouped('0.5'), 0.5);
    });

    test('três dígitos depois do ponto: era milhar e reagrupa', () {
      expect(_digitar(f, '1.234'), '1.234');
      expect(_digitar(f, '1.234.567'), '1.234.567');
      expect(NumberUtils.parseGrouped(_digitar(f, '1.234.567')), 1234567);
      expect(NumberUtils.parseGrouped('1.500'), 1500);
    });

    test('ponto decimal e depois vírgula: a vírgula é recusada', () {
      expect(_digitar(f, '12.5,3'), '12.53');
    });

    test('apagar um dígito de "1.234" não vira decimal', () {
      final r = f.formatEditUpdate(
        const TextEditingValue(
          text: '1.234',
          selection: TextSelection.collapsed(offset: 5),
        ),
        const TextEditingValue(
          text: '1.23',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      expect(r.text, '123');
    });

    test('colar "1500.75" lê decimal; colar "1.500" lê milhar', () {
      TextEditingValue colar(String t) => f.formatEditUpdate(
            TextEditingValue.empty,
            TextEditingValue(
              text: t,
              selection: TextSelection.collapsed(offset: t.length),
            ),
          );
      expect(colar('1500.75').text, '1500.75');
      expect(colar('1.500').text, '1.500');
      expect(colar('1.234,56').text, '1.234,56');
    });

    test('campo sem casas decimais: ponto é sempre milhar', () {
      final inteiro = GroupedDecimalInputFormatter(decimalDigits: 0);
      expect(_digitar(inteiro, '1.500'), '1.500');
      expect(_digitar(inteiro, '15.0'), '150');
    });
  });

  testWidgets('campo de dinheiro aceita "1.234,56" (widget)', (tester) async {
    final controller = TextEditingController();
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.money(),
            validator: Validators.decimal(grouped: true),
          ),
        ),
      ),
    ));

    await tester.enterText(find.byType(TextFormField), '1.234,56');
    expect(controller.text, '1.234,56');
    expect(formKey.currentState!.validate(), isTrue);
    expect(NumberUtils.parseGrouped(controller.text), 1234.56);
  });

  testWidgets('campo de água (litros) aceita "1500.75" e "1.500,75"',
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
            inputFormatters: NumericInput.grouped(decimalDigits: 2),
            validator: Validators.decimal(grouped: true, unit: 'L'),
          ),
        ),
      ),
    ));

    for (final digitado in ['1500.75', '1.500,75', '1500,75']) {
      controller.clear();
      await tester.enterText(find.byType(TextFormField), digitado);
      expect(formKey.currentState!.validate(), isTrue, reason: digitado);
      expect(NumberUtils.parseGrouped(controller.text), 1500.75,
          reason: digitado);
    }
  });
}
