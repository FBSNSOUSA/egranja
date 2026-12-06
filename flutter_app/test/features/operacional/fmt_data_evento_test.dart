import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/operacional/presentation/widgets/op_widgets.dart';

void main() {
  test('evento de dia inteiro (meia-noite UTC) mostra só a data, sem voltar um dia', () {
    expect(fmtDataEvento('2026-12-06T00:00:00Z'), '06/12/2026');
  });

  test('evento com hora mostra data e hora locais', () {
    final local = DateTime.utc(2026, 12, 6, 14, 30).toLocal();
    final esperado =
        '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year} '
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    expect(fmtDataEvento('2026-12-06T14:30:00Z'), esperado);
  });

  test('vazio e inválido', () {
    expect(fmtDataEvento(null), '-');
    expect(fmtDataEvento('xx'), 'xx');
  });
}
