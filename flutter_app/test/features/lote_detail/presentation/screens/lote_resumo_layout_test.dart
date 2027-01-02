import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/lote_detail_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/lote_detail_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/tabs/lote_resumo_tab.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/lote_detalhe_cabecalho.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_provider.dart';

class _MockApi extends Mock implements ApiClient {}

class _MockAuthRepo extends Mock implements AuthRepository {}

class _Auth extends AuthNotifier {
  _Auth(AuthState s) : super(repository: _MockAuthRepo()) {
    state = s;
  }
}

/// Detalhe com estado fixo: nada vai ao servidor.
class _Detalhe extends LoteDetailNotifier {
  _Detalhe(LoteDetailState s) : super(api: _MockApi(), loteId: 'l1') {
    state = s;
  }

  @override
  Future<void> fetchIndicadores({bool forceRefresh = false}) async {}
  @override
  Future<void> fetchDadosGraficoPeso() async {}
  @override
  Future<void> fetchDadosGraficoMortalidade() async {}
}

Map<String, dynamic> _ind({double mortalidadePct = 4.0, double desvioPeso = 0}) => {
  'lote_id': 'l1',
  'dias_de_vida': 41,
  'semana_de_vida': 6,
  'aves_vivas': 19200,
  'aves_alojadas': 20000,
  'mortalidade_total': 800,
  'mortes_hoje': 12,
  'mortalidade_pct': mortalidadePct,
  'mortalidade_aceitavel_pct': 3.3,
  'viabilidade': 96.0,
  'data_pesagem': '2026-02-05T00:00:00Z',
  'idade_pesagem': 35,
  'dias_desde_pesagem': 6,
  'ultimo_peso_medio': 2348.0,
  'peso_padrao_g': 2348.0,
  'desvio_peso_pct': desvioPeso,
  'cv_pct': 9.5,
  'uniformidade_pct': 82.0,
  'gpd': 65.9,
  'ica': 1.468,
  'iea': 0.681,
  'iep': 430.7,
  'classificacao_iep': 'Excelente',
  'consumo_agua_ml_ave': 182.3,
  'relacao_agua_racao': 1.8,
  'densidade_aves_m2': 8.0,
};

Lote _lote({String status = 'ativo'}) => Lote.fromJson({
  'id': 'l1',
  'galpao_id': 'g1',
  'galpao_nome': 'Galpão 3',
  'data_alojamento': '2026-01-01',
  'data_prevista_abate': '2026-02-12',
  'quantidade': 20000,
  'tipo': 'Misto',
  'linhagem': 'Cobb 500',
  'status': status,
  'created_at': '2026-01-01T00:00:00Z',
  'updated_at': '2026-01-01T00:00:00Z',
});

const _produtor = AuthState(
  status: AuthStatus.authenticated,
  user: User(id: 'u1', login: 'p', nome: 'Joao Silva', tipo: 'produtor'),
);

Future<void> _pump(
  WidgetTester t,
  Widget child, {
  required LoteDetailState state,
  String? papel = 'proprietario',
  Size tamanho = const Size(390, 844),
  bool settle = true,
  String tipo = 'produtor',
  double escala = 1.0,
  double barraNavegacao = 0,
}) async {
  t.view.physicalSize = tamanho;
  t.view.devicePixelRatio = 1;
  t.view.padding = FakeViewPadding(bottom: barraNavegacao);
  t.view.viewPadding = FakeViewPadding(bottom: barraNavegacao);
  t.platformDispatcher.textScaleFactorTestValue = escala;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        loteDetailProvider.overrideWith((ref, id) => _Detalhe(state)),
        papelNoLoteProvider.overrideWith((ref, id) async => papel),
        authNotifierProvider.overrideWith(
          (ref) => _Auth(
            tipo == 'produtor'
                ? _produtor
                : AuthState(
                    status: AuthStatus.authenticated,
                    user: User(id: 'u2', login: 't', nome: 'Ana Técnica', tipo: tipo),
                  ),
          ),
        ),
        predicaoPesoProvider.overrideWith(
          (ref, p) async => const PredicaoResposta(motivo: 'Registre ao menos uma pesagem.'),
        ),
        anomaliasLoteProvider.overrideWith((ref, p) async => const AnomaliasResposta(anomalias: [])),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: child),
      ),
    ),
  );
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }
}

