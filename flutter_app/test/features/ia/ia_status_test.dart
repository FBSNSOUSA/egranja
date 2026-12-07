import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/ia/presentation/providers/ia_status_provider.dart';

void main() {
  test('IAStatus lê consentimento_necessario da API', () {
    final st = IAStatus.fromJson({
      'disponivel': true,
      'provedores_externos': ['Google Gemini'],
      'limite_diario': 50,
      'usadas_hoje': 3,
      'ressalva': 'r',
      'consentimento_necessario': true,
    });
    expect(st.consentimentoNecessario, isTrue);
    expect(st.provedoresExternos, ['Google Gemini']);
  });

  test('sem o campo, não pede consentimento', () {
    expect(IAStatus.fromJson({'disponivel': true}).consentimentoNecessario, isFalse);
  });
}
