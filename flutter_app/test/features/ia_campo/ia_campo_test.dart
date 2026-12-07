import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/features/ia_campo/data/ia_campo_api.dart';
import 'package:egranja_flutter/features/ia_campo/domain/ia_campo_models.dart';
import 'package:egranja_flutter/features/ia_campo/presentation/providers/ia_campo_providers.dart';
import 'package:egranja_flutter/features/ia_campo/presentation/screens/captura_audio_screen.dart';
import 'package:egranja_flutter/features/ia_campo/presentation/screens/captura_foto_screen.dart';
import 'package:egranja_flutter/features/ia_campo/presentation/screens/ia_campo_config_screen.dart';
import 'package:egranja_flutter/features/ia_campo/presentation/screens/ia_campo_screen.dart';
import 'package:egranja_flutter/features/ia_campo/presentation/screens/rotulagem_screen.dart';
import 'package:egranja_flutter/features/ia_campo/presentation/widgets/ia_campo_widgets.dart';
import 'package:egranja_flutter/features/privacidade/data/privacidade_api.dart';
import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

class MockIACampoApi extends Mock implements IACampoApi {}

class MockPrivacidadeApi extends Mock implements PrivacidadeApi {}

const _resumoJson = {
  'selo': 'estimado — Beta',
  'config': {'cama_habilitada': true, 'peso_habilitada': true, 'som_habilitada': true},
  'inferencia': {'configurado': false, 'disponivel': false, 'mensagem': 'Servico de analise nao configurado'},
  'peso': {
    'tipo': 'peso', 'valor': 1440.0, 'valor_bruto': 1200.0, 'intervalo_inf': 1368.0, 'intervalo_sup': 1512.0,
    'confianca': 0.4, 'modelo': 'heuristica-peso-v1', 'medido_em': '2026-12-03T10:00:00Z'
  },
  'som': {'tipo': 'som', 'valor': 62.0, 'modelo': 'heuristica-som-v1', 'medido_em': '2026-12-03T10:00:00Z'},
  'desempenho': {
    'peso': {'n_pares': 3, 'fator': 1.2, 'mape_pct': 6.1, 'mape_bruto_pct': 16.67, 'pares': []},
    'cama': {'n_rotulos': 0, 'mae': null, 'concordancia_pct': null},
    'som': {'n_leituras': 8, 'alertas': 1, 'falsos_positivos': 1, 'reconhecidos': 0}
  },
  'tendencia_som': {
    'pontos': [
      {'em': '2026-12-02T10:00:00Z', 'valor': 20},
      {'em': '2026-12-03T10:00:00Z', 'valor': 62}
    ],
    'estado': 'atencao',
    'motivo': 'subida rapida nas ultimas 48 h'
  },
  'alertas': [
    {'id': 'a1', 'tipo': 'som_respiratorio', 'mensagem': 'Sinal de atenção. Não é diagnóstico.', 'estado': 'aberto'}
  ],
  'pendentes': 2,
};

Widget _app(Widget tela, {List<Override> overrides = const []}) {
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, _) => tela),
    GoRoute(path: '/l/:loteId/x', name: 'ia-campo-foto', builder: (_, _) => const Text('TELA FOTO')),
    GoRoute(path: '/l/:loteId/y', name: 'ia-campo-audio', builder: (_, _) => const Text('TELA AUDIO')),
    GoRoute(path: '/l/:loteId/z', name: 'ia-campo-rotulagem', builder: (_, _) => const Text('TELA ROTULAGEM')),
  ]);
  return ProviderScope(overrides: overrides, child: MaterialApp.router(routerConfig: router));
}

CapturaIA _captura(String id, {double? valor = 3.4}) => CapturaIA.fromJson({
      'id': id,
      'tipo': 'cama',
      'status': 'processada',
      'regiao': 'frente-esq',
      'resultado': {'tipo': 'cama', 'valor': valor, 'confianca': 0.35, 'modelo': 'heuristica-cama-v1'},
      'rotulos': [],
    });

