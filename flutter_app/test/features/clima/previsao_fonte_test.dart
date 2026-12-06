import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/clima/domain/entities/previsao.dart';

void main() {
  group('PrevisaoResponse.fonte (atribuição devolvida pelo backend)', () {
    test('lê a fonte do fixture de desenvolvimento', () {
      final p = PrevisaoResponse.fromJson({
        'horaria': <dynamic>[],
        'diaria': <dynamic>[],
        'fonte': 'Dados simulados (desenvolvimento)',
      });
      expect(p.fonte, 'Dados simulados (desenvolvimento)');
    });

    test('fonte vazia ou ausente fica nula', () {
      expect(PrevisaoResponse.fromJson({'fonte': '  '}).fonte, isNull);
      expect(PrevisaoResponse.fromJson({}).fonte, isNull);
    });

    test('a cópia antiga (cache local) mantém a fonte', () {
      final p = PrevisaoResponse.fromJson({'fonte': 'Open-Meteo (CC BY 4.0)'});
      final antiga = p.comoAntiga();
      expect(antiga.stale, isTrue);
      expect(antiga.fonte, 'Open-Meteo (CC BY 4.0)');
    });
  });
}
