import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/sanidade/data/sanidade_p2e_api.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/visitante.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';
import 'package:egranja_flutter/features/sanidade/presentation/screens/biosseguranca_screen.dart';
import 'package:egranja_flutter/features/sanidade/presentation/screens/gta_screen.dart';
import 'package:egranja_flutter/features/sanidade/presentation/screens/vacinas_programadas_screen.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/visitante_avisos.dart';

class MockApi extends Mock implements SanidadeP2eApi {}

Widget _app(Widget tela, MockApi api) => ProviderScope(
      overrides: [sanidadeP2eApiProvider.overrideWithValue(api)],
      child: MaterialApp(home: Scaffold(body: tela)),
    );

GtaResumo _resumo({bool carencia = false, List<Gta> gtas = const []}) => GtaResumo(
      galpao: 'Galpao 1',
      dataPrevistaAbate: DateTime(2026, 12, 20),
      avesAlojadas: 10000,
      avesVivas: 9800,
      emCarencia: carencia,
      carencia: carencia
          ? [
              MedicamentoCarencia(
                id: 'm1',
                nome: 'Enrofloxacina',
                carenciaDias: 7,
                liberacaoEm: DateTime(2026, 12, 23),
                emTratamento: false,
              )
            ]
          : const [],
      gtas: gtas,
    );