void main() {
  setUpAll(() => registerFallbackValue(const ConfigIACampo()));

  group('modelos', () {
    test('ResumoIACampo le o JSON da API', () {
      final r = ResumoIACampo.fromJson(_resumoJson);
      expect(r.config.algum, isTrue);
      expect(r.inferenciaDisponivel, isFalse);
      expect(r.peso!.valor, 1440);
      expect(r.cama, isNull);
      expect(r.desempenho.mapePct, 6.1);
      expect(r.tendenciaSom.atencao, isTrue);
      expect(r.tendenciaSom.pontos, hasLength(2));
      expect(r.alertas.single.tipo, 'som_respiratorio');
      expect(r.pendentes, 2);
    });

    test('precisao medida em pt-BR e sem medicao explica o que falta', () {
      final d = DesempenhoIA.fromJson(_resumoJson['desempenho']! as Map<String, dynamic>);
      expect(precisaoTexto(TipoCaptura.peso, d), contains('6,1%'));
      expect(precisaoTexto(TipoCaptura.cama, d), contains('ainda não medida'));
      expect(precisaoTexto(TipoCaptura.som, d), contains('1 de 1'));
      expect(precisaoTexto(TipoCaptura.peso, const DesempenhoIA()), contains('balança'));
    });

    test('valor do resultado com faixa', () {
      final r = ResumoIACampo.fromJson(_resumoJson);
      expect(valorResultado(r.peso!), '1440 g (entre 1368 e 1512 g)');
      expect(valorResultado(r.som!), 'Índice respiratório 62/100');
      expect(valorResultado(const ResultadoIA(tipo: 'cama', valor: 2.45)), 'Escore 2,5 de 4');
    });

    test('config por tipo e JSON', () {
      const c = ConfigIACampo(cama: true);
      expect(c.habilitado('cama'), isTrue);
      expect(c.habilitado('som'), isFalse);
      expect(c.copyWith(som: true).toJson(), {'cama_habilitada': true, 'peso_habilitada': false, 'som_habilitada': true});
    });

    test('gravacao guiada de 30 a 60 s em WAV 16 kHz mono sem AGC', () {
      expect(GravacaoGuiada.podeEncerrar(29), isFalse);
      expect(GravacaoGuiada.podeEncerrar(30), isTrue);
      expect(GravacaoGuiada.deveParar(60), isTrue);
      expect(GravacaoGuiada.config.sampleRate, 16000);
      expect(GravacaoGuiada.config.numChannels, 1);
      expect(GravacaoGuiada.config.autoGain, isFalse);
      expect(GravacaoGuiada.config.noiseSuppress, isFalse);
    });

    test('instrucoes de peso pedem o marcador de referência', () {
      expect(instrucoesFoto(TipoCaptura.peso).join(' '), contains('marcador de referência'));
      expect(instrucoesFoto(TipoCaptura.cama).join(' '), contains('flash'));
    });
  });

  group('tela IA de campo', () {
    testWidgets('mostra selo Beta, precisao medida, aviso de servico desligado e alertas', (tester) async {
      await tester.pumpWidget(_app(const IACampoScreen(loteId: 'l1'), overrides: [
        iaCampoResumoProvider('l1').overrideWith((ref) async => ResumoIACampo.fromJson(_resumoJson)),
      ]));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('banner_inferencia')), findsOneWidget);
      expect(find.byKey(const Key('selo_beta')), findsNWidgets(3));
      expect(find.byKey(const Key('precisao_peso')), findsOneWidget);
      expect(find.textContaining('6,1%'), findsOneWidget);
      expect(find.byKey(const Key('tendencia_som')), findsOneWidget);
      expect(find.textContaining('2 capturas na fila'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const Key('btn_falso_a1')), 200);
      expect(find.byKey(const Key('btn_falso_a1')), findsOneWidget);
    });

    testWidgets('botao de captura abre a tela guiada', (tester) async {
      await tester.pumpWidget(_app(const IACampoScreen(loteId: 'l1'), overrides: [
        iaCampoResumoProvider('l1').overrideWith((ref) async => ResumoIACampo.fromJson(_resumoJson)),
      ]));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('btn_capturar_cama')));
      await tester.tap(find.byKey(const Key('btn_capturar_cama')));
      await tester.pumpAndSettle();
      expect(find.text('TELA FOTO'), findsOneWidget);
    });

    testWidgets('granja com tudo desligado mostra como ligar', (tester) async {
      await tester.pumpWidget(_app(const IACampoScreen(loteId: 'l1'), overrides: [
        iaCampoResumoProvider('l1').overrideWith((ref) async => const ResumoIACampo()),
      ]));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ia_campo_desligada')), findsOneWidget);
      expect(find.byKey(const Key('btn_capturar_cama')), findsNothing);
    });
  });

  group('rotulagem', () {
    testWidgets('confirmar envia o rotulo e corrigir envia o valor', (tester) async {
      final api = MockIACampoApi();
      when(() => api.filaRotulagem('l1')).thenAnswer((_) async => (papel: 'tecnico', itens: [_captura('c1')]));
      when(() => api.rotular('l1', 'c1', confirmado: any(named: 'confirmado'), valor: any(named: 'valor')))
          .thenAnswer((_) async => _captura('c1'));
      when(() => api.resumo('l1')).thenAnswer((_) async => const ResumoIACampo());

      await tester.pumpWidget(_app(const RotulagemScreen(loteId: 'l1'), overrides: [iaCampoApiProvider.overrideWithValue(api)]));
      await tester.pumpAndSettle();
      expect(find.textContaining('técnico'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_confirmar_c1')));
      await tester.pumpAndSettle();
      verify(() => api.rotular('l1', 'c1', confirmado: true, valor: null)).called(1);

      await tester.tap(find.byKey(const Key('btn_corrigir_c1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('campo_valor_correto')), '2,5');
      await tester.tap(find.byKey(const Key('btn_salvar_correcao')));
      await tester.pumpAndSettle();
      verify(() => api.rotular('l1', 'c1', confirmado: false, valor: 2.5)).called(1);
    });
  });

  group('configuracao por granja', () {
    testWidgets('toggle salva a configuracao', (tester) async {
      final api = MockIACampoApi();
      when(() => api.config('g1')).thenAnswer((_) async => const ConfigIACampo(cama: true));
      when(() => api.salvarConfig('g1', any())).thenAnswer((_) async => const ConfigIACampo(cama: true, som: true));
      await tester.pumpWidget(_app(const IACampoConfigScreen(granjaId: 'g1'), overrides: [iaCampoApiProvider.overrideWithValue(api)]));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('switch_som')));
      await tester.pumpAndSettle();
      final salvo = verify(() => api.salvarConfig('g1', captureAny())).captured.single as ConfigIACampo;
      expect(salvo.cama, isTrue);
      expect(salvo.som, isTrue);
    });
  });

  group('captura', () {
    testWidgets('foto de peso mostra o marcador e so envia depois da foto', (tester) async {
      await tester.pumpWidget(_app(const CapturaFotoScreen(loteId: 'l1', tipo: 'peso')));
      await tester.pumpAndSettle();
      expect(find.textContaining('marcador de referência'), findsOneWidget);
      expect(find.byKey(const Key('campo_regiao')), findsNothing);
      final enviar = tester.widget<FilledButton>(find.byKey(const Key('btn_enviar_captura')));
      expect(enviar.onPressed, isNull);
    });

    testWidgets('foto da cama tem regiao e escore manual', (tester) async {
      await tester.pumpWidget(_app(const CapturaFotoScreen(loteId: 'l1', tipo: 'cama')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('campo_regiao')), findsOneWidget);
      expect(find.byKey(const Key('chip_escore_4')), findsOneWidget);
    });

    testWidgets('audio so grava com o checklist completo', (tester) async {
      await tester.pumpWidget(_app(const CapturaAudioScreen(loteId: 'l1')));
      await tester.pumpAndSettle();
      FilledButton gravar() => tester.widget<FilledButton>(find.byKey(const Key('btn_gravar_audio')));
      expect(gravar().onPressed, isNull);
      for (var i = 0; i < checklistAudio.length; i++) {
        await tester.tap(find.byKey(Key('check_audio_$i')));
      }
      await tester.pump();
      expect(gravar().onPressed, isNotNull);
    });

    testWidgets('pede o consentimento de audio e imagem antes de gravar', (tester) async {
      final priv = MockPrivacidadeApi();
      when(() => priv.fetchStatus()).thenAnswer((_) async => const PrivacidadeStatus(
            versaoAtual: 'v1', versaoAceita: 'v1', aceiteVigente: true,
            consentimentos: [Consentimento(tipo: TipoConsentimento.audioImagem, descricao: 'x', concedido: false)],
          ));
      when(() => priv.definirConsentimento(TipoConsentimento.audioImagem, true)).thenAnswer((_) async => const []);
      bool? resultado;
      await tester.pumpWidget(_app(
        Consumer(builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () async => resultado = await garantirConsentimentoAudioImagem(context, ref),
                child: const Text('gravar'),
              ),
            )),
        overrides: [privacidadeApiProvider.overrideWithValue(priv)],
      ));
      await tester.tap(find.text('gravar'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dialog_consentimento_audio_imagem')), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_consentimento_aceitar')));
      await tester.pumpAndSettle();
      expect(resultado, isTrue);
      verify(() => priv.definirConsentimento(TipoConsentimento.audioImagem, true)).called(1);
    });
  });
}
