import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/balanca_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagem_padrao_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Padrão da pesagem em memória (no app fica no aparelho).
class _PadraoEmMemoria extends PesagemPadraoStore {
  PesagemPadrao valor = PesagemPadrao.vazio;
  int gravacoes = 0;

  @override
  Future<PesagemPadrao> ler() async => valor;

  @override
  Future<void> salvar(PesagemPadrao p) async {
    valor = p;
    gravacoes++;
  }
}

/// Nova pesagem (pacote Granjex): um modo por vez ("Por lote" é o padrão),
/// entrada ave a ave grande, painel ao vivo com o padrão da curva, tara e
/// aves por pesagem guardadas, rascunho, fila de sync e somente leitura.
void main() {
  late AppDatabase db;
  late LocalStore store;
  late _PadraoEmMemoria padrao;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    padrao = _PadraoEmMemoria();
  });
  tearDown(() => db.close());

  /// Lote Cobb 500 alojado há 35 dias (padrão do dia 35: 2.348 g).
  Future<void> gravarLote(WidgetTester tester, {String? linhagem = 'Cobb 500'}) async {
    final hoje = DateTime.now();
    final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(const Duration(days: 35));
    final iso =
        '${aloj.year}-${aloj.month.toString().padLeft(2, '0')}-${aloj.day.toString().padLeft(2, '0')}';
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'galpao', {'id': 'g-1', 'granja_id': 'gr-1', 'nome': 'Galpão 3'});
      await store.applyServerRecord('u1', 'lote', {
        'id': 'lote-1',
        'galpao_id': 'g-1',
        'data_alojamento': iso,
        'quantidade': 20000,
        'tipo': 'Misto',
        'linhagem': ?linhagem,
        'status': 'ativo',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });
    });
  }

  Future<void> pump(
    WidgetTester tester, {
    ThemeData? theme,
    Size size = const Size(600, 2000),
    bool somenteLeitura = false,
    List<Override> extras = const [],
    ModoPesagem modo = ModoPesagem.aveAAve,
    bool opcoes = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('inicio'))),
      GoRoute(
        path: '/form',
        builder: (_, _) => Scaffold(
          body: ModoLeitura(
            somenteLeitura: somenteLeitura,
            child: const NovaPesagemScreen(loteId: 'lote-1'),
          ),
        ),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      // Rascunho (DAO de pesagens) no mesmo banco em memória.
      overrides: [
        ...offlineOverrides(store),
        databaseProvider.overrideWithValue(db),
        pesagemPadraoStoreProvider.overrideWithValue(padrao),
        ...extras,
      ],
      child: MaterialApp.router(routerConfig: router, theme: theme ?? AppTheme.lightTheme),
    ));
    router.push('/form');
    await tester.pumpAndSettle();
    // "Por lote" é o padrão; os testes ave a ave escolhem o modo.
    if (modo != ModoPesagem.porLote && !somenteLeitura) {
      await tester.ensureVisible(find.byKey(Key('pesagem_modo_${modo.name}')));
      await tester.tap(find.byKey(Key('pesagem_modo_${modo.name}')));
      await tester.pumpAndSettle();
    }
    // Celular: data, idade da ficha e tara ficam recolhidas.
    if (opcoes) {
      await tester.ensureVisible(find.byKey(const Key('pesagem_opcoes')));
      await tester.tap(find.byKey(const Key('pesagem_opcoes')));
      await tester.pumpAndSettle();
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> adicionar(WidgetTester tester, String peso) async {
    await tester.enterText(find.byKey(const Key('pesagem_ave_peso')), peso);
    await tester.tap(find.byKey(const Key('pesagem_ave_adicionar')));
    await tester.pumpAndSettle();
  }

  testWidgets('adiciona aves, mostra média pt-BR, desfaz e remove', (tester) async {
    await pump(tester);
    expect(find.text('Nenhuma ave pesada'), findsOneWidget);
    expect(find.text('Pese a primeira ave para ver média e uniformidade.'), findsOneWidget);

    await adicionar(tester, '2350,5');
    await adicionar(tester, '2400');
    await adicionar(tester, '2300');

    expect(find.text('3 aves pesadas · média 2.350 g'), findsOneWidget);
    expect(find.bySemanticsLabel('Ave 1: 2.350,5 g'), findsOneWidget);
    expect(find.bySemanticsLabel('Ave 2: 2.400 g'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('pesagem_ave_peso'))).controller!.text, isEmpty,
        reason: 'campo limpo para a próxima ave');
    // Alvos de toque: 64 dp no principal, 48 dp nos secundários.
    expect(tester.getSize(find.byKey(const Key('pesagem_ave_adicionar'))).height, greaterThanOrEqualTo(64));
    expect(tester.getSize(find.byKey(const Key('pesagem_salvar'))).height, greaterThanOrEqualTo(64));
    expect(tester.getSize(find.byKey(const Key('pesagem_ave_remover_1'))).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(find.byKey(const Key('pesagem_ave_desfazer'))).height, greaterThanOrEqualTo(48));
    // Campo grande (fonte de 40+).
    final campo = tester.widget<TextField>(find.byKey(const Key('pesagem_ave_peso')));
    expect(campo.style!.fontSize, greaterThanOrEqualTo(40));

    await tester.tap(find.byKey(const Key('pesagem_ave_remover_2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 aves pesadas'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pesagem_ave_desfazer')));
    await tester.pumpAndSettle();
    expect(find.text('1 ave pesada · média 2.351 g'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('peso em kg por engano e peso vazio mostram a correção', (tester) async {
    await pump(tester);
    await adicionar(tester, '2,3');
    expect(find.textContaining('Digite em gramas'), findsOneWidget);
    expect(find.text('Nenhuma ave pesada'), findsOneWidget);

    await adicionar(tester, '');
    expect(find.textContaining('Informe o peso da ave'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Enter no teclado adiciona a ave', (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const Key('pesagem_ave_peso')), '1800');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 ave pesada'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('tocar no peso corrige a ave', (tester) async {
    await pump(tester);
    await adicionar(tester, '2350');
    await tester.tap(find.byKey(const Key('pesagem_ave_editar_1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pesagem_ave_editar_campo')), '2,4');
    await tester.tap(find.byKey(const Key('pesagem_ave_editar_salvar')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Digite em gramas'), findsOneWidget, reason: 'mesma validação da entrada');
    await tester.enterText(find.byKey(const Key('pesagem_ave_editar_campo')), '2410');
    await tester.tap(find.byKey(const Key('pesagem_ave_editar_salvar')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Ave 1: 2.410 g'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('salvar envia pesos_g ave a ave para a fila', (tester) async {
    await pump(tester);
    await adicionar(tester, '2350');
    await adicionar(tester, '2400');
    await adicionar(tester, '2300');

    expect(find.text('Salvar pesagem · 3 aves'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pesagem_salvar')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    final ops = await tester.runAsync(() => store.outbox('u1'));
    expect(ops, isNotEmpty);
    final p = jsonDecode(ops!.first.payloadJson!) as Map<String, dynamic>;
    expect(p['pesos_g'], [2350, 2400, 2300]);
    expect(p['metodo'], 'ave_a_ave');
    await finish(tester);
  });

  testWidgets('Enter em sequência: 3 aves e o foco continua no campo', (tester) async {
    await pump(tester, size: const Size(390, 1600));
    final campo = find.byKey(const Key('pesagem_ave_peso'));
    bool focado() => tester.widget<EditableText>(find.descendant(of: campo, matching: find.byType(EditableText)))
        .focusNode
        .hasFocus;
    await tester.tap(campo);
    await tester.pump();
    for (final p in ['1180', '1215', '1090']) {
      // Digita sem tocar no campo de novo (como o operador com a balança).
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: p, selection: TextSelection.collapsed(offset: p.length)));
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(focado(), isTrue, reason: 'foco fica no campo depois do Enter');
      expect(tester.widget<TextField>(campo).controller!.text, isEmpty);
    }
    expect(find.text('3 aves pesadas · média 1.162 g'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('sem aves o salvar fica cinza, desativado, e diz o que falta', (tester) async {
    await pump(tester);
    final botao = find.byKey(const Key('pesagem_salvar'));
    expect(tester.widget<ButtonStyleButton>(botao).onPressed, isNull);
    expect(find.text('Pese pelo menos uma ave antes de salvar.'), findsOneWidget);
    Color? cor(WidgetStateProperty<Color?>? Function(ButtonStyle s) p, Set<WidgetState> st) =>
        p(tester.widget<ButtonStyleButton>(botao).style!)?.resolve(st);
    const desativado = {WidgetState.disabled};
    expect(cor((s) => s.backgroundColor, desativado), GranjexCores.linha);
    expect(cor((s) => s.foregroundColor, desativado), GranjexCores.cinzaTexto);
    await tester.tap(botao, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => store.outbox('u1')), isEmpty);

    await adicionar(tester, '2350');
    expect(tester.widget<ButtonStyleButton>(botao).onPressed, isNotNull);
    expect(find.text('Pese pelo menos uma ave antes de salvar.'), findsNothing);
    expect(cor((s) => s.backgroundColor, {}), GranjexCores.verdeCampo);
    expect(cor((s) => s.foregroundColor, {}), GranjexCores.branco);
    await finish(tester);
  });

  testWidgets('seletor de modo: nenhum rótulo quebra linha a 360 px', (tester) async {
    await pump(tester, size: const Size(360, 1600));
    for (final m in ['aveAAve', 'porLote', 'balanca']) {
      final rotulo = find.byKey(Key('pesagem_modo_$m'));
      expect(tester.widget<Text>(rotulo).maxLines, 1);
      expect(tester.getSize(rotulo).height, lessThan(30), reason: '$m em uma linha');
    }
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('seletor: um modo por vez e troca com dados pede confirmação', (tester) async {
    await pump(tester, modo: ModoPesagem.porLote);
    // Por lote é o padrão: só os grupos aparecem.
    expect(find.byKey(const Key('pesagem_entrada_rapida')), findsNothing);
    expect(find.byKey(const Key('pesagem_grupo_0_quantidade')), findsOneWidget);
    expect(find.textContaining('só o peso médio'), findsOneWidget);

    // Sem dados: troca direto e volta.
    await tester.tap(find.byKey(const Key('pesagem_modo_aveAAve')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_entrada_rapida')), findsOneWidget);
    expect(find.byKey(const Key('pesagem_grupo_0_quantidade')), findsNothing);
    await tester.tap(find.byKey(const Key('pesagem_modo_porLote')));
    await tester.pumpAndSettle();

    // Com dados (um peso): pede confirmação; cancelar mantém o grupo.
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_quantidade')), '10');
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_peso')), '23500');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pesagem_modo_aveAAve')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_trocar_modo_dialogo')), findsOneWidget);
    await tester.tap(find.text('Continuar em "Por lote"'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_grupo_0_quantidade')), findsOneWidget);

    // Confirmar descarta e troca.
    await tester.tap(find.byKey(const Key('pesagem_modo_aveAAve')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pesagem_trocar_modo_confirmar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_entrada_rapida')), findsOneWidget);
    expect(find.byKey(const Key('pesagem_grupo_0_quantidade')), findsNothing);
    await finish(tester);
  });

  testWidgets('por lote: tara e aves por pesagem ficam guardadas e a tara é descontada',
      (tester) async {
    await pump(tester, modo: ModoPesagem.porLote, opcoes: true);
    expect(find.byKey(const Key('pesagem_padrao')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('pesagem_tara')), '1200');
    await tester.enterText(find.byKey(const Key('pesagem_aves_padrao')), '10');
    await tester.pump(const Duration(milliseconds: 500));
    expect(padrao.valor, const PesagemPadrao(taraG: 1200, avesPorPesagem: 10));
    // O grupo já vem com as aves por pesagem.
    expect(find.descendant(of: find.byKey(const Key('pesagem_grupo_0_quantidade')), matching: find.text('10')),
        findsOneWidget);

    // Peso na balança 24.700 g − tara 1.200 g = 23.500 g de aves.
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_peso')), '24700');
    await tester.pumpAndSettle();
    expect(find.textContaining('Peso na balança', findRichText: true), findsOneWidget);
    expect(find.text('Só as aves: 23.500 g'), findsOneWidget);
    expect(find.text('Média 2.350 g'), findsOneWidget);

    // Novo grupo também vem com 10 aves.
    await tester.tap(find.byKey(const Key('pesagem_adicionar_grupo')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('pesagem_grupo_1_quantidade')), matching: find.text('10')),
        findsOneWidget);
    await tester.tap(find.byTooltip('Remover grupo 2'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pesagem_salvar')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final ops = await tester.runAsync(() => store.outbox('u1'));
    final p = jsonDecode(ops!.first.payloadJson!) as Map<String, dynamic>;
    expect(p['items'], [
      {'quantidade': 10, 'peso_g': 23500}
    ], reason: 'o peso enviado é só o das aves');
    await finish(tester);
  });

  testWidgets('por lote: a próxima pesagem (de qualquer lote) já abre com o padrão guardado',
      (tester) async {
    padrao.valor = const PesagemPadrao(taraG: 1200, avesPorPesagem: 12);
    await pump(tester, modo: ModoPesagem.porLote, opcoes: true);
    // O resumo da seção recolhida já mostra o padrão guardado.
    expect(find.textContaining('tara 1.200 g'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('pesagem_tara')), matching: find.text('1.200')),
        findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('pesagem_aves_padrao')), matching: find.text('12')),
        findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('pesagem_grupo_0_quantidade')), matching: find.text('12')),
        findsOneWidget);

    // Trocar as aves por pesagem atualiza o grupo que estava no padrão e guarda.
    await tester.enterText(find.byKey(const Key('pesagem_aves_padrao')), '8');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.descendant(of: find.byKey(const Key('pesagem_grupo_0_quantidade')), matching: find.text('8')),
        findsOneWidget);
    expect(padrao.valor.avesPorPesagem, 8);
    expect(padrao.valor.taraG, 1200);

    // Peso menor que a tara: avisa antes de salvar.
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_peso')), '900');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pesagem_salvar')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Menor que a tara'), findsOneWidget);
    expect(await tester.runAsync(() => store.outbox('u1')), isEmpty);
    await finish(tester);
  });

  testWidgets('por lote: média por grupo e envio como grupo com milhar pt-BR', (tester) async {
    await pump(tester, modo: ModoPesagem.porLote);
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_quantidade')), '10');
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_peso')), '23500');
    await tester.pumpAndSettle();
    expect(find.text('23.500'), findsOneWidget, reason: 'campo com milhar');
    expect(find.text('Média 2.350 g'), findsOneWidget);
    expect(find.byKey(const Key('pesagem_painel_media')), findsOneWidget);
    expect(find.text('CV e uniformidade só na pesagem ave a ave.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pesagem_salvar')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final ops = await tester.runAsync(() => store.outbox('u1'));
    final p = jsonDecode(ops!.first.payloadJson!) as Map<String, dynamic>;
    expect(p['metodo'], 'grupo');
    expect(p['items'], [
      {'quantidade': 10, 'peso_g': 23500}
    ]);
    await finish(tester);
  });

  Future<void> abrirBalanca(WidgetTester tester, ConsultaBalanca resposta, {String papel = 'proprietario'}) async {
    await gravarLote(tester);
    await pump(tester, extras: [
      leiturasBalancaProvider.overrideWith((ref, p) async => resposta),
      papelNoLoteProvider.overrideWith((ref, id) async => papel),
    ]);
    await tester.tap(find.byKey(const Key('pesagem_modo_balanca')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_entrada_rapida')), findsNothing, reason: 'um modo por vez');
  }

  testWidgets('balança: sem conexão mostra estado claro e não salva', (tester) async {
    await abrirBalanca(tester, const BalancaSemConexao());
    expect(find.text('Sem conexão'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pesagem_salvar')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Usar estas leituras'), findsOneWidget);
    expect(await tester.runAsync(() => store.outbox('u1')), isEmpty);
    await finish(tester);
  });

  testWidgets('balança: sem sensor explica como cadastrar e oferece ave a ave', (tester) async {
    await abrirBalanca(tester, const BalancaOk(LeiturasBalanca(temBalanca: false)));
    expect(find.byKey(const Key('pesagem_balanca_vazio')), findsOneWidget);
    expect(find.text('Nenhuma balança automática neste galpão'), findsOneWidget);
    expect(find.byKey(const Key('pesagem_balanca_cadastrar')), findsOneWidget, reason: 'dono pode abrir Sensores IoT');
    await tester.tap(find.byKey(const Key('pesagem_balanca_ave_a_ave')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_entrada_rapida')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('balança: operador não vê o atalho de cadastro', (tester) async {
    await abrirBalanca(tester, const BalancaOk(LeiturasBalanca(temBalanca: false)), papel: 'operador');
    expect(find.byKey(const Key('pesagem_balanca_vazio')), findsOneWidget);
    expect(find.byKey(const Key('pesagem_balanca_cadastrar')), findsNothing);
    await finish(tester);
  });

  testWidgets('balança: "Usar estas leituras" vira pesagem ave a ave', (tester) async {
    final hoje = DateTime.now();
    await abrirBalanca(
      tester,
      BalancaOk(LeiturasBalanca(
        temBalanca: true,
        status: 'online',
        pesosG: const [2300, 2350, 2400, 5],
        horarios: [for (var i = 0; i < 4; i++) DateTime(hoje.year, hoje.month, hoje.day, 7, i * 10)],
      )),
    );
    expect(find.textContaining('4 leituras da balança'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pesagem_balanca_usar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_entrada_rapida')), findsOneWidget);
    expect(find.text('3 aves pesadas · média 2.350 g'), findsOneWidget, reason: 'leitura de 5 g descartada');
    expect(find.textContaining('fora de 20 g a 8 kg'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('cabeçalho e painel comparam com o padrão da curva', (tester) async {
    await gravarLote(tester);
    await pump(tester);
    expect(find.byKey(const Key('lote_contexto_header')), findsOneWidget);
    expect(find.text('Galpão 3'), findsOneWidget);
    expect(find.text('35 dias'), findsOneWidget, reason: 'idade em dias');
    expect(find.byKey(const Key('lote_contexto_padrao')), findsOneWidget, reason: 'peso esperado pela curva');

    await adicionar(tester, '2000');
    await adicionar(tester, '2200');
    await adicionar(tester, '2400');
    // média 2.200 g; padrão do dia 35 = 2.348 g; −148 g (−6,3%) → atenção.
    expect(find.text('2.200 g'), findsWidgets);
    expect(find.textContaining('−148 g (−6,3%)'), findsOneWidget);
    expect(find.text('Abaixo do padrão'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget, reason: 'uniformidade');
    expect(find.text('9,1%'), findsOneWidget, reason: 'CV');
    await finish(tester);
  });

  testWidgets('somente leitura: campos e salvar desabilitados', (tester) async {
    await pump(tester, somenteLeitura: true, opcoes: true);
    expect(find.byKey(const Key('pesagem_somente_leitura')), findsOneWidget);
    // Abre em "Por lote" (o padrão), com tudo desabilitado.
    for (final k in ['pesagem_tara', 'pesagem_aves_padrao', 'pesagem_grupo_0_peso']) {
      expect(tester.widget<TextField>(find.descendant(of: find.byKey(Key(k)), matching: find.byType(TextField))).enabled,
          isFalse, reason: k);
    }
    expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('pesagem_salvar'))).onPressed, isNull);
    expect(find.text('Somente leitura'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pesagem_salvar')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => store.outbox('u1')), isEmpty);
    await finish(tester);
  });

  testWidgets('desktop: duas colunas com o painel à direita', (tester) async {
    await pump(tester, size: const Size(1280, 900));
    await adicionar(tester, '2350');
    await adicionar(tester, '2400');
    final entrada = tester.getRect(find.byKey(const Key('pesagem_entrada_rapida')));
    final painel = tester.getRect(find.byKey(const Key('pesagem_painel')));
    expect(painel.left, greaterThan(entrada.right), reason: 'painel na coluna da direita');
    expect(find.byKey(const Key('pesagem_histograma')), findsOneWidget, reason: 'histograma sempre visível no desktop');
    final header = tester.getRect(find.byKey(const Key('lote_contexto_header')));
    expect(header.width, lessThanOrEqualTo(1200));
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('celular 390 px: uma coluna sem estouro', (tester) async {
    await pump(tester, size: const Size(390, 844));
    await adicionar(tester, '2350');
    expect(tester.takeException(), isNull);
    final campo = tester.getSize(find.byKey(const Key('pesagem_ave_peso')));
    final botao = tester.getSize(find.byKey(const Key('pesagem_ave_adicionar')));
    expect(campo.width, greaterThan(150));
    expect(botao.width, lessThan(200));
    await finish(tester);
  });

  testWidgets('rascunho: retoma as aves da pesagem de hoje', (tester) async {
    await pump(tester);
    await adicionar(tester, '2350');
    await adicionar(tester, '2410');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 700)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    await finish(tester);

    await pump(tester);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('2 aves pesadas · média 2.380 g'), findsOneWidget);
    await finish(tester);
  });

  // ── Idade programada da ficha (D115) ────────────────────────────────

  Future<Map<String, dynamic>> salvarPorLote(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_quantidade')), '10');
    await tester.enterText(find.byKey(const Key('pesagem_grupo_0_peso')), '23500');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('pesagem_salvar')));
    await tester.tap(find.byKey(const Key('pesagem_salvar')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final ops = await tester.runAsync(() => store.outbox('u1'));
    return jsonDecode(ops!.first.payloadJson!) as Map<String, dynamic>;
  }

  testWidgets('por lote: sugere a idade programada pela idade do lote e envia junto', (tester) async {
    await gravarLote(tester); // 35 dias, sem perfil nem abate previsto: perfil pesado
    await pump(tester, modo: ModoPesagem.porLote, opcoes: true);
    expect(find.text('Idade programada da ficha (perfil pesado)'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(find.byKey(const Key('idade_programada_35')));
    expect(chip.selected, isTrue);
    expect(find.byKey(const Key('idade_programada_sugerida')), findsOneWidget);
    final p = await salvarPorLote(tester);
    expect(p['idade_programada'], 35);
    expect(p['metodo'], 'grupo', reason: 'a pesagem por lote continua igual');
    await finish(tester);
  });

  testWidgets('por lote: trocar a idade ou marcar fora do plano', (tester) async {
    await gravarLote(tester);
    await pump(tester, modo: ModoPesagem.porLote, opcoes: true);
    await tester.tap(find.byKey(const Key('idade_programada_nenhuma')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('idade_programada_sugerida')), findsNothing);
    final p = await salvarPorLote(tester);
    expect(p.containsKey('idade_programada'), isFalse);
    await finish(tester);
  });
}
