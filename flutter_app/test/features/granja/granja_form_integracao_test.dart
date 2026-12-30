import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/features/granja/domain/entities/granja.dart';
import 'package:egranja_flutter/features/granja/domain/entities/granja_form.dart';
import 'package:egranja_flutter/features/granja/domain/repositories/granja_repository.dart';
import 'package:egranja_flutter/features/granja/presentation/providers/granja_provider.dart';
import 'package:egranja_flutter/features/granja/presentation/screens/granja_form_screen.dart';

class _Repo implements GranjaRepository {
  GranjaFormPayload? atualizado;

  @override
  Future<Granja> fetchGranjaById(String id) async => const Granja(
        id: 'G1',
        usuarioId: 'u1',
        nome: 'Granja Boa Vista',
        telefone: '(49) 99999-0000',
        integradoraNome: 'Integradora Sul',
        codigoParceiro: '2609',
        codigoEstabelecimentoOesa: '42.123.4567',
      );

  @override
  Future<Granja> atualizarGranja(String id, GranjaFormPayload payload) async {
    atualizado = payload;
    return fetchGranjaById(id);
  }

  @override
  Future<List<Granja>> fetchGranjas() async => const [];
  @override
  Future<Granja> criarGranja(GranjaFormPayload payload) => throw UnimplementedError();
  @override
  Future<void> deletarGranja(String id) async {}
}

/// D102: a seção "Integração" e o telefone (que antes não era salvo).
void main() {
  testWidgets('edição carrega e envia telefone e dados da integradora', (tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repo = _Repo();
    final router = GoRouter(initialLocation: '/', routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('Lista'))),
      GoRoute(path: '/editar', builder: (_, _) => const Scaffold(body: GranjaFormScreen(granjaId: 'G1'))),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [granjaRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp.router(routerConfig: router),
    ));
    router.push('/editar');
    await tester.pumpAndSettle();

    expect(find.text('Integração'), findsOneWidget);
    String texto(String k) => tester.widget<TextFormField>(find.byKey(Key(k))).controller!.text;
    expect(texto('granja_telefone'), '(49) 99999-0000');
    expect(texto('granja_integradora'), 'Integradora Sul');
    expect(texto('granja_codigo_parceiro'), '2609');
    expect(texto('granja_codigo_oesa'), '42.123.4567');

    await tester.enterText(find.byKey(const Key('granja_telefone')), '(49) 98888-1111');
    await tester.enterText(find.byKey(const Key('granja_codigo_parceiro')), '3100');
    final salvar = find.text('Salvar alterações');
    await tester.ensureVisible(salvar);
    await tester.tap(salvar);
    await tester.pumpAndSettle();

    final json = repo.atualizado!.toJson();
    expect(json['telefone'], '(49) 98888-1111');
    expect(json['codigo_parceiro'], '3100');
    expect(json['integradora_nome'], 'Integradora Sul');
    expect(json['codigo_estabelecimento_oesa'], '42.123.4567');
    expect(find.text('Lista'), findsOneWidget);
  });
}
