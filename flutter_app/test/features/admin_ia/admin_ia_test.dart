import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/admin_ia/data/admin_ia_repository.dart';
import 'package:egranja_flutter/features/admin_ia/domain/admin_ia_entities.dart';
import 'package:egranja_flutter/features/admin_ia/presentation/providers/admin_ia_providers.dart';
import 'package:egranja_flutter/features/admin_ia/presentation/screens/admin_ia_screen.dart';
import 'package:egranja_flutter/features/admin_ia/presentation/screens/provedor_form_screen.dart';

class MockRepo extends Mock implements AdminIARepository {}

class FakeInput extends Fake implements ProvedorInput {}

final _provedorJson = {
  'id': 'p1',
  'nome': 'Groq',
  'tipo_adaptador': 'openai_compat',
  'base_url': 'https://api.groq.com/openai/v1',
  'modelo': 'llama-3.3-70b',
  'capacidades': ['text'],
  'opcoes': <String, dynamic>{},
  'timeout_ms': 15000,
  'max_tokens': 800,
  'preco_entrada_por_mtok': 0.59,
  'preco_saida_por_mtok': 0.79,
  'moeda': 'USD',
  'limite_custo_mensal': 10.0,
  'externo': true,
  'ativo': true,
  'tem_chave': true,
  'api_key_last4': 'abcd',
  'breaker': 'fechado',
  'custo_mes': 2.5,
  'orcamento_esgotado': false,
  'adaptador_disponivel': true,
};

OrdemIA _ordem(List<String> nomes) => OrdemIA(ordem: {
      for (final c in kCapacidades) c: const <ProvedorRef>[],
      'text': [for (final n in nomes) ProvedorRef(id: n, nome: n)],
    });

