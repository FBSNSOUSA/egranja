import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/widgets/area_segura.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagem_padrao_provider.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/screens/forms/novo_recebimento_screen.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

class _PadraoEmMemoria extends PesagemPadraoStore {
  PesagemPadrao valor = PesagemPadrao.vazio;

  @override
  Future<PesagemPadrao> ler() async => valor;

  @override
  Future<void> salvar(PesagemPadrao p) async => valor = p;
}

const _causas = [
  CausaMortalidade(codigo: 'Natural', nome: 'Natural'),
  CausaMortalidade(codigo: 'Refugo', nome: 'Refugo', grupoFicha: 'refugo_caquetico', tiposAceitos: 'eliminado'),
];

/// Altura da barra de navegação do Android simulada (3 botões: 48 dp).
const _barraNavegacao = 48.0;

/// Celular do produtor (390 x 844).
const _celular = Size(390, 844);

/// Formulários do dia a dia no celular do produtor (relato do primeiro uso
/// real): abrem prontos para digitar, o Salvar fica sempre visível e acima
/// da barra de navegação do Android, e nada embola com a fonte grande do
/// sistema (Android vai até 2.0).
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Future<void> gravarLote(WidgetTester tester) async {
    final hoje = DateTime.now();
    final aloj = DateTime(hoje.year, hoje.month, hoje.day).subtract(const Duration(days: 35));
    final iso = '${aloj.year}-${aloj.month.toString().padLeft(2, '0')}-${aloj.day.toString().padLeft(2, '0')}';
    await tester.runAsync(() async {
      await store.applyServerRecord('u1', 'galpao', {
        'id': 'g-1',
        'granja_id': 'gr-1',
        'nome': 'Galpão 3 do Sítio Bicudos',
      });
      await store.applyServerRecord('u1', 'lote', {
        'id': 'lote-1',
        'galpao_id': 'g-1',
        'data_alojamento': iso,
        'quantidade': 20000,
        'tipo': 'Misto',
        'linhagem': 'Cobb 500',
        'status': 'ativo',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });
    });
  }

  /// Abre [tela] como no app: por cima do início, num Scaffold, com a barra
  /// de navegação do Android embaixo e a escala de fonte do sistema.
  Future<void> abrir(WidgetTester tester, Widget tela, {double escala = 1.0}) async {
    tester.view.physicalSize = _celular;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: _barraNavegacao);
    tester.view.viewPadding = const FakeViewPadding(bottom: _barraNavegacao);
    tester.platformDispatcher.textScaleFactorTestValue = escala;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('inicio')),
        ),
        GoRoute(
          path: '/form',
          builder: (_, _) => Scaffold(
            appBar: AppBar(title: const Text('Registro')),
            body: tela,
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...offlineOverrides(store),
          databaseProvider.overrideWithValue(db),
          pesagemPadraoStoreProvider.overrideWithValue(_PadraoEmMemoria()),
          causasMortalidadeProvider.overrideWith((ref) async => _causas),
          papelNoLoteProvider.overrideWith((ref, id) async => 'proprietario'),
        ],
        child: MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
      ),
    );
    router.push('/form');
    await tester.pumpAndSettle();
  }

  Future<void> fechar(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  /// Rola a lista do formulário até [chave] aparecer (a lista só monta o
  /// que está perto da tela).
  Future<void> mostrar(WidgetTester tester, String chave) async {
    final alvo = find.byKey(Key(chave));
    if (alvo.evaluate().isEmpty) {
      await tester.scrollUntilVisible(alvo, 200, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(alvo);
    await tester.pumpAndSettle();
  }

  /// O botão [chave] está inteiro na tela, recebe toque e fica acima da
  /// barra de navegação.
  void esperarAcimaDaBarra(WidgetTester tester, String chave) {
    final botao = find.byKey(Key(chave));
    expect(botao, findsOneWidget);
    expect(botao.hitTestable(), findsOneWidget, reason: '$chave precisa receber o toque');
    final r = tester.getRect(botao);
    expect(r.top, greaterThanOrEqualTo(0));
    expect(
      r.bottom,
      lessThanOrEqualTo(_celular.height - _barraNavegacao),
      reason: '$chave não pode ficar atrás da barra de navegação do Android',
    );
  }

  group('áreas seguras (barra de navegação do Android)', () {
    testWidgets('FabPosicionado e RodapeFixo ficam acima dos 48 dp da barra', (tester) async {
      tester.view.physicalSize = _celular;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: _barraNavegacao);
      tester.view.viewPadding = const FakeViewPadding(bottom: _barraNavegacao);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      const SizedBox.expand(),
                      FabPosicionado(
                        child: FloatingActionButton(
                          key: const Key('fab'),
                          onPressed: () {},
                          child: const Icon(Icons.add),
                        ),
                      ),
                    ],
                  ),
                ),
                RodapeFixo(
                  child: FilledButton(key: const Key('salvar'), onPressed: () {}, child: const Text('Salvar')),
                ),
              ],
            ),
          ),
        ),
      );
      esperarAcimaDaBarra(tester, 'salvar');
      // O FAB fica acima do rodapé, que já está acima da barra.
      expect(
        tester.getRect(find.byKey(const Key('fab'))).bottom,
        lessThanOrEqualTo(tester.getRect(find.byKey(const Key('rodape_fixo'))).top),
      );
    });

    testWidgets('sem rodapé, o FAB soma a barra de navegação à margem', (tester) async {
      tester.view.physicalSize = _celular;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: _barraNavegacao);
      tester.view.viewPadding = const FakeViewPadding(bottom: _barraNavegacao);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const SizedBox.expand(),
                FabPosicionado(
                  child: FloatingActionButton(key: const Key('fab'), onPressed: () {}, child: const Icon(Icons.add)),
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.getRect(find.byKey(const Key('fab'))).bottom, _celular.height - _barraNavegacao - 16);
    });
  });

  group('pesagem: abre pronta para pesar', () {
    testWidgets('peso do grupo no topo, focado, sem rolar; data e tara recolhidas', (tester) async {
      await gravarLote(tester);
      await abrir(tester, const NovaPesagemScreen(loteId: 'lote-1'));

      final peso = find.byKey(const Key('pesagem_grupo_0_peso'));
      expect(peso, findsOneWidget);
      final campo = tester.widget<EditableText>(find.descendant(of: peso, matching: find.byType(EditableText)));
      expect(campo.focusNode.hasFocus, isTrue, reason: 'abre com o cursor no peso');

      // Visível sem rolar: acima do rodapé do Salvar.
      final rodape = tester.getRect(find.byKey(const Key('pesagem_salvar')));
      expect(tester.getRect(peso).bottom, lessThan(rodape.top));
      // D144: só o "Preencher com foto" (48 dp) fica acima do peso.
      expect(tester.getRect(peso).top, lessThan(320), reason: 'o peso é o primeiro campo');
      // O peso vem antes das aves do grupo.
      expect(
        tester.getRect(peso).top,
        lessThan(tester.getRect(find.byKey(const Key('pesagem_grupo_0_quantidade'))).top),
      );

      // Data, idade e tara só ao abrir "Data, idade da ficha e tara".
      expect(find.byKey(const Key('pesagem_data')), findsNothing);
      expect(find.byKey(const Key('pesagem_tara')), findsNothing);
      await mostrar(tester, 'pesagem_opcoes');
      expect(find.textContaining('Hoje'), findsOneWidget, reason: 'o resumo diz a data sem abrir');
      await tester.tap(find.byKey(const Key('pesagem_opcoes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pesagem_data')), findsOneWidget);
      expect(find.byKey(const Key('pesagem_tara')), findsOneWidget);

      esperarAcimaDaBarra(tester, 'pesagem_salvar');
      expect(tester.takeException(), isNull);
      await fechar(tester);
    });

    for (final escala in [1.3, 1.5, 2.0]) {
      testWidgets('fonte $escala: nada vaza e o Salvar segue visível', (tester) async {
        await gravarLote(tester);
        await abrir(tester, const NovaPesagemScreen(loteId: 'lote-1'), escala: escala);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pesagem_grupo_0_peso')).hitTestable(), findsOneWidget);
        esperarAcimaDaBarra(tester, 'pesagem_salvar');
        // Com peso: painel e rótulo longo do Salvar ("Salvar pesagem · 10 aves").
        await tester.enterText(find.byKey(const Key('pesagem_grupo_0_peso')), '9000');
        await mostrar(tester, 'pesagem_grupo_0_quantidade');
        await tester.enterText(find.byKey(const Key('pesagem_grupo_0_quantidade')), '10');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        esperarAcimaDaBarra(tester, 'pesagem_salvar');
        // Abrir as opções e trocar de modo também não embola.
        await mostrar(tester, 'pesagem_opcoes');
        await tester.tap(find.byKey(const Key('pesagem_opcoes')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await mostrar(tester, 'pesagem_modo_aveAAve');
        await tester.tap(find.byKey(const Key('pesagem_modo_aveAAve')));
        await tester.pumpAndSettle();
        // Com grupo preenchido, a troca pede confirmação (o diálogo também cabe).
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('pesagem_trocar_modo_confirmar')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pesagem_ave_peso')), findsOneWidget);
        await fechar(tester);
      });
    }
  });

  group('mortalidade: contadores no topo', () {
    testWidgets('os 4 contadores primeiro, data de hoje abaixo e Salvar fixo', (tester) async {
      await gravarLote(tester);
      await abrir(tester, const NovaMortalidadeScreen(loteId: 'lote-1'));
      final natural = tester.getRect(find.byKey(const Key('contador_natural')));
      // D144: só o "Preencher com foto" (48 dp) fica entre a faixa e os contadores.
      expect(natural.top, lessThan(320), reason: 'contadores logo abaixo da faixa do lote');
      expect(find.byKey(const Key('contador_natural_mais')).hitTestable(), findsOneWidget);
      // Data abaixo dos contadores.
      expect(
        tester.getRect(find.byKey(const Key('contador_outros'))).top,
        lessThan(tester.getRect(find.byKey(const Key('mortalidade_data'))).top),
      );
      esperarAcimaDaBarra(tester, 'mortalidade_rapido_salvar');
      expect(tester.takeException(), isNull);
      await fechar(tester);
    });

    for (final escala in [1.3, 1.5, 2.0]) {
      testWidgets('fonte $escala: contadores e Salvar sem embolar', (tester) async {
        await gravarLote(tester);
        await abrir(tester, const NovaMortalidadeScreen(loteId: 'lote-1'), escala: escala);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('contador_natural_mais')).hitTestable(), findsOneWidget);
        await tester.tap(find.byKey(const Key('contador_natural_mais')));
        await tester.pumpAndSettle();
        esperarAcimaDaBarra(tester, 'mortalidade_rapido_salvar');
        // Modo detalhado (causa e observação) também cabe.
        await mostrar(tester, 'mortalidade_modo');
        await tester.tap(find.byKey(const Key('mortalidade_modo')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        esperarAcimaDaBarra(tester, 'mortalidade_salvar');
        await fechar(tester);
      });
    }
  });

  group('receber ração: quantidade e tipo no topo', () {
    testWidgets('quantidade focada, tipo logo abaixo e NF em "Mais detalhes"', (tester) async {
      await gravarLote(tester);
      await abrir(tester, const NovoRecebimentoScreen(loteId: 'lote-1'));
      final qtd = find.byKey(const Key('recebimento_quantidade'));
      final campo = tester.widget<EditableText>(find.descendant(of: qtd, matching: find.byType(EditableText)));
      expect(campo.focusNode.hasFocus, isTrue);
      expect(tester.getRect(qtd).top, lessThan(tester.getRect(find.byKey(const Key('recebimento_tipo_racao'))).top));
      expect(find.byKey(const Key('recebimento_nf_numero')), findsNothing);
      expect(find.byKey(const Key('movimento_recebimento_fabrica')), findsNothing);
      await mostrar(tester, 'recebimento_mais_detalhes');
      await tester.tap(find.byKey(const Key('recebimento_mais_detalhes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('recebimento_nf_numero')), findsOneWidget);
      esperarAcimaDaBarra(tester, 'recebimento_salvar');
      expect(find.text('Salvar recebimento'), findsOneWidget);
      await fechar(tester);
    });

    for (final escala in [1.3, 1.5, 2.0]) {
      testWidgets('fonte $escala: campos, chips e Salvar sem embolar', (tester) async {
        await gravarLote(tester);
        await abrir(tester, const NovoRecebimentoScreen(loteId: 'lote-1'), escala: escala);
        expect(tester.takeException(), isNull);
        esperarAcimaDaBarra(tester, 'recebimento_salvar');
        await mostrar(tester, 'recebimento_mais_detalhes');
        await tester.tap(find.byKey(const Key('recebimento_mais_detalhes')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await mostrar(tester, 'recebimento_nf_serie');
        expect(tester.takeException(), isNull);
        await fechar(tester);
      });
    }
  });
}
