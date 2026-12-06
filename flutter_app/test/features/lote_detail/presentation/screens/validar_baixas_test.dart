import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';

void main() {
  group('validarBaixas', () {
    test('vazio e zero sao recusados', () {
      expect(validarBaixas('', 1000), 'Campo obrigatório');
      expect(validarBaixas('0', 1000), 'Deve ser maior que zero');
    });

    test('maior que as aves vivas e recusado com numeros em pt-BR', () {
      expect(validarBaixas('5000', 1000), 'Baixas (5.000) maiores que as aves vivas (1.000)');
    });

    test('ate o total de aves vivas e aceito', () {
      expect(validarBaixas('1000', 1000), isNull);
      expect(validarBaixas('7', 1000), isNull);
    });

    test('sem aves vivas conhecidas (offline) o servidor decide', () {
      expect(validarBaixas('5000', null), isNull);
    });
  });
}
