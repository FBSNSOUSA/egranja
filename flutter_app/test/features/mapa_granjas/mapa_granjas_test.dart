import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';

import 'package:egranja_flutter/features/mapa_granjas/presentation/mapa_granjas_provider.dart';
import 'package:egranja_flutter/features/mapa_granjas/presentation/mapa_granjas_screen.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';

PainelDashboard _dash() => PainelDashboard.fromJson({
      'granjas': [
        {
          'id': 'g1',
          'nome': 'Granja Sol',
          'latitude': -23.55,
          'longitude': -46.63,
          'total_galpoes': 3,
          'lotes': [
            {
              'lote_id': 'L1',
              'galpao_id': 'gp1',
              'status': 'ativo',
              'dias_de_vida': 21,
              'aves_vivas': 19000,
              'aves_alojadas': 20000,
              'peso_medio_g': 1100,
              'peso_padrao_g': 1116,
              'desvio_peso_pct': -1.4,
              'ica': 1.5,
              'iep': 350,
            },
            {'lote_id': 'L0', 'galpao_id': 'gp2', 'status': 'finalizado'},
          ],
        }
      ],
    });

final _galpoes = <Map<String, dynamic>>[
  {'id': 'gp1', 'nome': 'Galpão 1', 'granja_id': 'g1', 'latitude': -23.551, 'longitude': -46.631},
  {'id': 'gp2', 'nome': 'Galpão 2', 'granja_id': 'g1', 'latitude': -23.552, 'longitude': -46.632},
  {'id': 'gp3', 'nome': 'Galpão 3', 'granja_id': 'g1', 'latitude': 0, 'longitude': 0},
];

void main() {
  group('montarMapa', () {
    test('liga o lote ativo ao galpão e ignora lote finalizado', () {
      final d = montarMapa(_dash(), _galpoes);
      expect(d.galpoes.firstWhere((g) => g.id == 'gp1').lote?.loteId, 'L1');
      expect(d.galpoes.firstWhere((g) => g.id == 'gp2').lote, isNull);
      expect(d.galpoes.first.granjaNome, 'Granja Sol');
    });

    test('coordenada 0,0 ou fora do mundo vira sem posição', () {
      final d = montarMapa(_dash(), _galpoes);
      expect(d.semPosicao.map((g) => g.id), ['gp3']);
      expect(d.pontos, hasLength(3)); // granja + 2 galpões
      expect(coordenadaValida(91, 10), isNull);
      expect(coordenadaValida(10, 181), isNull);
      expect(coordenadaValida(null, 10), isNull);
      expect(coordenadaValida(-23.5, -46.6), const LatLng(-23.5, -46.6));
    });
  });

  Future<void> pump(WidgetTester t, MapaDados dados) async {
    await initializeDateFormatting('pt_BR');
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [mapaGranjasProvider.overrideWith((ref) async => dados)],
      child: const MaterialApp(
        home: Scaffold(body: MapaGranjasScreen(tiles: SizedBox.shrink())),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('desenha o mapa com marcadores e lista os galpões sem posição', (t) async {
    await pump(t, montarMapa(_dash(), _galpoes));
    expect(find.byKey(const Key('mapa_granjas_map')), findsOneWidget);
    expect(find.byKey(const Key('marcador_granja')), findsOneWidget);
    expect(find.byKey(const Key('marcador_galpao_gp1')), findsOneWidget);
    expect(find.byKey(const Key('marcador_galpao_gp2')), findsOneWidget);
    expect(find.byKey(const Key('galpao_sem_posicao_gp3')), findsOneWidget);
  });

  testWidgets('tocar no galpão abre a folha com o lote ativo em pt-BR', (t) async {
    await pump(t, montarMapa(_dash(), _galpoes));
    await t.tap(find.byKey(const Key('marcador_galpao_gp1')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sheet_lote')), findsOneWidget);
    expect(find.textContaining('19.000 aves vivas'), findsOneWidget);
    expect(find.textContaining('1,1 kg'), findsOneWidget);
    expect(find.byKey(const Key('sheet_abrir_galpao')), findsOneWidget);
    expect(find.byKey(const Key('sheet_abrir_lote')), findsOneWidget);
    expect(t.getSize(find.byKey(const Key('sheet_abrir_galpao'))).height, greaterThanOrEqualTo(48));
  });

  testWidgets('galpão sem lote ativo avisa na folha', (t) async {
    await pump(t, montarMapa(_dash(), _galpoes));
    await t.tap(find.byKey(const Key('marcador_galpao_gp2')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sheet_sem_lote')), findsOneWidget);
    expect(find.byKey(const Key('sheet_abrir_lote')), findsNothing);
  });

  testWidgets('sem nenhuma coordenada o mapa explica o que fazer', (t) async {
    final sem = montarMapa(PainelDashboard.fromJson({'granjas': [{'id': 'g1', 'nome': 'X', 'lotes': []}]}),
        [{'id': 'gp1', 'nome': 'G1', 'granja_id': 'g1'}]);
    await pump(t, sem);
    expect(find.byKey(const Key('mapa_sem_coordenadas')), findsOneWidget);
  });

  testWidgets('sem granjas mostra estado vazio', (t) async {
    await pump(t, const MapaDados(granjas: [], galpoes: []));
    expect(find.text('Nenhuma granja no mapa'), findsOneWidget);
  });
}
