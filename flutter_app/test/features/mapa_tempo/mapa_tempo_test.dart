import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/mapa_tempo/data/mapa_tempo_api.dart';
import 'package:egranja_flutter/features/mapa_tempo/domain/mapa_models.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/providers/mapa_tempo_provider.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/screens/mapa_tempo_screen.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/api_tile_provider.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/mapa_controles.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/vento_particulas_layer.dart';

final _agora = DateTime.now().toUtc();

Map<String, dynamic> _manifestJson({bool baixa = false}) {
  final frames = [
    for (var i = (baixa ? 3 : 11); i >= 0; i--)
      {
        't': _agora.subtract(Duration(minutes: 60 + i * 10)).toIso8601String(),
        'kind': 'obs',
        'url': '/clima/mapa/nuvens/geocolor/$i/{z}/{x}/{y}',
      }
  ];
  Map<String, dynamic> campo(String id, String v, List<List<dynamic>> p) => {
        'id': id,
        'titulo': id == 'temperatura' ? 'Temperatura' : id,
        'tipo': 'grade',
        'grupo': 'campo',
        'variavel': v,
        'legenda': {
          'unidade': '°C',
          'paradas': [for (final x in p) {'valor': x[0], 'cor': x[1]}]
        },
        'atribuicao': 'Open-Meteo',
      };
  return {
    'gerado_em': _agora.toIso8601String(),
    'qualidade': baixa ? 'baixa' : 'normal',
    'granja': {'id': 'gA', 'nome': 'Granja Boa Vista', 'tipo': 'granja', 'lat': -27.1, 'lon': -52.6},
    'galpoes': [
      {'id': 'p1', 'nome': 'Galpão 1', 'tipo': 'galpao', 'lat': -27.1001, 'lon': -52.6001,
        'orientacao_graus': 90, 'comprimento_m': 120, 'largura_m': 14}
    ],
    'base': {'id': 'base', 'titulo': 'Mapa base', 'tipo': 'tiles', 'grupo': 'base', 'max_zoom': baixa ? 13 : 19,
      'frames': [{'t': _agora.toIso8601String(), 'kind': 'obs', 'url': '/clima/mapa/tiles/base/{z}/{x}/{y}'}]},
    'camadas': [
      {'id': 'nuvens_geocolor', 'titulo': 'Nuvens (cor real)', 'tipo': 'tiles', 'grupo': 'nuvens',
        'max_zoom': 7, 'frames': frames, 'atribuicao': 'NASA GIBS'},
      campo('temperatura', 'temperatura', [[0, '#0000FF'], [40, '#FF0000']]),
      campo('chuva', 'chuva', [[0.2, '#A6D8FF'], [50, '#FF3FA0']]),
      {'id': 'vento', 'titulo': 'Vento', 'tipo': 'particulas', 'grupo': 'vento', 'variavel': 'vento',
        'legenda': {'unidade': 'km/h', 'paradas': [{'valor': 0, 'cor': '#FFFFFF'}, {'valor': 80, 'cor': '#D73027'}]}},
    ],
    'grade_url': '/granjas/gA/clima/mapa/grade',
    'animar': !baixa,
    'particulas': !baixa,
    'max_frames_animacao': baixa ? 6 : 36,
    'raio_alerta_km': 50,
    'atribuicao': '© OpenStreetMap contributors · NASA GIBS / NOAA GOES-East · Open-Meteo (CC BY 4.0)',
  };
}

