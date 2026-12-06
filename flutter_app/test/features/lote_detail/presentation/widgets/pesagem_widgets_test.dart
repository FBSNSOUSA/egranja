import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagens_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/lote_contexto_header.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/pesagem_painel.dart';

Widget _app(Widget child, {double largura = 420}) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Center(child: SizedBox(width: largura, child: SingleChildScrollView(child: child))),
      ),
    );

Lote _lote({String? linhagem = 'Cobb 500', String tipo = 'Misto'}) => Lote(
      id: 'l1',
      galpaoId: 'g1',
      galpaoNome: 'Galpão 2',
      dataAlojamento: '2026-11-01',
      quantidade: 20000,
      tipo: tipo,
      linhagem: linhagem,
      pesoInicialG: 42,
      status: 'ativo',
      createdAt: '',
      updatedAt: '',
    );

void main() {
  group('LoteContextoView', () {
    testWidgets('com curva: idade na data e peso esperado com o rótulo da curva', (tester) async {
      await tester.pumpWidget(_app(LoteContextoView(lote: _lote(tipo: 'Femea'), data: DateTime(2026, 12, 6))));
      expect(find.text('Galpão 2'), findsOneWidget);
      expect(find.text('Alojado em 01/11/2026 · Cobb 500 · Fêmea'), findsOneWidget);
      expect(find.text('35'), findsOneWidget);
      expect(find.text('dias'), findsOneWidget);
      expect(find.textContaining('Peso esperado nesta idade'), findsOneWidget);
      expect(find.textContaining('2.348 g'), findsOneWidget);
      expect(find.text('Cobb 500 · curva mista · a validar'), findsOneWidget);
    });

    testWidgets('sem curva: avisa sem quebrar', (tester) async {
      await tester.pumpWidget(_app(LoteContextoView(lote: _lote(linhagem: 'Hubbard Flex'), data: DateTime(2026, 11, 8))));
      expect(find.text('Sem curva de referência para esta linhagem'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sem linhagem e sem lote carregado', (tester) async {
      await tester.pumpWidget(_app(LoteContextoView(lote: _lote(linhagem: null), data: DateTime(2026, 11, 2))));
      expect(find.text('Sem curva de referência para esta linhagem'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('dia'), findsOneWidget);

      await tester.pumpWidget(_app(LoteContextoView(lote: null, data: DateTime(2026, 11, 2))));
      expect(find.text('Carregando dados do lote…'), findsOneWidget);
    });

    testWidgets('formulários sem peso padrão escondem a linha da curva', (tester) async {
      await tester.pumpWidget(_app(LoteContextoView(lote: _lote(), data: DateTime(2026, 12, 6), mostrarPadrao: false)));
      expect(find.byKey(const Key('lote_contexto_padrao')), findsNothing);
      expect(find.text('35'), findsOneWidget);
    });
  });

  group('PesagemPainel', () {
    testWidgets('vazio é curto e útil', (tester) async {
      await tester.pumpWidget(_app(const PesagemPainel(resumo: ResumoPesagem.vazio)));
      expect(find.text('Pese a primeira ave para ver média e uniformidade.'), findsOneWidget);
      expect(tester.getSize(find.byKey(const Key('pesagem_painel'))).height, lessThan(120));
    });

    testWidgets('mostra média, diferença com estado (ícone + texto), uniformidade e CV', (tester) async {
      final pesos = <double>[2000, 2200, 2400];
      await tester.pumpWidget(_app(PesagemPainel(
        resumo: ResumoPesagem.aveAAve(pesos, padraoG: 2348),
        pesosAves: pesos,
      )));
      expect(find.text('2.200 g'), findsOneWidget);
      expect(find.text('3 aves'), findsOneWidget);
      expect(find.text('Abaixo do padrão'), findsOneWidget);
      expect(find.textContaining('−148 g (−6,3%) em relação ao padrão de 2.348 g'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsWidgets, reason: 'estado com ícone, não só cor');
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('9,1%'), findsOneWidget);
      expect(find.byKey(const Key('pesagem_amostra_pequena')), findsOneWidget);
      expect(find.byKey(const Key('pesagem_histograma')), findsOneWidget);
    });

    testWidgets('dentro do esperado e sem curva', (tester) async {
      await tester.pumpWidget(_app(PesagemPainel(resumo: ResumoPesagem.aveAAve([2340, 2360], padraoG: 2348))));
      expect(find.text('Dentro do esperado'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsWidgets);

      await tester.pumpWidget(_app(PesagemPainel(resumo: ResumoPesagem.aveAAve([2340, 2360]), semCurva: true)));
      expect(find.text('Sem curva de referência para esta linhagem.'), findsOneWidget);
    });

    testWidgets('compacto esconde o histograma atrás de um botão', (tester) async {
      final pesos = <double>[2000, 2100, 2200, 2300];
      await tester.pumpWidget(_app(PesagemPainel(
        resumo: ResumoPesagem.aveAAve(pesos, padraoG: 2348),
        pesosAves: pesos,
        compacto: true,
      )));
      expect(find.byKey(const Key('pesagem_histograma')), findsNothing);
      await tester.tap(find.byKey(const Key('pesagem_ver_distribuicao')));
      await tester.pump();
      expect(find.byKey(const Key('pesagem_histograma')), findsOneWidget);
    });

    testWidgets('por lote: sem CV nem uniformidade', (tester) async {
      await tester.pumpWidget(_app(PesagemPainel(
        resumo: ResumoPesagem.grupos([(10, 23500)], padraoG: 2348),
        aveAAve: false,
      )));
      expect(find.text('2.350 g'), findsOneWidget);
      expect(find.text('CV e uniformidade só na pesagem ave a ave.'), findsOneWidget);
      expect(find.byKey(const Key('pesagem_painel_cv')), findsNothing);
    });
  });

  testWidgets('histograma com dados: legenda em texto e descrição para leitor de tela', (tester) async {
    await tester.pumpWidget(_app(const PesagemHistograma(
      pesosG: [2010, 2040, 2060, 2140, 2190, 2390],
      mediaG: 2138.3,
      padraoG: 2348,
    )));
    expect(find.text('aves por faixa de 50 g'), findsOneWidget);
    expect(find.text('média 2.138 g'), findsOneWidget);
    expect(find.text('padrão 2.348 g'), findsOneWidget);
    expect(find.text('faixa de uniformidade (±10%)'), findsOneWidget);
    expect(find.text('2.000 g'), findsOneWidget);
    expect(find.text('2.400 g'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Distribuição de 6 aves em faixas de 50 g')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