void main() {
  group('modelos', () {
    test('Visitante le alerta de 48 h e mascara do servidor', () {
      final v = Visitante.fromJson({
        'id': '1',
        'granja_id': 'g',
        'nome': 'Carlos',
        'documento': '***.***.*89-01',
        'placa_veiculo': '****D23',
        'data_entrada': '2026-03-10T09:00:00Z',
        'created_at': '2026-03-10T09:00:00Z',
        'alerta_48h': true,
        'horas_desde_contato': 33.0,
        'mascarado': true,
      });
      expect(v.alerta48h, isTrue);
      expect(v.horasDesdeContato, 33.0);
      expect(v.mascarado, isTrue);
      expect(v.documento, '***.***.*89-01');

      final antigo = Visitante.fromJson({
        'id': '2',
        'granja_id': 'g',
        'nome': 'Ana',
        'data_entrada': '2026-03-10T09:00:00Z',
        'created_at': '2026-03-10T09:00:00Z',
      });
      expect(antigo.alerta48h, isFalse);
      expect(antigo.mascarado, isFalse);
    });

    test('GtaResumo e MedicamentoCarencia leem o JSON da API', () {
      final r = GtaResumo.fromJson({
        'galpao': 'G1',
        'data_prevista_abate': '2026-12-20T00:00:00Z',
        'aves_alojadas': 100,
        'aves_vivas': 90,
        'em_carencia': true,
        'carencia': [
          {'id': 'm', 'medicamento': 'Amoxicilina', 'periodo_carencia_dias': 5, 'liberacao_em': '2026-12-25T00:00:00Z', 'em_tratamento': false},
          {'id': 'n', 'medicamento': 'Outro', 'periodo_carencia_dias': 2, 'em_tratamento': true},
        ],
        'gtas': [
          {'id': 'g', 'direcao': 'entrada', 'procedencia_nome': 'A', 'destino_nome': 'B', 'finalidade': 'Engorda', 'quantidade': 50, 'justificativa_carencia': 'laudo'}
        ],
      });
      expect(r.emCarencia, isTrue);
      expect(r.carencia[0].resumo, 'Amoxicilina: liberado em 25/12/2026');
      expect(r.carencia[1].resumo, contains('em tratamento'));
      expect(r.gtas.single.emitidaEmCarencia, isTrue);
      expect(r.gtas.single.entrada, isTrue);
      expect(r.gtas.single.procedenciaNome, 'A');
      expect(r.gtas.single.dataAbate, isNull);
    });

    test('CausaMortalidade distingue eliminacao', () {
      final c = CausaMortalidade.fromJson({'codigo': 'Refugo', 'nome': 'Refugo', 'grupo_ficha': 'refugo_caquetico', 'tipos_aceitos': 'eliminado'});
      expect(c.eliminacao, isTrue);
      expect(c.aceita('natural'), isFalse);
      expect(c.grupoFicha, 'refugo_caquetico');
      expect(CausaMortalidade.fromJson({'codigo': 'Outra', 'tipos_aceitos': 'ambos'}).aceita('eliminado'), isTrue);
      expect(CausaMortalidade.fromJson({'codigo': 'Natural'}).eliminacao, isFalse);
    });
  });

  group('VisitanteAvisos', () {
    Visitante v({bool alerta = false, bool mascarado = false, double? horas}) => Visitante(
          id: '1',
          granjaId: 'g',
          nome: 'Carlos',
          dataEntrada: '2026-03-10T09:00:00Z',
          createdAt: '2026-03-10T09:00:00Z',
          alerta48h: alerta,
          horasDesdeContato: horas,
          mascarado: mascarado,
        );

    testWidgets('mostra o alerta de 48 h e a placa oculta', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: VisitanteAvisos(visitante: v(alerta: true, horas: 33.4, mascarado: true)))));
      expect(find.byKey(const Key('visitante_alerta_48h')), findsOneWidget);
      expect(find.textContaining('33 h'), findsOneWidget);
      expect(find.byKey(const Key('visitante_mascarado')), findsOneWidget);
    });

    testWidgets('sem alerta e sem mascara nao mostra nada', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: VisitanteAvisos(visitante: v()))));
      expect(find.byKey(const Key('visitante_alerta_48h')), findsNothing);
      expect(find.byKey(const Key('visitante_mascarado')), findsNothing);
    });
  });

  group('GTA', () {
    late MockApi api;

    setUp(() => api = MockApi());

    Gta gta({String id = 'g1', String direcao = 'saida', String? just}) => Gta(
          id: id, direcao: direcao, numero: '123',
          procedenciaNome: direcao == 'entrada' ? 'Incubatório Sul' : 'Granja',
          destinoNome: direcao == 'entrada' ? 'Granja' : 'Frigorifico X',
          finalidade: direcao == 'entrada' ? 'Engorda' : 'Abate', quantidade: 500,
          dataEmissao: DateTime(2026, 12, 1), dataAbate: direcao == 'entrada' ? null : DateTime(2026, 12, 20),
          certificadoSanitario: null, justificativaCarencia: just,
        );

    testWidgets('abas Entrada e Saída separam as GTAs; carência só na saída', (tester) async {
      when(() => api.fetchGta('l1')).thenAnswer((_) async => _resumo(
            carencia: true,
            gtas: [gta(just: 'Laudo'), gta(id: 'g2', direcao: 'entrada')],
          ));
      await tester.pumpWidget(_app(const GtaConteudo(loteId: 'l1'), api));
      await tester.pumpAndSettle();

      // Abre na Saída.
      expect(find.text('Galpao 1'), findsOneWidget);
      expect(find.text('Aves vivas: 9.800'), findsOneWidget);
      expect(find.byKey(const Key('gta_carencia')), findsOneWidget);
      expect(find.textContaining('Enrofloxacina: liberado em 23/12/2026'), findsOneWidget);
      expect(find.textContaining('Frigorifico X'), findsOneWidget);
      expect(find.text('Em carência'), findsOneWidget);
      expect(find.textContaining('Incubatório Sul'), findsNothing);
      expect(find.text('Registrar GTA'), findsOneWidget);
      expect(find.textContaining('Emitir'), findsNothing, reason: 'o Granjex registra, não emite');

      await tester.tap(find.byKey(const Key('gta_aba_entrada')));
      await tester.pumpAndSettle();
      expect(find.textContaining('De Incubatório Sul'), findsOneWidget);
      expect(find.byKey(const Key('gta_carencia')), findsNothing, reason: 'carência não vale na entrada');
      expect(find.textContaining('abate'), findsNothing);
    });

    testWidgets('sem GTA mostra a mensagem vazia de cada aba', (tester) async {
      when(() => api.fetchGta('l1')).thenAnswer((_) async => _resumo());
      await tester.pumpWidget(_app(const GtaConteudo(loteId: 'l1'), api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gta_vazia_saida')), findsOneWidget);
      expect(find.byKey(const Key('gta_carencia')), findsNothing);
      await tester.tap(find.byKey(const Key('gta_aba_entrada')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gta_vazia_entrada')), findsOneWidget);
    });

    testWidgets('GTA de entrada: sem data de abate, com fêmeas e machos', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      when(() => api.fetchGta('l1')).thenAnswer((_) async => _resumo(carencia: true));
      when(() => api.registrarGta('l1', any())).thenAnswer((_) async => gta(id: 'n', direcao: 'entrada'));
      await tester.pumpWidget(_app(const GtaConteudo(loteId: 'l1', abaInicial: 0), api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gta_registrar_entrada')));
      await tester.pumpAndSettle();

      expect(find.text('Registrar GTA de entrada'), findsOneWidget);
      expect(find.byKey(const Key('gta_data_abate')), findsNothing);
      expect(find.byKey(const Key('gta_certificado')), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const Key('gta_finalidade'))).controller!.text, 'Engorda');
      expect(tester.widget<FilledButton>(find.byKey(const Key('gta_confirmar'))).onPressed, isNull,
          reason: 'entrada exige a procedência');

      await tester.enterText(find.byKey(const Key('gta_numero')), 'SC 104233 AF');
      await tester.enterText(find.byKey(const Key('gta_procedencia')), 'Incubatório Sul');
      await tester.enterText(find.byKey(const Key('gta_femeas')), '12510');
      await tester.enterText(find.byKey(const Key('gta_machos')), '12510');
      await tester.pump();
      await tester.tap(find.byKey(const Key('gta_confirmar')));
      await tester.pumpAndSettle();

      final corpo = verify(() => api.registrarGta('l1', captureAny())).captured.single as Map<String, dynamic>;
      expect(corpo['direcao'], 'entrada');
      expect(corpo['numero'], 'SC 104233 AF');
      expect(corpo['procedencia_nome'], 'Incubatório Sul');
      expect(corpo['femeas'], 12510);
      expect(corpo['machos'], 12510);
      expect(corpo.containsKey('data_abate'), isFalse);
      expect(corpo.containsKey('justificativa_carencia'), isFalse);
      expect(find.byKey(const Key('gta_procedencia')), findsNothing, reason: 'diálogo fechou');
    });

    testWidgets('saída bloqueada por carência pede justificativa e reenvia', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var registradas = 0;
      when(() => api.fetchGta('l1')).thenAnswer((_) async => _resumo(carencia: true));
      when(() => api.registrarGta('l1', any())).thenAnswer((inv) async {
        final corpo = inv.positionalArguments[1] as Map<String, dynamic>;
        if (!corpo.containsKey('justificativa_carencia')) {
          throw LoteEmCarenciaException(_resumo(carencia: true).carencia);
        }
        registradas++;
        return gta(id: 'novo', just: corpo['justificativa_carencia'] as String);
      });

      await tester.pumpWidget(_app(const GtaConteudo(loteId: 'l1'), api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gta_registrar_saida')));
      await tester.pumpAndSettle();

      // Quantidade já vem com as aves vivas; o botão só habilita com o destino.
      expect(tester.widget<TextField>(find.byKey(const Key('gta_quantidade'))).controller!.text, '9.800');
      expect(find.byKey(const Key('gta_data_abate')), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('gta_confirmar'))).onPressed, isNull);
      await tester.enterText(find.byKey(const Key('gta_destino')), 'Frigorifico');
      await tester.pump();
      await tester.tap(find.byKey(const Key('gta_confirmar')));
      await tester.pumpAndSettle();

      // O servidor bloqueou: aparecem o aviso e o campo de justificativa.
      expect(find.byKey(const Key('gta_bloqueio')), findsOneWidget);
      expect(find.byKey(const Key('gta_justificativa')), findsOneWidget);
      expect(registradas, 0);
      expect(tester.widget<FilledButton>(find.byKey(const Key('gta_confirmar'))).onPressed, isNull,
          reason: 'sem justificativa não reenvia');

      await tester.enterText(find.byKey(const Key('gta_justificativa')), 'Laudo do veterinario');
      await tester.pump();
      await tester.tap(find.byKey(const Key('gta_confirmar')));
      await tester.pumpAndSettle();

      expect(registradas, 1);
      expect(find.byKey(const Key('gta_destino')), findsNothing, reason: 'diálogo fechou');
      verify(() => api.registrarGta('l1', any(that: allOf(
            containsPair('justificativa_carencia', 'Laudo do veterinario'),
            containsPair('direcao', 'saida'),
            contains('data_abate'),
          )))).called(1);
    });

    testWidgets('erro de servidor no registro aparece no diálogo', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      when(() => api.fetchGta('l1')).thenAnswer((_) async => _resumo());
      when(() => api.registrarGta('l1', any())).thenThrow(const ServerException(message: 'A quantidade supera as aves vivas do lote.'));
      await tester.pumpWidget(_app(const GtaConteudo(loteId: 'l1'), api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('gta_registrar_saida')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('gta_destino')), 'Frigorifico');
      await tester.pump();
      await tester.tap(find.byKey(const Key('gta_confirmar')));
      await tester.pumpAndSettle();
      expect(find.text('A quantidade supera as aves vivas do lote.'), findsOneWidget);
      expect(find.byKey(const Key('gta_bloqueio')), findsNothing);
    });
  });

  group('Biosseguridade', () {
    late MockApi api;

    setUp(() {
      api = MockApi();
      when(() => api.fetchItensBiosseguranca()).thenAnswer((_) async => const [
            ItemBiosseguranca(codigo: 'cerca', descricao: 'Cerca integra'),
            ItemBiosseguranca(codigo: 'pediluvio', descricao: 'Pediluvio renovado'),
          ]);
    });

    testWidgets('marca itens, registra e mostra o historico com o score do servidor', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var historico = <ChecklistBiosseguranca>[];
      when(() => api.fetchBiosseguranca('g1')).thenAnswer((_) async => historico);
      when(() => api.registrarBiosseguranca('g1', data: any(named: 'data'), respostas: any(named: 'respostas')))
          .thenAnswer((_) async {
        final c = ChecklistBiosseguranca(id: 'c1', data: DateTime(2026, 12, 3), conformes: 1, total: 2, score: 50);
        historico = [c];
        return c;
      });

      await tester.pumpWidget(_app(const BiosseguridadeConteudo(granjaId: 'g1'), api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bio_vazio')), findsOneWidget);
      expect(find.text('Em conformidade: 0 de 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('bio_cerca')));
      await tester.pump();
      expect(find.text('Em conformidade: 1 de 2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('bio_registrar')));
      await tester.pumpAndSettle();

      verify(() => api.registrarBiosseguranca(
            'g1',
            data: any(named: 'data'),
            respostas: {'cerca': true, 'pediluvio': false},
          )).called(1);
      expect(find.byKey(const Key('bio_score_c1')), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.byKey(const Key('bio_vazio')), findsNothing);
      expect(find.text('Em conformidade: 0 de 2'), findsOneWidget, reason: 'o formulario limpa');
    });
  });

  group('Vacinas programadas', () {
    late MockApi api;

    setUp(() => api = MockApi());

    testWidgets('mostra atrasada, pendente e aplicada; cancela a pendente', (tester) async {
      var lista = [
        VacinaProgramada(id: 'a', vacina: 'Gumboro', dataPrevista: DateTime(2026, 12, 1), status: 'pendente', atrasada: true),
        VacinaProgramada(id: 'p', vacina: 'Newcastle', dataPrevista: DateTime(2026, 12, 10), status: 'pendente', atrasada: false),
        VacinaProgramada(id: 'x', vacina: 'Bronquite', dataPrevista: DateTime(2026, 11, 20), status: 'aplicada', atrasada: false),
      ];
      when(() => api.fetchProgramadas('l1')).thenAnswer((_) async => lista);
      when(() => api.cancelar('l1', 'p')).thenAnswer((_) async {
        lista = [for (final v in lista) if (v.id != 'p') v];
      });

      await tester.pumpWidget(_app(const VacinasProgramadasConteudo(loteId: 'l1'), api));
      await tester.pumpAndSettle();

      expect(find.text('Atrasada'), findsOneWidget);
      expect(find.text('Pendente'), findsOneWidget);
      expect(find.text('Aplicada'), findsOneWidget);
      expect(find.byKey(const Key('vacina_cancelar_x')), findsNothing, reason: 'aplicada nao cancela');

      await tester.tap(find.byKey(const Key('vacina_cancelar_p')));
      await tester.pumpAndSettle();
      verify(() => api.cancelar('l1', 'p')).called(1);
      expect(find.text('Newcastle'), findsNothing);
    });

    testWidgets('programar uma vacina envia nome e data', (tester) async {
      when(() => api.fetchProgramadas('l1')).thenAnswer((_) async => []);
      when(() => api.programar('l1', any(), any())).thenAnswer((_) async {});

      await tester.pumpWidget(_app(const VacinasProgramadasConteudo(loteId: 'l1'), api));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('vacinas_vazio')), findsOneWidget);

      await tester.tap(find.byKey(const Key('vacina_programar')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const Key('vacina_salvar'))).onPressed, isNull);
      await tester.enterText(find.byKey(const Key('vacina_nome')), 'Marek');
      await tester.pump();
      await tester.tap(find.byKey(const Key('vacina_salvar')));
      await tester.pumpAndSettle();

      verify(() => api.programar('l1', 'Marek', any(that: matches(r'^\d{4}-\d{2}-\d{2}$')))).called(1);
    });
  });
}