GradeMapa _grade({bool stale = false}) {
  // 2x2 pontos, 3 tempos; u = 10 m/s (para leste), v = 0.
  final tempos = [for (var h = -1; h <= 1; h++) _agora.add(Duration(hours: h))];
  List<double?> c(double v) => [v, v, v, v];
  return GradeMapa.fromJson({
    'bbox': [-28.0, -53.0, -26.0, -51.0],
    'nx': 2,
    'ny': 2,
    'lats': [-28.0, -26.0],
    'lons': [-53.0, -51.0],
    'tempos': tempos.map((t) => t.toIso8601String()).toList(),
    'indice_agora': 1,
    'variaveis': {
      'temperatura': [[10.0, 20.0, 30.0, 40.0], c(25), c(30)],
      'u': [c(10), c(10), c(10)],
      'v': [c(0), c(0), c(0)],
      'vento': [c(36), c(36), c(36)],
      'chuva': [[0.0, 0.0, 0.0, null], c(2), c(0)],
      'umidade': [c(70), c(70), c(70)],
    },
    'atualizado_em': _agora.toIso8601String(),
    'stale': stale,
  });
}

class FakeApi implements MapaTempoApi {
  final List<bool> manifestsBaixa = [];
  bool falharManifest = false;
  bool gradeStale = false;
  List<AlertaAproximacao> alertasRet = const [];

  @override
  Future<ManifestMapa> manifest(String granjaId, {required bool baixa}) async {
    manifestsBaixa.add(baixa);
    if (falharManifest) throw const NetworkException(message: 'off');
    return ManifestMapa.fromJson(_manifestJson(baixa: baixa));
  }

  @override
  Future<GradeMapa> grade(String granjaId, {required bool baixa}) async => _grade(stale: gradeStale);

  @override
  Future<List<AlertaAproximacao>> alertas(String granjaId) async => alertasRet;

  @override
  Future<List<GranjaResumo>> granjas() async => const [
        GranjaResumo(id: 'gSem', nome: 'Sem GPS'),
        GranjaResumo(id: 'gA', nome: 'Granja Boa Vista', lat: -27.1, lon: -52.6),
      ];

  @override
  Future<String?> granjaDoGalpao(String galpaoId) async => galpaoId == 'p1' ? 'gA' : null;

  @override
  Future<Uint8List> tile(String caminho) async => Uint8List(0);
}

/// Tiles locais (transparentes) nos widget tests.
class _TilesVazios extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(_png1x1);
}

final _png1x1 = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');