LoteDetailState _carregado({double mortalidadePct = 4.0, String status = 'ativo'}) => LoteDetailState(
  lote: _lote(status: status),
  indicadores: Indicadores.fromJson(_ind(mortalidadePct: mortalidadePct)),
);

void main() {
  group('Resumo do lote: layout', () {
    testWidgets('celular 390, produtor: ações do dia, 4 números e o resto recolhido', (t) async {
      await _pump(t, const LoteResumoTab(loteId: 'l1'), state: _carregado());
      // As três ações do dia, grandes, antes dos números.
      for (final k in ['racao', 'pesagem', 'mortalidade']) {
        expect(t.getSize(find.byKey(Key('acao_registrar_$k'))).height, greaterThanOrEqualTo(72));
      }
      expect(
        t.getTopLeft(find.byKey(const Key('acao_registrar_mortalidade'))).dy,
        lessThan(t.getTopLeft(find.byKey(const Key('card_mortalidade'))).dy),
      );
      final mort = t.getSize(find.byKey(const Key('card_mortalidade')));
      expect(mort.width, inInclusiveRange(150, 200), reason: '2 colunas em 358 px úteis');
      // a fonte de teste (Ahem) é bem mais larga que a Inter: margem folgada
      expect(mort.height, lessThan(280));
      expect(t.getSize(find.byKey(const Key('card_peso'))).height, mort.height);
      expect(find.text('Mortalidade acumulada'), findsOneWidget);
      // Técnicos (CA, uniformidade, IEP) e gráficos: só ao abrir.
      expect(find.text('Conversão alimentar (CA)'), findsNothing);
      expect(find.byKey(const Key('legenda_pesagem')), findsNothing);
      expect(find.byKey(const Key('card_iep')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('resumo_ver_tudo')));
      await t.tap(find.byKey(const Key('resumo_ver_tudo')));
      await t.pumpAndSettle();
      expect(find.text('Conversão alimentar (CA)'), findsOneWidget);
      expect(find.text('1,468'), findsOneWidget);
      expect(find.byKey(const Key('legenda_pesagem')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('celular 390, técnico: visão completa, como antes', (t) async {
      await _pump(
        t,
        const LoteResumoTab(loteId: 'l1'),
        state: _carregado(),
        tipo: 'tecnico',
      );
      expect(find.byKey(const Key('resumo_ver_tudo')), findsNothing);
      expect(find.text('Conversão alimentar (CA)'), findsOneWidget);
      expect(find.byKey(const Key('legenda_pesagem')), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    for (final escala in [1.3, 1.5, 2.0]) {
      testWidgets('detalhe no celular com fonte $escala: cabeçalho curto, nada vaza e o + não cobre o Resumo', (
        t,
      ) async {
        await _pump(
          t,
          const LoteDetailScreen(loteId: 'l1'),
          state: _carregado(),
          escala: escala,
          barraNavegacao: 48,
        );
        expect(t.takeException(), isNull);
        // Cabeçalho do produtor: nome + situação e os 3 números curtos.
        final cab = find.byKey(const Key('lote_detalhe_cabecalho_simples'));
        expect(cab, findsOneWidget);
        expect(find.byKey(const Key('lote_detalhe_cabecalho')), findsNothing);
        expect(t.getSize(cab).height, lessThan(escala * 110), reason: 'no máximo ~3 linhas de texto');
        expect(find.textContaining('alojadas'), findsNothing);
        // No Resumo o + some: os botões do dia e "Outros registros" ficam ali.
        expect(find.byTooltip('Ações rápidas'), findsNothing);
        expect(find.byKey(const Key('acao_registrar_pesagem')), findsOneWidget);
        final outros = find.byKey(const Key('acao_outros_registros'));
        await t.ensureVisible(outros);
        await t.pumpAndSettle();
        await t.tap(outros);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Consumo de ração'), findsOneWidget);
        final whats = t.getRect(find.text('WhatsApp'));
        expect(whats.bottom, lessThanOrEqualTo(844 - 48), reason: 'folha acima da barra do Android');
        await t.tapAt(const Offset(200, 60));
        await t.pumpAndSettle();
        // Ver tudo aberto, com a fonte grande.
        await t.scrollUntilVisible(
          find.byKey(const Key('resumo_ver_tudo')),
          300,
          scrollable: find.byType(Scrollable).last,
        );
        await t.tap(find.byKey(const Key('resumo_ver_tudo')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('desktop 1280: cartões não esticam (4 colunas, largura máxima)', (t) async {
      await _pump(
        t,
        const LarguraConteudo(child: LoteResumoTab(loteId: 'l1')),
        state: _carregado(),
        tamanho: const Size(1280, 900),
      );
      final grade = t.getSize(find.byKey(const Key('grade_indicadores')));
      expect(grade.width, lessThanOrEqualTo(GranjexEspaco.larguraConteudo));
      final mort = t.getSize(find.byKey(const Key('card_mortalidade')));
      expect(mort.width, lessThanOrEqualTo(270));
      // a fonte de teste (Ahem) é bem mais larga que a Inter: margem folgada
      expect(mort.height, lessThan(280));
      // a faixa de registro tem as 4 ações numa linha só
      final y = {
        for (final k in ['mortalidade', 'racao', 'agua', 'pesagem'])
          t.getTopLeft(find.byKey(Key('acao_registrar_$k'))).dy,
      };
      expect(y.length, 1);
    });
  });

  group('Resumo do lote: estado com ícone e texto', () {
    testWidgets('mortalidade até 25% acima da referência: atenção', (t) async {
      await _pump(t, const LoteResumoTab(loteId: 'l1'), state: _carregado(mortalidadePct: 4.0));
      final card = find.byKey(const Key('card_mortalidade'));
      expect(find.descendant(of: card, matching: find.byIcon(Icons.warning_amber_rounded)), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Atenção')), findsOneWidget);
      expect(find.text('Atenção: mortalidade acumulada. Confira o galpão.'), findsOneWidget);
      // peso no padrão: ok com ícone e texto
      final peso = find.byKey(const Key('card_peso'));
      expect(find.descendant(of: peso, matching: find.byIcon(Icons.check_circle)), findsOneWidget);
      expect(find.descendant(of: peso, matching: find.text('Dentro do esperado')), findsOneWidget);
    });

    testWidgets('mortalidade bem acima da referência: fora do esperado', (t) async {
      await _pump(t, const LoteResumoTab(loteId: 'l1'), state: _carregado(mortalidadePct: 6.0));
      final card = find.byKey(const Key('card_mortalidade'));
      expect(find.descendant(of: card, matching: find.byIcon(Icons.cancel)), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Fora do esperado')), findsOneWidget);
      expect(find.textContaining('Fora do esperado: mortalidade acumulada'), findsOneWidget);
    });

    testWidgets('tudo na referência: faixa verde com texto', (t) async {
      await _pump(t, const LoteResumoTab(loteId: 'l1'), state: _carregado(mortalidadePct: 2.0));
      expect(find.text('Indicadores dentro do esperado para a idade.'), findsOneWidget);
    });
  });

  group('Resumo do lote: permissões', () {
    testWidgets('proprietário vê o registro do dia e o finalizar', (t) async {
      await _pump(t, const LoteResumoTab(loteId: 'l1'), state: _carregado());
      expect(find.byKey(const Key('acoes_registro')), findsOneWidget);
      for (final k in ['racao', 'pesagem', 'mortalidade']) {
        final alvo = find.byKey(Key('acao_registrar_$k'));
        expect(alvo, findsOneWidget);
        expect(t.getSize(alvo).height, greaterThanOrEqualTo(48), reason: 'alvo grande para luva');
      }
      expect(find.bySemanticsLabel('Receber ração'), findsOneWidget);
      expect(find.byKey(const Key('botao_finalizar_lote')), findsOneWidget);
    });

    testWidgets('proprietário no computador: as 4 ações de sempre', (t) async {
      await _pump(
        t,
        const LoteResumoTab(loteId: 'l1'),
        state: _carregado(),
        tamanho: const Size(1280, 900),
      );
      for (final k in ['mortalidade', 'racao', 'agua', 'pesagem']) {
        expect(find.byKey(Key('acao_registrar_$k')), findsOneWidget);
      }
      expect(find.bySemanticsLabel('Registrar ração'), findsOneWidget);
    });

    for (final papel in ['visualizador', 'tecnico']) {
      testWidgets('$papel: somente leitura, sem botões de registro nem finalizar', (t) async {
        await _pump(
          t,
          const LoteResumoTab(loteId: 'l1'),
          state: _carregado(),
          papel: papel,
        );
        expect(find.byKey(const Key('acoes_registro')), findsNothing);
        expect(find.byKey(const Key('botao_finalizar_lote')), findsNothing);
        expect(find.bySemanticsLabel(RegExp('^Registrar')), findsNothing);
        // e nada de texto de bloqueio: o lote abre normalmente para consulta
        expect(find.textContaining(RegExp('somente leitura', caseSensitive: false)), findsNothing);
        expect(find.byKey(const Key('card_mortalidade')), findsOneWidget);
      });
    }

    testWidgets('operador registra, mas não finaliza', (t) async {
      await _pump(
        t,
        const LoteResumoTab(loteId: 'l1'),
        state: _carregado(),
        papel: 'operador',
      );
      expect(find.byKey(const Key('acoes_registro')), findsOneWidget);
      expect(find.byKey(const Key('botao_finalizar_lote')), findsNothing);
    });

    testWidgets('lote finalizado: sem registro do dia', (t) async {
      await _pump(
        t,
        const LoteResumoTab(loteId: 'l1'),
        state: _carregado(status: 'finalizado'),
      );
      expect(find.byKey(const Key('acoes_registro')), findsNothing);
      expect(find.byKey(const Key('botao_finalizar_lote')), findsNothing);
    });

    testWidgets('detalhe: sem ações rápidas para quem só consulta (WhatsApp e IA de campo gravam)', (t) async {
      await _pump(
        t,
        const LoteDetailScreen(loteId: 'l1'),
        state: _carregado(),
        papel: 'visualizador',
      );
      expect(find.byTooltip('Ações rápidas'), findsNothing);
    });

    for (final largura in [390.0, 1280.0]) {
      testWidgets('detalhe $largura: faixa das abas de ponta a ponta e abas alinhadas ao cabeçalho', (t) async {
        await _pump(
          t,
          const LoteDetailScreen(loteId: 'l1'),
          state: _carregado(),
          tamanho: Size(largura, 900),
        );
        expect(t.getSize(find.byKey(const Key('lote_abas_faixa'))).width, largura);
        final aba = t.getTopLeft(find.text('Resumo').first).dx;
        final titulo = t.getTopLeft(find.text('Galpão 3').first).dx;
        expect(aba, closeTo(titulo, 1), reason: 'aba Resumo começa onde começa o texto do cabeçalho');
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('detalhe: + com registro para o técnico, acima da barra do Android', (t) async {
      await _pump(
        t,
        const LoteDetailScreen(loteId: 'l1'),
        state: _carregado(),
        tipo: 'tecnico',
        barraNavegacao: 48,
      );
      expect(
        find.byKey(const Key('lote_detalhe_cabecalho')),
        findsOneWidget,
        reason: 'técnico mantém o cabeçalho completo',
      );
      expect(t.getRect(find.byTooltip('Ações rápidas')).bottom, lessThanOrEqualTo(844 - 48));
      await t.tap(find.byTooltip('Ações rápidas'));
      await t.pumpAndSettle();
      expect(find.text('Pesagem'), findsWidgets);
      expect(find.text('WhatsApp'), findsOneWidget);
    });
  });

  group('Resumo do lote: carregando e sem sinal', () {
    testWidgets('carregando: esqueleto no formato da grade e mensagem curta', (t) async {
      await _pump(t, const LoteResumoTab(loteId: 'l1'), state: const LoteDetailState(isLoading: true), settle: false);
      expect(find.byKey(const Key('skeleton_resumo_lote')), findsOneWidget);
      expect(find.text('Carregando indicadores do lote…'), findsOneWidget);
    });

    testWidgets('sem sinal com o lote no aparelho: aviso calmo e registro liberado', (t) async {
      await _pump(
        t,
        const LoteResumoTab(loteId: 'l1'),
        state: LoteDetailState(
          lote: _lote(),
          errorMessage:
              'Sem conexão: os indicadores aparecem quando houver sinal. Os registros podem ser feitos normalmente.',
        ),
        papel: null,
      );
      expect(find.textContaining('os indicadores aparecem quando houver sinal'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
      expect(find.byKey(const Key('acoes_registro')), findsOneWidget);
    });
  });

  group('Cabeçalho do detalhe', () {
    testWidgets('galpão, linhagem e sexo, idade, aves e apanha', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: LoteDetalheCabecalho(
              lote: _lote(),
              indicadores: Indicadores.fromJson(_ind()),
              hoje: DateTime(2026, 2, 10),
            ),
          ),
        ),
      );
      expect(find.text('Galpão 3'), findsOneWidget);
      expect(find.text('Ativo'), findsOneWidget);
      expect(find.text('Cobb 500 · Misto · alojado em 01/01/2026'), findsOneWidget);
      expect(find.text('41'), findsOneWidget);
      expect(find.text('dias de vida'), findsOneWidget);
      expect(find.text('19.200'), findsOneWidget);
      expect(find.text('de 20.000 alojadas'), findsOneWidget);
      expect(find.text('12/02'), findsOneWidget);
      expect(find.text('em 2 dias'), findsOneWidget);
    });

    testWidgets('sem indicadores (sem sinal) usa o lote do aparelho', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LoteDetalheCabecalho(lote: _lote(), hoje: DateTime(2026, 1, 22)),
          ),
        ),
      );
      expect(find.text('21'), findsOneWidget);
      expect(find.text('20.000'), findsOneWidget);
    });

    testWidgets('compacto (ao rolar no celular): uma linha com galpão, dia e aves', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            // Como na tela: dentro de uma Column (altura livre).
            body: Column(
              children: [
                LoteDetalheCabecalho(
                  lote: _lote(),
                  indicadores: Indicadores.fromJson(_ind()),
                  hoje: DateTime(2026, 2, 10),
                  compacto: true,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('lote_detalhe_cabecalho_compacto')), findsOneWidget);
      expect(find.byKey(const Key('lote_detalhe_cabecalho')), findsNothing);
      expect(find.text('Galpão 3'), findsOneWidget);
      expect(find.text('Dia 41 · 19.200 aves'), findsOneWidget);
      expect(find.text('dias de vida'), findsNothing);
      expect(t.getSize(find.byKey(const Key('lote_detalhe_cabecalho_compacto'))).height, lessThan(48));
    });

    test('prazo da apanha em pt-BR', () {
      final hoje = DateTime(2026, 2, 10, 15);
      expect(prazoApanha(DateTime(2026, 2, 10), hoje), 'hoje');
      expect(prazoApanha(DateTime(2026, 2, 11), hoje), 'amanhã');
      expect(prazoApanha(DateTime(2026, 2, 9), hoje), 'atrasada 1 dia');
      expect(prazoApanha(DateTime(2026, 2, 7), hoje), 'atrasada 3 dias');
      expect(sexoDoLote('Femea'), 'Fêmea');
    });
  });
}
