import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/lote_detail/domain/curva_padrao.dart';

/// A curva embutida no app tem que dar os mesmos valores do servidor
/// (`backend/internal/benchmark/data_test.go`, D23).
void main() {
  test('pontos semanais exatos e interpolação geométrica (mesmos valores do Go)', () {
    final cobb = CurvaPadrao.daLinhagem('Cobb 500')!;
    expect(cobb.pesoNoDia(0), 42);
    expect(cobb.pesoNoDia(35), 2348);
    expect(cobb.pesoNoDia(3), closeTo(82.334, 0.001));
    expect(cobb.pesoNoDia(10), closeTo(315.089, 0.001));
    expect(cobb.pesoNoDia(38), closeTo(2553.981, 0.001));
    expect(cobb.pesoNoDia(41), closeTo(2778.031, 0.001));
    expect(CurvaPadrao.daLinhagem('Ross 308')!.pesoNoDia(3), closeTo(81.454, 0.001));
  });

  test('extrapolação curta até o dia 56 e nulo fora da faixa', () {
    final cobb = CurvaPadrao.daLinhagem('cobb500')!;
    expect(cobb.pesoNoDia(55), closeTo(3891.429, 0.001));
    expect(cobb.pesoNoDia(57), isNull);
    expect(cobb.pesoNoDia(-1), isNull);
    expect(cobb.diaria(60), hasLength(57));
  });

  test('aceita variações de grafia e devolve nulo sem curva', () {
    expect(CurvaPadrao.daLinhagem(' COBB 500 ')?.linhagem, 'Cobb 500');
    expect(CurvaPadrao.daLinhagem('Hubbard'), isNull);
    expect(CurvaPadrao.daLinhagem(null), isNull);
    expect(CurvaPadrao.daLinhagem(''), isNull);
  });

  test('rótulo mostra a linhagem, o sexo da curva e o status', () {
    expect(CurvaPadrao.daLinhagem('Ross 308')!.rotulo, 'Ross 308 · curva mista · a validar');
  });

  test('idade na data conta dias de calendário desde o alojamento', () {
    expect(idadeNaData('2026-11-01', DateTime(2026, 11, 1, 23)), 0);
    expect(idadeNaData('2026-11-01T00:00:00Z', DateTime(2026, 12, 6)), 35);
    expect(idadeNaData('', DateTime(2026, 12, 6)), isNull);
  });
}