void main() {
  setUpAll(() async {
    registerFallbackValue(FakeInput());
    await initializeDateFormatting('pt_BR');
  });

  group('entidades', () {
    test('provedor: le a API sem nunca ter a chave', () {
      final p = ProvedorIA.fromJson(_provedorJson);
      expect(p.temChave, isTrue);
      expect(p.apiKeyLast4, 'abcd');
      expect(p.limiteCustoMensal, 10.0);
      expect(p.situacao, 'Ativo');
      expect(ProvedorIA.fromJson({..._provedorJson, 'breaker': 'aberto'}).situacao, 'Fora da fila (falhas)');
      expect(ProvedorIA.fromJson({..._provedorJson, 'orcamento_esgotado': true}).situacao, 'Orçamento estourado');
      expect(ProvedorIA.fromJson({..._provedorJson, 'ativo': false}).situacao, 'Inativo');
    });

    test('input: sem chave nao envia api_key (mantem a salva); vazia remove', () {
      const base = ProvedorInput(nome: 'X', tipoAdaptador: 'gemini', modelo: 'm', capacidades: ['text']);
      expect(base.toJson().containsKey('api_key'), isFalse);
      expect(base.toJson()['base_url'], isNull);
      const remover = ProvedorInput(nome: 'X', tipoAdaptador: 'gemini', modelo: 'm', capacidades: ['text'], apiKey: '');
      expect(remover.toJson()['api_key'], '');
    });

    test('adaptadores, ordem, uso (CSV pt-BR) e auditoria', () {
      final a = AdaptadorIA.fromJson({
        'tipo': 'anthropic',
        'nome': 'Anthropic (Claude)',
        'capacidades': ['text', 'vision'],
        'presets': [
          {'nome': 'Anthropic', 'base_url': 'https://api.anthropic.com', 'modelos_sugeridos': ['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-haiku-5-5'], 'externo': true}
        ],
      });
      expect(a.presets.single.modelosSugeridos, contains('claude-haiku-5-5'));

      final o = OrdemIA.fromJson({
        'escopo_tipo': 'global',
        'ordem': {
          'text': [
            {'id': 'a', 'nome': 'Mock', 'ativo': true, 'externo': false, 'breaker': 'fechado'}
          ]
        },
        'sem_provedor': ['vision', 'audio', 'embeddings'],
      });
      expect(o.ordem['text']!.single.externo, isFalse);
      expect(o.ordem['vision'], isEmpty);
      expect(o.semProvedor, hasLength(3));

      final u = UsoIA.fromJson({
        'mes': '2026-12',
        'provedores': [
          {'provider_nome': 'Groq', 'chamadas': 10, 'falhas': 2, 'fallbacks': 1, 'custo': 0.125, 'latencia_p95_ms': 900.0}
        ],
        'dias': [
          {'dia': '2026-12-03', 'chamadas': 10, 'custo': 0.125}
        ],
        'total': {'provider_nome': 'Total', 'chamadas': 10, 'falhas': 2, 'fallbacks': 1, 'custo': 0.125},
      });
      expect(u.provedores.single.taxaFalha, 20);
      expect(u.provedores.single.taxaFallback, 10);
      expect(u.toCsv(), contains('Groq;10;2;1;0;0;0,125000;900'));

      final au = AuditoriaIA.fromJson({
        'id': 1,
        'created_at': '2026-12-03T10:00:00Z',
        'acao': 'reorder',
        'entidade': 'ordem',
        'depois': {'capacidade': 'vision'},
      });
      expect(au.acaoRotulo, 'Mudou a ordem');
      expect(au.resumo, 'Capacidade Visão');
    });
  });

  group('OrdemIANotifier', () {
    late MockRepo repo;
    setUp(() => repo = MockRepo());

    test('arrastar salva a nova ordem no servidor', () async {
      when(() => repo.ordem()).thenAnswer((_) async => _ordem(['A', 'B', 'C']));
      when(() => repo.salvarOrdem('text', ['C', 'A', 'B'])).thenAnswer((_) async => _ordem(['C', 'A', 'B']));
      final n = OrdemIANotifier(repo);
      await Future<void>.delayed(Duration.zero);
      await n.mover('text', 2, 0);
      expect(n.state.value!.ordem['text']!.map((e) => e.id), ['C', 'A', 'B']);
      verify(() => repo.salvarOrdem('text', ['C', 'A', 'B'])).called(1);
    });

    test('mover para baixo respeita a semantica do ReorderableListView', () async {
      when(() => repo.ordem()).thenAnswer((_) async => _ordem(['A', 'B', 'C']));
      when(() => repo.salvarOrdem('text', ['B', 'A', 'C'])).thenAnswer((_) async => _ordem(['B', 'A', 'C']));
      final n = OrdemIANotifier(repo);
      await Future<void>.delayed(Duration.zero);
      await n.mover('text', 0, 2);
      verify(() => repo.salvarOrdem('text', ['B', 'A', 'C'])).called(1);
    });

    test('erro do servidor volta a ordem anterior', () async {
      when(() => repo.ordem()).thenAnswer((_) async => _ordem(['A', 'B']));
      when(() => repo.salvarOrdem(any(), any()))
          .thenThrow(const ServerException(code: 'VALIDATION_ERROR', message: 'sem capacidade'));
      final n = OrdemIANotifier(repo);
      await Future<void>.delayed(Duration.zero);
      await expectLater(n.mover('text', 1, 0), throwsA(isA<ServerException>()));
      expect(n.state.value!.ordem['text']!.map((e) => e.id), ['A', 'B']);
    });
  });

  group('telas', () {
    late MockRepo repo;
    setUp(() => repo = MockRepo());

    Widget app(Widget child) => ProviderScope(
          overrides: [
            adminIARepositoryProvider.overrideWithValue(repo),
            currentUserIdProvider.overrideWithValue('admin-1'),
          ],
          child: MaterialApp(home: child),
        );

    testWidgets('provedores: card com selos, custo e testar conexao', (tester) async {
      when(() => repo.provedores()).thenAnswer((_) async => [ProvedorIA.fromJson(_provedorJson)]);
      when(() => repo.limiteDiario()).thenAnswer((_) async => 100);
      when(() => repo.testar('p1')).thenAnswer((_) async => const TesteConexao(ok: true, latenciaMs: 820, modelo: 'llama-3.3-70b'));

      await tester.pumpWidget(app(const Scaffold(body: ProvedoresTab())));
      await tester.pumpAndSettle();

      expect(find.text('Groq'), findsOneWidget);
      expect(find.text('Externo'), findsOneWidget);
      expect(find.text('Chave ••••abcd'), findsOneWidget);
      expect(find.textContaining('Custo no mês'), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn_testar_Groq')));
      await tester.pumpAndSettle();
      expect(find.text('Conexão OK · 820 ms · llama-3.3-70b'), findsOneWidget);
    });

    testWidgets('ordem: lista reordenavel com aviso de capacidade sem provedor', (tester) async {
      when(() => repo.ordem()).thenAnswer((_) async => OrdemIA(
            ordem: {
              for (final c in kCapacidades) c: const <ProvedorRef>[],
              'text': const [ProvedorRef(id: 'a', nome: 'Mock', externo: false), ProvedorRef(id: 'b', nome: 'Groq')],
            },
            semProvedor: const ['vision', 'audio', 'embeddings'],
          ));
      when(() => repo.provedores()).thenAnswer((_) async => const []);

      await tester.pumpWidget(app(const Scaffold(body: OrdemTab())));
      await tester.pumpAndSettle();

      expect(find.text('1. Mock'), findsOneWidget);
      expect(find.text('2. Groq'), findsOneWidget);
      expect(find.byType(ReorderableListView), findsNWidgets(4));
      expect(find.textContaining('Sem provedor ativo'), findsNWidgets(3));
    });

    testWidgets('formulario: preset sugere modelos e testa antes de salvar', (tester) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      when(() => repo.adaptadores()).thenAnswer((_) async => [
            const AdaptadorIA(
              tipo: 'anthropic',
              nome: 'Anthropic (Claude)',
              capacidades: ['text', 'vision'],
              baseUrlPadrao: 'https://api.anthropic.com',
              presets: [
                PresetIA(nome: 'Anthropic', baseUrl: 'https://api.anthropic.com', modelosSugeridos: ['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-haiku-5-5']),
              ],
            ),
          ]);
      ProvedorInput? enviado;
      when(() => repo.testarRascunho(any(), providerId: any(named: 'providerId'))).thenAnswer((inv) async {
        enviado = inv.positionalArguments.first as ProvedorInput;
        return const TesteConexao(ok: false, erro: 'Chave invalida ou sem permissao.', erroTipo: 'auth');
      });

      await tester.pumpWidget(app(const ProvedorFormScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('campo_tipo_adaptador')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anthropic (Claude)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('preset_Anthropic')));
      await tester.pumpAndSettle();
      expect(find.text('claude-sonnet-5-5'), findsOneWidget, reason: 'sugestao editavel');
      expect(find.text('Áudio'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('campo_chave')), 'sk-ant-teste');

      await tester.tap(find.byKey(const Key('btn_testar_conexao')));
      await tester.pumpAndSettle();

      expect(enviado!.tipoAdaptador, 'anthropic');
      expect(enviado!.modelo, 'claude-opus-5-5');
      expect(enviado!.apiKey, 'sk-ant-teste');
      expect(find.text('Falhou: Chave invalida ou sem permissao.'), findsOneWidget);
    });
  });
}
