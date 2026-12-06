import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/widgets/lote_card.dart';

Widget buildTestWidget(Widget child) {
  return MaterialApp(home: Scaffold(body: child));
}

LoteCardData createTestData({
  String id = 'lote-1',
  String galpaoNome = 'Galpao A',
  DateTime? dataAlojamento,
  String tipo = 'Frango',
  String linhagem = 'Cobb 500',
  int quantidadeOriginal = 30000,
  int mortalidadeAcumulada = 150,
  int? diasDeVida,
  int? avesVivas,
}) {
  return LoteCardData(
    id: id,
    galpaoNome: galpaoNome,
    dataAlojamento: dataAlojamento ?? DateTime.now().subtract(const Duration(days: 21)),
    tipo: tipo,
    linhagem: linhagem,
    quantidadeOriginal: quantidadeOriginal,
    mortalidadeAcumulada: mortalidadeAcumulada,
    diasDeVida: diasDeVida,
    avesVivas: avesVivas,
  );
}

void main() {
  group('LoteCard', () {
    testWidgets('renderiza nome do galpao', (tester) async {
      final data = createTestData(galpaoNome: 'Galpao B');
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      expect(find.text('Galpao B'), findsOneWidget);
    });

    testWidgets('renderiza sexo e linhagem na linha de detalhes', (tester) async {
      final data = createTestData(tipo: 'Frango', linhagem: 'Cobb 500');
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      expect(find.textContaining('Cobb 500 · Frango'), findsOneWidget);
    });

    testWidgets('renderiza dias de vida calculados', (tester) async {
      final data = createTestData(dataAlojamento: DateTime.now().subtract(const Duration(days: 25)));
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      expect(find.text('25'), findsOneWidget);
      expect(find.text('dias de vida'), findsOneWidget);
    });

    testWidgets('renderiza dias de vida do backend quando disponivel', (tester) async {
      final data = createTestData(
        dataAlojamento: DateTime.now().subtract(const Duration(days: 25)),
        diasDeVida: 24, // backend may differ from calculated
      );
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      expect(find.text('24'), findsOneWidget);
      expect(find.text('dias de vida'), findsOneWidget);
    });

    testWidgets('renderiza aves vivas calculadas', (tester) async {
      final data = createTestData(quantidadeOriginal: 30000, mortalidadeAcumulada: 500);
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      // avesVivas = 30000 - 500 = 29500, exibido com milhar pt-BR [UX-003]
      expect(find.text('29.500'), findsOneWidget);
      expect(find.text('aves vivas'), findsOneWidget);
    });

    testWidgets('renderiza aves vivas do backend quando disponivel', (tester) async {
      final data = createTestData(
        quantidadeOriginal: 30000,
        mortalidadeAcumulada: 500,
        avesVivas: 29400, // backend value takes precedence
      );
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      expect(find.text('29.400'), findsOneWidget);
      expect(find.text('aves vivas'), findsOneWidget);
    });

    testWidgets('tap dispara callback onTap', (tester) async {
      bool tapped = false;
      final data = createTestData();
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data, onTap: () => tapped = true)));

      await tester.tap(find.byType(LoteCard));
      expect(tapped, true);
    });

    testWidgets('possui Hero widget com tag correto', (tester) async {
      final data = createTestData(id: 'lote-42');
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      final hero = tester.widget<Hero>(find.byType(Hero));
      expect(hero.tag, 'lote_lote-42');
    });

    testWidgets('possui Semantics label com dados do lote', (tester) async {
      final data = createTestData(
        galpaoNome: 'Galpao C',
        dataAlojamento: DateTime.now().subtract(const Duration(days: 10)),
        quantidadeOriginal: 20000,
        mortalidadeAcumulada: 100,
      );
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      // Semantics label: 'Lote Galpao C, 10 dias, 19900 aves vivas'
      expect(find.bySemanticsLabel(RegExp(r'Lote Galpao C, 10 dias, 19900 aves vivas')), findsOneWidget);
    });

    testWidgets('renderiza data de alojamento formatada', (tester) async {
      final data = createTestData(dataAlojamento: DateTime(2025, 3, 15));
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      expect(find.textContaining('alojado em 15/03/2025'), findsOneWidget);
    });

    testWidgets('renderiza mortalidade total', (tester) async {
      final data = createTestData(mortalidadeAcumulada: 150);
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));

      // 150 de 30.000 = 0,5% acumulada
      expect(find.text('0,5%'), findsOneWidget);
      expect(find.text('mortalidade'), findsOneWidget);
    });
  });

  group('LoteCardData', () {
    test('diasDeVidaEfetivo calcula a partir de dataAlojamento quando diasDeVida nulo', () {
      final data = createTestData(dataAlojamento: DateTime.now().subtract(const Duration(days: 30)));
      expect(data.diasDeVidaEfetivo, 30);
    });

    test('diasDeVidaEfetivo usa valor do backend quando disponivel', () {
      final data = createTestData(dataAlojamento: DateTime.now().subtract(const Duration(days: 30)), diasDeVida: 28);
      expect(data.diasDeVidaEfetivo, 28);
    });

    test('avesVivasEfetivo calcula quando avesVivas nulo', () {
      final data = createTestData(quantidadeOriginal: 25000, mortalidadeAcumulada: 200);
      expect(data.avesVivasEfetivo, 24800);
    });

    test('avesVivasEfetivo usa valor do backend quando disponivel', () {
      final data = createTestData(quantidadeOriginal: 25000, mortalidadeAcumulada: 200, avesVivas: 24750);
      expect(data.avesVivasEfetivo, 24750);
    });
  });

  group('LoteCard estado e atalhos', () {
    testWidgets('lote em dia: ícone e texto de dentro do esperado', (tester) async {
      await tester.pumpWidget(buildTestWidget(LoteCard(data: createTestData(mortalidadeAcumulada: 150))));
      expect(find.text('No esperado'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('mortalidade acima de 3%: atenção com ícone', (tester) async {
      await tester.pumpWidget(buildTestWidget(LoteCard(data: createTestData(mortalidadeAcumulada: 1200))));
      expect(find.text('Atenção'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('mortalidade acima de 5%: fora do esperado com ícone', (tester) async {
      await tester.pumpWidget(buildTestWidget(LoteCard(data: createTestData(mortalidadeAcumulada: 1800))));
      expect(find.text('Fora do esperado'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsOneWidget);
    });

    testWidgets('peso abaixo do padrão mostra o desvio e muda o estado', (tester) async {
      final data = LoteCardData(
        id: 'l',
        galpaoNome: 'Galpão 1',
        dataAlojamento: DateTime(2026, 11, 15),
        tipo: 'Femea',
        linhagem: 'Ross 308',
        quantidadeOriginal: 20000,
        diasDeVida: 21,
        ultimoPesoMedio: 900,
        pesoPadraoG: 1000,
      );
      expect(data.estado, GranjexEstado.atencao);
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data)));
      expect(find.text('-10,0% do padrão'), findsOneWidget);
      expect(find.textContaining('Ross 308 · Fêmea'), findsOneWidget);
      expect(find.text('900 g'), findsOneWidget);
    });

    testWidgets('celular 390: números em 2 x 2, rótulos inteiros e selo numa linha', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        buildTestWidget(
          Padding(
            padding: const EdgeInsets.all(16),
            child: LoteCard(data: createTestData()),
          ),
        ),
      );
      for (final r in ['dias de vida', 'aves vivas', 'mortalidade', 'peso médio', 'sem pesagem']) {
        final p = tester.renderObject<RenderParagraph>(find.text(r));
        expect(p.didExceedMaxLines, isFalse, reason: '"$r" sem reticências');
      }
      // dias e aves na 1ª linha; mortalidade e peso na 2ª.
      final dias = tester.getTopLeft(find.text('dias de vida'));
      expect(tester.getTopLeft(find.text('aves vivas')).dy, dias.dy);
      expect(tester.getTopLeft(find.text('mortalidade')).dy, greaterThan(dias.dy));
      final selo = tester.renderObject<RenderParagraph>(find.text('No esperado'));
      expect(selo.size.height, lessThan(selo.text.style!.fontSize! * 2), reason: 'selo numa linha');
      expect(tester.takeException(), isNull);
    });

    testWidgets('sem pesagem diz isso em vez de zero', (tester) async {
      await tester.pumpWidget(buildTestWidget(LoteCard(data: createTestData())));
      expect(find.text('sem pesagem'), findsOneWidget);
    });

    testWidgets('atalhos só aparecem com callback (somente leitura sem botões)', (tester) async {
      await tester.pumpWidget(buildTestWidget(LoteCard(data: createTestData())));
      expect(find.bySemanticsLabel('Registrar pesagem'), findsNothing);
      expect(find.bySemanticsLabel('Registrar mortalidade'), findsNothing);

      var pesou = false;
      await tester.pumpWidget(
        buildTestWidget(LoteCard(data: createTestData(), onPesagem: () => pesou = true, onMortalidade: () {})),
      );
      expect(find.bySemanticsLabel('Registrar pesagem'), findsOneWidget);
      expect(find.bySemanticsLabel('Registrar mortalidade'), findsOneWidget);
      await tester.tap(find.text('Pesagem'));
      expect(pesou, isTrue);
      // alvo de toque de pelo menos 48 dp
      expect(
        tester.getSize(find.ancestor(of: find.text('Pesagem'), matching: find.byType(InkWell)).first).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('finalizado: selo próprio e sem julgamento', (tester) async {
      final data = LoteCardData(
        id: 'f',
        galpaoNome: 'Galpão 2',
        dataAlojamento: DateTime(2026, 9, 1),
        tipo: 'Misto',
        linhagem: 'Cobb 500',
        quantidadeOriginal: 10000,
        mortalidadeAcumulada: 900,
        status: 'finalizado',
      );
      await tester.pumpWidget(buildTestWidget(LoteCard(data: data, onPesagem: () {})));
      expect(find.text('Finalizado'), findsOneWidget);
      expect(find.text('Fora do esperado'), findsNothing);
      expect(find.text('Pesagem'), findsNothing);
    });
  });
}