void main() {
  group('modelos', () {
    test('legenda interpola e satura nas pontas', () {
      const l = Legenda(unidade: '°C', paradas: [
        Parada(0, Color(0xFF000000)),
        Parada(10, Color(0xFFFFFFFF)),
      ]);
      expect(l.corPara(-5), const Color(0xFF000000));
      expect(l.corPara(50), const Color(0xFFFFFFFF));
      expect((l.corPara(5).r * 255).round(), inInclusiveRange(126, 129));
      expect(corHex('#FF0000'), const Color(0xFFFF0000));
    });

    test('grade interpola bilinear e nao inventa onde falta dado', () {
      final g = _grade();
      expect(g.valor('temperatura', 1, -27, -52), closeTo(25, 1e-9));
      expect(g.valor('temperatura', 0, -28, -52), closeTo(15, 1e-9)); // meio da borda sul
      expect(g.valor('temperatura', 0, -27, -52), closeTo(25, 1e-9));
      expect(g.valor('chuva', 0, -27, -52), isNull, reason: 'vizinho ausente');
      expect(g.valor('temperatura', 1, -10, -52), isNull, reason: 'fora da grade');
      expect(g.valor('nada', 1, -27, -52), isNull);
    });

    test('manifest le camadas, frames e galpoes', () {
      final m = ManifestMapa.fromJson(_manifestJson());
      expect(m.camadas.where((c) => c.raster).length, 3);
      expect(m.camada('nuvens_geocolor')!.frames, hasLength(12));
      expect(m.galpoes.single.comprimentoM, 120);
      expect(m.animar, isTrue);
    });

    test('rotulo do instante em pt-BR', () {
      final t = DateTime.utc(2026, 12, 2, 17, 20);
      expect(rotuloInstante(t, t.add(const Duration(minutes: 30))), endsWith('(há 30 min)'));
      expect(rotuloInstante(t, t.subtract(const Duration(hours: 2))), endsWith('(em 2 h)'));
      expect(rotuloInstante(t, t), endsWith('(agora)'));
      expect(numeroBR(2.5), '2,5');
    });

    test('planta do galpao tem o comprimento e a largura cadastrados', () {
      const g = LocalMapa(id: 'p', nome: 'G', tipo: 'galpao', lat: -27, lon: -52,
          orientacaoGraus: 90, comprimentoM: 120, larguraM: 14);
      final p = plantaGalpao(g);
      double distM(a, b) {
        final dLat = (a.latitude - b.latitude) * 111320;
        final dLon = (a.longitude - b.longitude) * 111320 * math.cos(-27 * math.pi / 180);
        return math.sqrt(dLat * dLat + dLon * dLon);
      }

      expect(distM(p[0], p[1]), closeTo(14, 0.1));
      expect(distM(p[1], p[2]), closeTo(120, 0.5));
      // Orientacao 90 graus: o comprimento corre para leste (latitude constante).
      expect((p[1].latitude - p[2].latitude).abs(), lessThan(1e-6));
    });
  });

  group('particulas de vento', () {
    test('andam a favor do vento e ficam dentro da grade', () {
      final g = _grade();
      final sim = SimuladorVento(quantidade: 200, rnd: math.Random(1));
      sim.passo(g, 1, 0.001);
      final antes = {for (final p in sim.particulas) p: p.lon};
      sim.passo(g, 1, 0.001);
      var paraLeste = 0;
      for (final p in sim.particulas) {
        expect(g.contem(p.lat, p.lon), isTrue);
        if (p.lon > antes[p]!) paraLeste++;
      }
      expect(paraLeste, greaterThan(150), reason: 'u = 10 m/s empurra para leste');
      sim.reduzir();
      expect(sim.particulas.length, 100);
      expect(SimuladorVento.velocidade(g, 1, -27, -52), closeTo(10, 1e-9));
    });
  });

  group('MapaTempoNotifier', () {
    test('abre pela granja do galpao, comeca no frame mais novo do satelite', () async {
      final api = FakeApi();
      final n = MapaTempoNotifier(api);
      await n.iniciar(galpaoId: 'p1');
      expect(n.state.granjaId, 'gA');
      expect(n.state.linhaDoSatelite, isTrue);
      expect(n.state.frameValido, 11);
      expect(n.state.grade, isNotNull);
      expect(n.state.indiceGrade, inInclusiveRange(0, 2));
      n.dispose();
    });

    test('so uma camada raster; campo usa a linha do tempo da grade', () async {
      final n = MapaTempoNotifier(FakeApi());
      await n.iniciar(granjaId: 'gA');
      n.selecionarRaster('temperatura');
      expect(n.state.raster, 'temperatura');
      expect(n.state.linhaDoSatelite, isFalse);
      expect(n.state.linhaDoTempo, hasLength(3));
      expect(n.state.frameValido, 1, reason: 'comeca no agora');
      n.selecionarRaster('temperatura'); // tocar de novo desliga
      expect(n.state.raster, isNull);
      n.dispose();
    });

    test('animacao avanca em loop e para no pause', () async {
      final n = MapaTempoNotifier(FakeApi());
      await n.iniciar(granjaId: 'gA');
      n.definirFrame(11);
      n.avancar();
      expect(n.state.frameValido, 0);
      n.alternarPlay();
      expect(n.state.tocando, isTrue);
      n.alternarPlay();
      expect(n.state.tocando, isFalse);
      n.dispose();
    });

    test('modo internet ruim pede qualidade baixa, sem animacao nem particulas', () async {
      final api = FakeApi();
      final n = MapaTempoNotifier(api);
      await n.iniciar(granjaId: 'gA');
      expect(n.state.particulasAtivas, isTrue);
      await n.definirInternetRuim(true);
      expect(api.manifestsBaixa.last, isTrue);
      expect(n.state.framesNuvens, hasLength(4));
      expect(n.state.podeAnimar, isFalse);
      expect(n.state.particulasAtivas, isFalse);
      n.alternarPlay();
      expect(n.state.tocando, isFalse);
      n.dispose();
    });

    test('sem conexao mostra erro e nenhum dado simulado', () async {
      final api = FakeApi()..falharManifest = true;
      final n = MapaTempoNotifier(api);
      await n.iniciar(granjaId: 'gA');
      expect(n.state.manifest, isNull);
      expect(n.state.grade, isNull);
      expect(n.state.erro, contains('Sem conexão'));
      n.dispose();
    });
  });

  group('MapaTempoScreen', () {
    Future<FakeApi> abrir(WidgetTester tester, {FakeApi? api}) async {
      final fake = api ?? FakeApi();
      tester.view.physicalSize = const Size(1080, 2000);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          mapaTempoApiProvider.overrideWithValue(fake),
          mapaTileProviderFactory.overrideWithValue(() => _TilesVazios()),
        ],
        child: const MaterialApp(home: MapaTempoScreen(granjaId: 'gA', animarParticulas: false)),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return fake;
    }

    testWidgets('mostra mapa, marcadores, linha do tempo e atribuicao', (tester) async {
      await abrir(tester);
      expect(find.byKey(const Key('mapa_flutter_map')), findsOneWidget);
      expect(find.byKey(const Key('mapa_btn_play')), findsOneWidget);
      expect(find.byKey(const Key('mapa_timeline_slider')), findsOneWidget);
      expect(find.byKey(const Key('mapa_marcador_granja_gA')), findsOneWidget);
      expect(find.byKey(const Key('mapa_marcador_galpao_p1')), findsOneWidget);
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);
      expect(find.byType(VentoParticulasLayer), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
    });

    testWidgets('troca camada pelo seletor e exibe a legenda', (tester) async {
      await abrir(tester);
      await tester.tap(find.byKey(const Key('mapa_btn_camadas')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('mapa_sheet_camadas')), findsOneWidget);
      await tester.tap(find.byKey(const Key('mapa_camada_temperatura')));
      await tester.pump();
      Navigator.of(tester.element(find.byKey(const Key('mapa_sheet_camadas')))).pop();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('mapa_camada_grade')), findsOneWidget);
      expect(find.byKey(const Key('mapa_legenda')), findsOneWidget);
      expect(find.text('Temperatura (°C)'), findsOneWidget);
    });

    testWidgets('modo internet ruim desliga o play e as particulas', (tester) async {
      final api = await abrir(tester);
      await tester.tap(find.byKey(const Key('mapa_btn_camadas')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('mapa_switch_internet_ruim')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(api.manifestsBaixa.last, isTrue);
      Navigator.of(tester.element(find.byKey(const Key('mapa_sheet_camadas')))).pop();
      await tester.pump(const Duration(milliseconds: 400));
      final play = tester.widget<IconButton>(find.byKey(const Key('mapa_btn_play')));
      expect(play.onPressed, isNull);
      expect(find.byType(VentoParticulasLayer), findsNothing);
      expect(find.byKey(const Key('mapa_faixa_internet_ruim')), findsOneWidget);
    });

    testWidgets('alerta de aproximacao e dado antigo aparecem em faixas', (tester) async {
      final api = FakeApi()
        ..gradeStale = true
        ..alertasRet = const [
          AlertaAproximacao(id: 'a1', tipo: 'chuva', severidade: 'alta',
              mensagem: 'Chuva forte a ~30 km a sudoeste, chegada estimada em ~60 min'),
        ];
      await abrir(tester, api: api);
      expect(find.byKey(const Key('mapa_alerta_chuva')), findsOneWidget);
      expect(find.textContaining('Chuva forte a ~30 km'), findsOneWidget);
      expect(find.byKey(const Key('mapa_faixa_stale')), findsOneWidget);
    });

    testWidgets('erro de conexao oferece tentar de novo', (tester) async {
      await abrir(tester, api: FakeApi()..falharManifest = true);
      expect(find.byKey(const Key('mapa_erro')), findsOneWidget);
      expect(find.byKey(const Key('mapa_btn_tentar')), findsOneWidget);
    });
  });
}
