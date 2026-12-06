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
      expect(NumberUtils.parseGrouped('12.34'), isNull);
      expect(NumberUtils.parseGrouped(r'R$ 1.234,56'), 1234.56);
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
}
