import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/op_widgets.dart';

void main() {
  gestaoGuardTests();
  group('papelPodeEscrever', () {
    test('dono e editor gravam em tudo', () {
      for (final p in ['proprietario', 'editor']) {
        expect(papelPodeEscrever(p, NivelEscrita.registro), isTrue);
        expect(papelPodeEscrever(p, NivelEscrita.escrita), isTrue);
      }
    });

    test('operador so registra o dia a dia', () {
      expect(papelPodeEscrever('operador', NivelEscrita.registro), isTrue);
      expect(papelPodeEscrever('operador', NivelEscrita.escrita), isFalse);
    });

    test('visualizador e tecnico nao gravam', () {
      for (final p in ['visualizador', 'tecnico']) {
        expect(papelPodeEscrever(p, NivelEscrita.registro), isFalse);
        expect(papelPodeEscrever(p, NivelEscrita.escrita), isFalse);
      }
    });

    test('sem acesso (403/404) nunca grava', () {
      expect(papelPodeEscrever(kPapelSemAcesso, NivelEscrita.registro), isFalse);
    });

    test('papel desconhecido nao bloqueia (o servidor decide)', () {
      expect(papelPodeEscrever(null, NivelEscrita.escrita), isTrue);
    });
  });

  Widget app(String? papel) => ProviderScope(
        overrides: [papelNoLoteProvider('l1').overrideWith((ref) async => papel)],
        child: const MaterialApp(
          home: EscritaGuard(loteId: 'l1', nivel: NivelEscrita.escrita, child: Scaffold(body: Text('formulario'))),
        ),
      );

  testWidgets('visualizador ve somente leitura em vez do formulario', (tester) async {
    await tester.pumpWidget(app('visualizador'));
    await tester.pumpAndSettle();
    expect(find.text('formulario'), findsNothing);
    expect(find.text('Você só pode consultar este cadastro'), findsOneWidget);
  });

  testWidgets('dono ve o formulario', (tester) async {
    await tester.pumpWidget(app('proprietario'));
    await tester.pumpAndSettle();
    expect(find.text('formulario'), findsOneWidget);
  });

  testWidgets('OpBotao fica desabilitado em modo somente leitura', (tester) async {
    var toques = 0;
    Widget botao(bool leitura) => MaterialApp(
          home: Scaffold(
            body: ModoLeitura(
              somenteLeitura: leitura,
              child: OpBotao(rotulo: 'Salvar', onPressed: () => toques++),
            ),
          ),
        );
    await tester.pumpWidget(botao(true));
    await tester.tap(find.text('Salvar'));
    expect(toques, 0);
    await tester.pumpWidget(botao(false));
    await tester.tap(find.text('Salvar'));
    expect(toques, 1);
  });
}

void gestaoGuardTests() {
  group('soOperador', () {
    test('so quem e operador em todas as granjas', () {
      expect(soOperador(['operador']), isTrue);
      expect(soOperador(['operador', 'operador']), isTrue);
      expect(soOperador(['operador', 'proprietario']), isFalse);
      expect(soOperador(['editor']), isFalse);
      expect(soOperador(const []), isFalse);
      expect(soOperador([null]), isFalse);
    });
  });

  group('GestaoGuard', () {
    Future<void> abrir(WidgetTester t, List<String?> papeis) async {
      await t.pumpWidget(ProviderScope(
        overrides: [papeisNasGranjasProvider.overrideWith((ref) async => papeis)],
        child: const MaterialApp(home: GestaoGuard(child: Text('conteudo'))),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('operador ve sem acesso', (t) async {
      await abrir(t, ['operador']);
      expect(find.text('conteudo'), findsNothing);
      expect(find.text('Você não tem acesso a esta área'), findsOneWidget);
    });

    testWidgets('proprietario ve a tela', (t) async {
      await abrir(t, ['proprietario']);
      expect(find.text('conteudo'), findsOneWidget);
    });
  });
}
