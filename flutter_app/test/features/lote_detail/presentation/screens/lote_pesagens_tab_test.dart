import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/grafico_evolucao_peso.dart';
import 'package:egranja_flutter/features/lote_detail/domain/curva_padrao.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/pesagem.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/tabs/lote_pesagens_tab.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Aba de pesagens (pacote Granjex): curva real x padrão no topo, lista
/// compacta com diferença ao padrão e estado vazio conforme o perfil.
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  String iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  final hoje = DateTime.now();
  final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(const Duration(days: 35));

  Future<void> gravar(WidgetTester tester, {bool comPesagens = true}) async {
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'galpao', {'id': 'g-1', 'granja_id': 'gr-1', 'nome': 'Galpão 3'});
      await store.applyServerRecord('u1', 'lote', {
        'id': 'lote-1',
        'galpao_id': 'g-1',
        'data_alojamento': iso(aloj),
        'quantidade': 20000,
        'tipo': 'Misto',
        'linhagem': 'Cobb 500',
        'status': 'ativo',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });
      if (!comPesagens) return;
      // Dia 35, ave a ave, vinda do servidor com padrão e estatística.
      await store.applyServerRecord('u1', 'pesagem', {
        'id': 'p-35',
        'lote_id': 'lote-1',
        'data': iso(aloj.add(const Duration(days: 35))),
        'quantidade_total': 30,
        'peso_total_g': 30 * 2300.0,
        'peso_medio_g': 2300.0,
        'idade_dias': 35,
        'metodo': 'ave_a_ave',
        'cv_pct': 9.1,
        'uniformidade_pct': 83.3,
        'peso_padrao_g': 2348.0,
        'desvio_pct': -2.0,
        'items': <Map<String, dynamic>>[],
        'created_at': '2026-01-01T00:00:00Z',
      });
      // Dia 28, por lote, criada offline: sem idade/padrão (calcula pela curva).
      await store.applyServerRecord('u1', 'pesagem', {
        'id': 'p-28',
        'lote_id': 'lote-1',
        'data': iso(aloj.add(const Duration(days: 28))),
        'quantidade_total': 50,
        'peso_total_g': 50 * 1400.0,
        'peso_medio_g': 1400.0,
        'metodo': 'grupo',
        'items': <Map<String, dynamic>>[],
        'created_at': '2026-01-01T00:00:00Z',
      });
    });
  }

  Future<void> pump(WidgetTester tester, {String? papel = 'proprietario', Size size = const Size(420, 1600)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...offlineOverrides(store),
        databaseProvider.overrideWithValue(db),
        papelNoLoteProvider.overrideWith((ref, id) async => papel),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(body: LotePesagensTab(loteId: 'lote-1')),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('curva no topo e lista com método, idade, média e diferença', (tester) async {
    await gravar(tester);
    await pump(tester);

    expect(find.byKey(const Key('pesagens_curva')), findsOneWidget);
    expect(find.byKey(const Key('grafico_curva_peso')), findsOneWidget);
    expect(find.text('Peso médio pesado'), findsOneWidget);
    expect(find.textContaining('Padrão: Cobb 500'), findsOneWidget);
    expect(find.text('2 pesagens'), findsOneWidget);

    // Ave a ave: dados do servidor.
    expect(find.textContaining('35 dias'), findsOneWidget);
    expect(find.text('Ave a ave (30 aves)'), findsOneWidget);
    expect(find.text('Uniformidade 83,3%'), findsOneWidget);
    expect(find.text('CV 9,1%'), findsOneWidget);
    expect(find.text('2.300 g'), findsOneWidget);
    expect(find.text('−48 g (−2%)'), findsOneWidget);

    // Por lote offline: idade e padrão (1.665 g no dia 28) pela curva.
    expect(find.textContaining('28 dias'), findsOneWidget);
    expect(find.text('Por lote (50 aves)'), findsOneWidget);
    final padrao28 = CurvaPadrao.daLinhagem('Cobb 500')!.pesoNoDia(28)!;
    final pct = ((1400 - padrao28) / padrao28 * 1000).round() / 10;
    expect(pct, lessThan(-10), reason: 'bem abaixo do padrão → crítico');
    expect(find.byKey(const Key('pesagem_linha_p-28_desvio')), findsOneWidget);
    expect(find.byKey(const Key('pesagem_linha_p-28_uniformidade')), findsNothing);

    // Ordem: mais recente primeiro.
    final y35 = tester.getTopLeft(find.byKey(const Key('pesagem_linha_p-35'))).dy;
    final y28 = tester.getTopLeft(find.byKey(const Key('pesagem_linha_p-28'))).dy;
    expect(y35, lessThan(y28));

    // Detalhe.
    await tester.tap(find.byKey(const Key('pesagem_linha_p-35')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pesagem_detalhe')), findsOneWidget);
    expect(find.text('Padrão: 2.348 g'), findsOneWidget);
    expect(find.textContaining('Dentro do esperado'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('vazio: quem grava vê CTA; quem só consulta não', (tester) async {
    await gravar(tester, comPesagens: false);
    await pump(tester);
    expect(find.byKey(const Key('pesagens_vazio')), findsOneWidget);
    expect(find.text('Nova pesagem'), findsOneWidget);
    expect(find.textContaining('30 é o recomendado'), findsOneWidget);
    await finish(tester);

    await pump(tester, papel: 'visualizador');
    expect(find.byKey(const Key('pesagens_vazio')), findsOneWidget);
    expect(find.text('Nova pesagem'), findsNothing);
    await finish(tester);
  });

  testWidgets('desktop: conteúdo centralizado com largura máxima', (tester) async {
    await gravar(tester);
    await pump(tester, size: const Size(1400, 1200));
    final w = tester.getSize(find.byKey(const Key('pesagens_curva'))).width;
    expect(w, lessThanOrEqualTo(kLarguraAbaPesagens));
    final cx = tester.getCenter(find.byKey(const Key('pesagens_curva'))).dx;
    expect(cx, closeTo(700, 1));
    // Valor e selo colados à direita da linha, não soltos no meio.
    final linha = tester.getRect(find.byKey(const Key('pesagem_linha_p-28')));
    final selo = tester.getRect(find.byKey(const Key('pesagem_linha_p-28_desvio')));
    final valor = tester.getRect(find.text('1.400 g'));
    expect(linha.right - selo.right, lessThan(40));
    expect(linha.right - valor.right, lessThan(40));
    // Eixo X até a idade atual do lote (35 d), não só até a última pesagem.
    expect(tester.widget<GraficoCurvaPeso>(find.byType(GraficoCurvaPeso)).ateDia, 35);
    await finish(tester);
  });

  test('PesagemComPadrao usa o servidor e cai para a curva offline', () {
    const base = Pesagem(
      id: 'x', loteId: 'l', data: '2026-03-29', quantidadeTotal: 1,
      pesoTotal: 1700, pesoMedio: 1700, items: [], createdAt: '',
    );
    final curva = CurvaPadrao.daLinhagem('Cobb 500');
    final c = PesagemComPadrao.de(base, dataAlojamento: '2026-03-01', curva: curva);
    expect(c.idadeDias, 28);
    expect(c.padraoG, curva!.pesoNoDia(28));
    expect(c.metodoRotulo, 'Por lote (1 ave)');
    final sem = PesagemComPadrao.de(base, dataAlojamento: '2026-03-01');
    expect(sem.padraoG, isNull);
    expect(sem.diferencaPct, isNull);
  });

  testWidgets('GraficoCurvaPeso sem curva avisa em texto', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(
        body: SizedBox(width: 400, child: GraficoCurvaPeso(pontosReais: [(7, 190), (14, 480)])),
      ),
    ));
    expect(find.byKey(const Key('grafico_curva_peso')), findsOneWidget);
    expect(find.byKey(const Key('grafico_sem_curva')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Última: 480 g aos 14 dias')), findsOneWidget);
  });
}
