import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/rastreabilidade/data/trilha_api.dart';
import 'package:egranja_flutter/features/rastreabilidade/domain/trilha_models.dart';
import 'package:egranja_flutter/features/rastreabilidade/presentation/providers/trilha_provider.dart';
import 'package:egranja_flutter/features/rastreabilidade/presentation/screens/trilha_auditoria_screen.dart';

class MockTrilhaApi extends Mock implements TrilhaApi {}

Widget _app(MockTrilhaApi api) => ProviderScope(
      overrides: [trilhaApiProvider.overrideWithValue(api)],
      child: const MaterialApp(home: Scaffold(body: TrilhaConteudo(loteId: 'l1'))),
    );

TrilhaCadeia _cadeia({bool integra = true}) => TrilhaCadeia(
      integra: integra,
      totalElos: 2,
      cadeia: [
        EloTrilha(seq: 1, evento: 'alojamento', hashAtual: 'a' * 64, criadoEm: DateTime.utc(2026, 3, 1, 10)),
        EloTrilha(seq: 2, evento: 'mortalidade', hashAtual: 'b' * 64, criadoEm: DateTime.utc(2026, 3, 2, 10)),
      ],
    );

const _cert = CertificadoTrilha(
  integra: true,
  totalEventos: 2,
  hashRaiz: 'aaa',
  hashFinal: 'bbb',
  ancoraExterna: false,
  resumo: {'alojamento': 1, 'mortalidade': 1},
  garantias: ['Cada evento tem um SHA-256 encadeado.'],
  limitacoes: ['Nao e uma ancora externa.'],
);

void main() {
  test('modelos leem a verificacao e o certificado da API', () {
    final v = TrilhaVerificacao.fromJson({
      'integra': false,
      'total_elos': 3,
      'verificado_em': '2026-03-05T10:00:00Z',
      'problemas': [
        {'seq': 2, 'evento': 'mortalidade', 'codigo': 'HASH_DIVERGENTE', 'mensagem': 'alterado'}
      ],
    });
    expect(v.integra, isFalse);
    expect(v.problemas.single.codigo, 'HASH_DIVERGENTE');

    final c = CertificadoTrilha.fromJson({
      'integra': true,
      'total_eventos': 2,
      'hash_raiz': 'a',
      'hash_final': 'b',
      'ancora_externa': false,
      'resumo': {'x': 2},
      'garantias': ['g'],
      'limitacoes': ['l'],
    });
    expect(c.ancoraExterna, isFalse);
    expect(c.resumo['x'], 2);
    expect(EloTrilha(seq: 1, evento: 'e', hashAtual: 'a' * 64, criadoEm: null).hashCurto, 'aaaaaaaaaaaa...');
  });

  group('TrilhaConteudo', () {
    late MockTrilhaApi api;

    setUp(() {
      api = MockTrilhaApi();
      when(() => api.certificado('l1')).thenAnswer((_) async => _cert);
    });

    testWidgets('lista os elos e o certificado com garantias e limitacoes', (tester) async {
      when(() => api.fetchCadeia('l1')).thenAnswer((_) async => _cadeia());
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('trilha_integra')), findsOneWidget);
      expect(find.byKey(const Key('elo_1')), findsOneWidget);
      expect(find.byKey(const Key('elo_2')), findsOneWidget);
      expect(find.text('alojamento'), findsOneWidget);
      expect(find.byKey(const Key('trilha_certificado')), findsOneWidget);
      expect(find.text('Cada evento tem um SHA-256 encadeado.'), findsOneWidget);
      expect(find.text('Nao e uma ancora externa.'), findsOneWidget);
      expect(find.textContaining('ancora externa: nao'), findsOneWidget);
    });

    testWidgets('verificar agora mostra os problemas quando a trilha foi adulterada', (tester) async {
      when(() => api.fetchCadeia('l1')).thenAnswer((_) async => _cadeia());
      when(() => api.verificar('l1')).thenAnswer((_) async => TrilhaVerificacao(
            integra: false,
            totalElos: 2,
            verificadoEm: DateTime.utc(2026, 3, 5, 10),
            problemas: const [
              ProblemaTrilha(seq: 2, evento: 'mortalidade', codigo: 'HASH_DIVERGENTE', mensagem: 'O SHA-256 recalculado difere do gravado.'),
            ],
          ));
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trilha_integra')), findsOneWidget);

      await tester.tap(find.byKey(const Key('trilha_verificar')));
      await tester.pumpAndSettle();

      verify(() => api.verificar('l1')).called(1);
      expect(find.byKey(const Key('trilha_comprometida')), findsOneWidget);
      expect(find.byKey(const Key('trilha_integra')), findsNothing);
      expect(find.byKey(const Key('problema_2_HASH_DIVERGENTE')), findsOneWidget);
      expect(find.textContaining('O SHA-256 recalculado difere do gravado.'), findsOneWidget);
    });

    testWidgets('trilha comprometida desde o carregamento', (tester) async {
      when(() => api.fetchCadeia('l1')).thenAnswer((_) async => _cadeia(integra: false));
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trilha_comprometida')), findsOneWidget);
    });

    testWidgets('erro na verificacao mostra a mensagem', (tester) async {
      when(() => api.fetchCadeia('l1')).thenAnswer((_) async => _cadeia());
      when(() => api.verificar('l1')).thenThrow(const NetworkException());
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('trilha_verificar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trilha_erro')), findsOneWidget);
    });

    testWidgets('lote sem eventos mostra vazio e sem certificado', (tester) async {
      when(() => api.fetchCadeia('l1')).thenAnswer((_) async => const TrilhaCadeia(integra: true, totalElos: 0, cadeia: []));
      when(() => api.certificado('l1')).thenAnswer((_) async => null);
      await tester.pumpWidget(_app(api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('trilha_vazia')), findsOneWidget);
      expect(find.byKey(const Key('trilha_certificado')), findsNothing);
    });
  });
}
