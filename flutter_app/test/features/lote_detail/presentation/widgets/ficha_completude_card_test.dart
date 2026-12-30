import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/features/lote_detail/data/ficha_api.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/ficha_completude_card.dart';
import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';

class _MockApi extends Mock implements ApiClient {}

/// Baixa um PDF falso e guarda o que foi compartilhado.
class _ArquivosFalsos extends RelatorioArquivoService {
  _ArquivosFalsos({this.falhar = false}) : super(_MockApi(), compartilhar: _nada);

  final bool falhar;
  final List<String> baixados = [];
  final List<(ArquivoRelatorio, String?)> compartilhados = [];

  static Future<void> _nada(ArquivoRelatorio a, {String? texto}) async {}

  @override
  Future<ArquivoRelatorio> baixarFichaPdf(String loteId) async {
    if (falhar) throw Exception('sem rede');
    baixados.add(loteId);
    return ArquivoRelatorio(
        bytes: Uint8List.fromList('%PDF-1.4 ficha'.codeUnits), nome: 'ficha-lote-lote-1.pdf', mimeType: 'application/pdf');
  }

  @override
  Future<void> compartilhar(ArquivoRelatorio arquivo, {String? texto}) async => compartilhados.add((arquivo, texto));
}

/// Onda C2 (D136, D139): completude por página e o PDF para a integradora.
void main() {
  final completude = CompletudeFicha.fromJson({
    'paginas': [
      {
        'pagina': 1,
        'titulo': 'Identificação, recebimento e formação',
        'lancados': 3,
        'devidos': 4,
        'pendentes': 1,
        'itens': [
          {'chave': 'identificacao', 'rotulo': 'Identificação', 'situacao': 'ok'},
          {'chave': 'recebimento', 'rotulo': 'Recebimento dos pintos', 'situacao': 'falta'},
        ],
      },
      {
        'pagina': 2,
        'titulo': 'Mortalidade, ração, pesagem e cloro',
        'lancados': 2,
        'devidos': 2,
        'pendentes': 0,
        'itens': [
          {'chave': 'pesagens', 'rotulo': 'Pesagens programadas', 'situacao': 'parcial', 'feitos': 2, 'esperados': 3},
          {'chave': 'racao_criadores', 'rotulo': 'Ração entre criadores', 'situacao': 'opcional'},
        ],
      },
      {
        'pagina': 4,
        'titulo': 'Avaliação técnica e fechamento',
        'lancados': 0,
        'devidos': 0,
        'pendentes': 0,
        'itens': [
          {'chave': 'ciencias', 'rotulo': 'Ciências', 'situacao': 'depois'},
        ],
      },
    ],
    'lancados': 5,
    'devidos': 7,
    'pendentes': 2,
    'percentual': 71.4,
    'completa': false,
    'dias_para_abate': 3,
  });

  Future<_ArquivosFalsos> pump(WidgetTester tester, Future<CompletudeFicha> Function() dados,
      {bool falharPdf = false}) async {
    tester.view.physicalSize = const Size(600, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final arquivos = _ArquivosFalsos(falhar: falharPdf);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        completudeFichaProvider.overrideWith((ref, id) => dados()),
        relatorioArquivoServiceProvider.overrideWithValue(arquivos),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(body: SingleChildScrollView(child: CompletudeFichaCard(loteId: 'lote-1'))),
      ),
    ));
    await tester.pumpAndSettle();
    return arquivos;
  }

  test('completude: só falta e parcial são pendências', () {
    final p = completude.paginas;
    expect(p.first.itens[1].pendente, isTrue);
    expect(p[1].itens[0].pendente, isTrue);
    expect(p[1].itens[1].pendente, isFalse);
    expect(p[2].itens[0].pendente, isFalse);
    expect(completude.percentual, 71.4);
    expect(completude.diasParaAbate, 3);
  });

  testWidgets('mostra o que falta por página, avisa do abate e compartilha o PDF', (tester) async {
    final arquivos = await pump(tester, () async => completude);

    expect(find.text('2 pendências · 5 de 7 blocos lançados'), findsOneWidget);
    expect(find.byKey(const Key('completude_aviso_abate')), findsOneWidget);
    expect(find.textContaining('Faltam 3 dias para o abate previsto'), findsOneWidget);
    expect(find.text('Página 1 · Identificação, recebimento e formação'), findsOneWidget);
    expect(find.text('Falta 1 de 4'), findsOneWidget);
    expect(find.text('Em dia (2 de 2)'), findsOneWidget);
    // Página com pendência já aberta; página em dia fechada.
    expect(find.byKey(const Key('completude_item_recebimento')), findsOneWidget);
    expect(find.textContaining('Falta', findRichText: true), findsWidgets);
    expect(find.byKey(const Key('completude_item_pesagens')), findsNothing);
    await tester.tap(find.byKey(const Key('completude_pagina_2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Em parte (2 de 3)', findRichText: true), findsOneWidget);
    expect(find.textContaining('Só se houver', findRichText: true), findsOneWidget);

    await tester.tap(find.byKey(const Key('ficha_integradora_pdf')));
    await tester.pumpAndSettle();
    expect(arquivos.baixados, ['lote-1']);
    expect(arquivos.compartilhados.single.$1.pareceSerPdf, isTrue);
    expect(arquivos.compartilhados.single.$2, 'Ficha do lote para a integradora');
  });

  testWidgets('sem sinal: avisa, mas mantém o botão; PDF sem rede mostra erro', (tester) async {
    final arquivos = await pump(tester, () async => throw Exception('sem rede'), falharPdf: true);
    expect(find.textContaining('Sem conexão agora'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ficha_integradora_pdf')));
    await tester.pumpAndSettle();
    expect(arquivos.compartilhados, isEmpty);
    expect(find.textContaining('Não foi possível gerar a ficha'), findsOneWidget);
  });

  testWidgets('ficha em dia não mostra aviso de abate', (tester) async {
    await pump(
        tester,
        () async => CompletudeFicha.fromJson(const {
              'paginas': [],
              'lancados': 4,
              'devidos': 4,
              'pendentes': 0,
              'percentual': 100,
              'completa': true,
              'dias_para_abate': 2,
            }));
    expect(find.text('Tudo o que já é devido está lançado.'), findsOneWidget);
    expect(find.byKey(const Key('completude_aviso_abate')), findsNothing);
  });
}
