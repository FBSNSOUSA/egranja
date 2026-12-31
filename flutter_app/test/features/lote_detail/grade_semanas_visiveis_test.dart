import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/lote_detail/domain/ficha_mortalidade.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/ficha_widgets.dart';

void main() {
  final aloj = DateTime(2026, 1, 1);
  BaixaFicha baixa(int dia, int qtd) => (data: aloj.add(Duration(days: dia)), quantidade: qtd, grupo: GrupoFicha.ordem.first);

  group('Grade semanal só até a semana atual', () {
    test('lote no dia 10: semanas 01 e 02', () {
      final g = montarGradeMortalidade(aloj, 10000, [baixa(1, 7), baixa(8, 3)]);
      expect(g.semanas, hasLength(kSemanasFicha)); // a ficha impressa e o CSV seguem com 01 a 09
      expect(semanasVisiveis(g, aloj.add(const Duration(days: 10))).map((s) => s.semana), [1, 2]);
    });

    test('dia 7 ainda é a semana 01; no dia do alojamento também', () {
      final g = montarGradeMortalidade(aloj, 10000, const []);
      expect(semanasVisiveis(g, aloj.add(const Duration(days: 7))).map((s) => s.semana), [1]);
      expect(semanasVisiveis(g, aloj).map((s) => s.semana), [1]);
    });

    test('nunca corta semana com baixa (lançada adiante)', () {
      final g = montarGradeMortalidade(aloj, 10000, [baixa(30, 2)]);
      expect(semanasVisiveis(g, aloj.add(const Duration(days: 10))).map((s) => s.semana), [1, 2, 3, 4, 5]);
    });

    test('lote fechado no dia 40: até a semana 06; sem data, todas', () {
      final g = montarGradeMortalidade(aloj, 10000, [baixa(3, 1)]);
      expect(semanasVisiveis(g, aloj.add(const Duration(days: 40))), hasLength(6));
      expect(semanasVisiveis(g, null), hasLength(kSemanasFicha));
    });
  });
}
