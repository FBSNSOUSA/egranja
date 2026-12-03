import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/agua.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/racao.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_consumo_agua_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_consumo_screen.dart';

class MockApiClient extends Mock implements ApiClient {}

/// Widget tests dos formularios de registro diario com virgula decimal.
/// [UX-001] "12,5" precisa chegar a API como 12.5. [SYNC-001] Sem rede, a tela
/// precisa dizer que NAO salvou.
void main() {
  late MockApiClient api;

  setUp(() {
    api = MockApiClient();
    when(() => api.apiGet<List<RecebimentoRacao>>(any(),
            queryParams: any(named: 'queryParams'),
            fromJson: any(named: 'fromJson')))
        .thenAnswer((_) async => const SuccessResponse(data: []));
    when(() => api.apiGet<List<ConsumoRacao>>(any(),
            queryParams: any(named: 'queryParams'),
            fromJson: any(named: 'fromJson')))
        .thenAnswer((_) async => const SuccessResponse(data: []));
    when(() => api.apiGet<List<ConsumoAgua>>(any(),
            queryParams: any(named: 'queryParams'),
            fromJson: any(named: 'fromJson')))
        .thenAnswer((_) async => const SuccessResponse(data: []));
  });

  Future<void> pump(WidgetTester tester, Widget form) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(home: Scaffold(body: form)),
    ));
    await tester.pump();
  }

  Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText?.startsWith(label) == true);

  testWidgets('consumo de racao: "12,5" kg vai como 12.5', (tester) async {
    when(() => api.apiPost<ConsumoRacao>(any(),
            data: any(named: 'data'), fromJson: any(named: 'fromJson')))
        .thenThrow(const NetworkException());

    await pump(tester, const NovoConsumoScreen(loteId: 'lote-1'));

    await tester.enterText(field('Quantidade'), '12,5');
    await tester.tap(find.text('Salvar Consumo'));
    await tester.pumpAndSettle();

    // Validacao aceitou a virgula (antes: "Quantidade invalida").
    expect(find.textContaining('inválid'), findsNothing);
    final data = verify(() => api.apiPost<ConsumoRacao>(
          '/lotes/lote-1/feed_consumptions',
          data: captureAny(named: 'data'),
          fromJson: any(named: 'fromJson'),
        )).captured.single as Map;
    expect(data['quantidade_kg'], 12.5);

    // Sem rede: aviso honesto, nada de "Salvo localmente".
    expect(find.text(kMsgNaoSalvoSemConexao), findsOneWidget);
    expect(find.textContaining('Salvo localmente'), findsNothing);
  });

  testWidgets('consumo de agua: ponto digitado vira virgula e 1500,75 L',
      (tester) async {
    when(() => api.apiPost<ConsumoAgua>(any(),
            data: any(named: 'data'), fromJson: any(named: 'fromJson')))
        .thenThrow(const ServerException(code: 'X', message: 'falhou'));

    await pump(tester, const NovoConsumoAguaScreen(loteId: 'lote-1'));

    await tester.enterText(field('Quantidade'), '1500.75');
    final text = tester.widget<TextField>(field('Quantidade')).controller!.text;
    expect(text, '1500,75');

    await tester.tap(find.textContaining('Salvar'));
    await tester.pumpAndSettle();

    final data = verify(() => api.apiPost<ConsumoAgua>(
          any(),
          data: captureAny(named: 'data'),
          fromJson: any(named: 'fromJson'),
        )).captured.single as Map;
    expect(data['quantidade_litros'], 1500.75);
  });

  testWidgets('formato estrangeiro (1,234.5) nao chega a API', (tester) async {
    await pump(tester, const NovoConsumoScreen(loteId: 'lote-1'));

    // O formatador impede o segundo separador; o texto fica "1,234".
    await tester.enterText(field('Quantidade'), '1,234.5');
    await tester.tap(find.text('Salvar Consumo'));
    await tester.pumpAndSettle();

    verifyNever(() => api.apiPost<ConsumoRacao>(any(),
        data: any(named: 'data'), fromJson: any(named: 'fromJson')));
  });
}
