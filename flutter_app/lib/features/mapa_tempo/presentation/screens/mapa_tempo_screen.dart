import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'package:egranja_flutter/features/mapa_tempo/domain/mapa_models.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/providers/mapa_tempo_provider.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/api_tile_provider.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/grade_layer.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/mapa_controles.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/vento_particulas_layer.dart';

/// Mapa de tempo em tempo real (D50): mapa base OSM pelo proxy, nuvens GIBS
/// animadas, campos do modelo (chuva, temperatura, umidade), particulas de
/// vento, granjas e galpoes, legenda, linha do tempo e alertas de
/// aproximacao. Modo internet ruim: menos frames, tiles menores, sem animacao.
class MapaTempoScreen extends ConsumerStatefulWidget {
  final String? granjaId;
  final String? galpaoId;

  /// Desliga o Ticker das particulas (widget tests).
  final bool animarParticulas;

  const MapaTempoScreen({
    super.key,
    this.granjaId,
    this.galpaoId,
    this.animarParticulas = true,
  });

  @override
  ConsumerState<MapaTempoScreen> createState() => _MapaTempoScreenState();
}

class _MapaTempoScreenState extends ConsumerState<MapaTempoScreen> {
  final _mapController = MapController();
  late final TileProvider _tilesBase;
  late final TileProvider _tilesNuvens;

  @override
  void initState() {
    super.initState();
    final fabrica = ref.read(mapaTileProviderFactory);
    _tilesBase = fabrica();
    _tilesNuvens = fabrica();
    Future.microtask(() => ref
        .read(mapaTempoProvider.notifier)
        .iniciar(granjaId: widget.granjaId, galpaoId: widget.galpaoId));
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(mapaTempoProvider);
    final man = st.manifest;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Flexible(
              child: Text('Mapa de tempo', overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('Beta', style: Theme.of(context).textTheme.labelSmall),
            ),
          ],
        ),
        actions: [
          if (st.granjas.length > 1) _seletorGranja(st),
          Semantics(
            button: true,
            label: 'Camadas do mapa',
            child: IconButton(
              key: const Key('mapa_btn_camadas'),
              tooltip: 'Camadas',
              icon: const Icon(Icons.layers),
              onPressed: man == null ? null : _abrirCamadas,
            ),
          ),
        ],
      ),
      body: _corpo(st),
      bottomNavigationBar: man == null
          ? null
          : LinhaDoTempoBar(
              key: const Key('mapa_linha_do_tempo'),
              tempos: st.linhaDoTempo,
              indice: st.frameValido,
              tocando: st.tocando,
              podeAnimar: st.podeAnimar,
              motivoSemAnimacao: st.internetRuim
                  ? 'Animação desligada no modo internet ruim'
                  : null,
              agora: DateTime.now().toUtc(),
              aoMudar: ref.read(mapaTempoProvider.notifier).definirFrame,
              aoPlay: ref.read(mapaTempoProvider.notifier).alternarPlay,
            ),
    );
  }

  Widget _seletorGranja(MapaTempoState st) {
    return PopupMenuButton<String>(
      key: const Key('mapa_btn_granja'),
      tooltip: 'Trocar granja',
      icon: const Icon(Icons.agriculture),
      onSelected: (id) => ref.read(mapaTempoProvider.notifier).selecionarGranja(id),
      itemBuilder: (_) => [
        for (final g in st.granjas)
          PopupMenuItem(
            key: Key('mapa_granja_${g.id}'),
            value: g.id,
            enabled: g.lat != null && g.lon != null,
            child: Text(g.lat == null ? '${g.nome} (sem localização)' : g.nome),
          ),
      ],
    );
  }

  Widget _corpo(MapaTempoState st) {
    final man = st.manifest;
    if (man == null) {
      if (st.carregando || st.erro == null) {
        return const Center(
          child: CircularProgressIndicator(key: Key('mapa_carregando')),
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 12),
              Text(st.erro!, key: const Key('mapa_erro'), textAlign: TextAlign.center),
              if (st.erro != kErroSemGranja) ...[
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('mapa_btn_tentar'),
                  onPressed: () => ref.read(mapaTempoProvider.notifier).carregar(),
                  child: const Text('Tentar novamente'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    final camada = st.camadaRaster;
    final legenda = camada?.legenda ??
        (st.particulasAtivas ? man.camada('vento')?.legenda : null);
    final tituloLegenda = camada?.legenda != null ? camada!.titulo : 'Vento';
    return Stack(
      children: [
        Positioned.fill(child: _mapa(st, man)),
        Positioned(
          left: 8,
          right: 8,
          top: 8,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final a in st.alertas) AlertaBanner(alerta: a),
              if (st.internetRuim)
                const _Faixa(
                  key: Key('mapa_faixa_internet_ruim'),
                  texto: 'Modo internet ruim: menos frames e sem animação',
                  icone: Icons.network_check,
                ),
              if (st.grade?.stale ?? false)
                _Faixa(
                  key: const Key('mapa_faixa_stale'),
                  texto:
                      'Dados do modelo de ${_hora(st.grade!.atualizadoEm)} (sem atualização)',
                  icone: Icons.history,
                ),
              if (st.erroGrade != null && camada?.grupo == 'campo')
                _Faixa(
                  key: const Key('mapa_faixa_erro_grade'),
                  texto: 'Camadas do modelo indisponíveis: ${st.erroGrade}',
                  icone: Icons.cloud_off,
                ),
              if (st.carregando) const LinearProgressIndicator(),
            ],
          ),
        ),
        if (legenda != null)
          Positioned(
            left: 8,
            bottom: 28,
            child: LegendaMapa(titulo: tituloLegenda, legenda: legenda),
          ),
        Positioned(
          right: 8,
          bottom: 28,
          child: Semantics(
            button: true,
            label: 'Centralizar na granja',
            child: FloatingActionButton.small(
              key: const Key('mapa_btn_ver_granja'),
              heroTag: 'mapa_ver_granja',
              tooltip: 'Ver granja',
              onPressed: () => _mapController.move(
                  LatLng(man.granja.lat, man.granja.lon), 15),
              child: const Icon(Icons.my_location),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            color: Colors.white70,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Text(
              man.atribuicao,
              key: const Key('mapa_atribuicao'),
              style: const TextStyle(fontSize: 10, color: Colors.black87),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }

  Widget _mapa(MapaTempoState st, ManifestMapa man) {
    final centro = LatLng(man.granja.lat, man.granja.lon);
    final camada = st.camadaRaster;
    final frame = st.frameNuvens;
    final grade = st.grade;
    final ig = st.indiceGrade;
    final ventoLeg = man.camada('vento')?.legenda ??
        const Legenda(unidade: 'km/h', paradas: [Parada(0, Colors.white)]);
    return KeyedSubtree(
      key: ValueKey('mapa_${man.granja.id}'),
      child: FlutterMap(
        key: const Key('mapa_flutter_map'),
        mapController: _mapController,
        options: MapOptions(
          initialCenter: centro,
          initialZoom: 8.5,
          minZoom: 3,
          maxZoom: 18,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onTap: (_, p) => _valorNoPonto(st, p),
        ),
        children: [
          TileLayer(
            urlTemplate: man.base.frames.isNotEmpty
                ? man.base.frames.first.url
                : '/clima/mapa/tiles/base/{z}/{x}/{y}',
            maxNativeZoom: man.base.maxZoom,
            tileProvider: _tilesBase,
            userAgentPackageName: 'br.com.granjex.app',
            tileDisplay: const TileDisplay.instantaneous(),
          ),
          if (camada?.grupo == 'nuvens' && frame != null)
            Opacity(
              opacity: 0.8,
              child: TileLayer(
                key: ValueKey(frame.url),
                urlTemplate: frame.url,
                maxNativeZoom: camada!.maxZoom,
                tileProvider: _tilesNuvens,
                userAgentPackageName: 'br.com.granjex.app',
                tileDisplay: const TileDisplay.instantaneous(),
              ),
            ),
          if (camada?.grupo == 'campo' && grade != null && camada!.legenda != null)
            GradeLayer(
              key: const Key('mapa_camada_grade'),
              grade: grade,
              variavel: camada.variavel ?? camada.id,
              tempo: ig,
              legenda: camada.legenda!,
              sub: st.internetRuim ? 2 : 4,
            ),
          if (st.particulasAtivas)
            VentoParticulasLayer(
              key: ValueKey('vento_${grade!.atualizadoEm}_$ig'),
              grade: grade,
              tempo: ig,
              legenda: ventoLeg,
              animar: widget.animarParticulas,
            ),
          CircleLayer(circles: [
            for (final km in _aneis(man.raioAlertaKm))
              CircleMarker(
                point: centro,
                radius: km * 1000,
                useRadiusInMeter: true,
                color: Colors.transparent,
                borderColor: Colors.black45,
                borderStrokeWidth: 1,
              ),
          ]),
          PolygonLayer(polygons: [
            for (final g in man.galpoes)
              if ((g.comprimentoM ?? 0) > 0 && (g.larguraM ?? 0) > 0)
                Polygon(
                  points: plantaGalpao(g),
                  color: Colors.orange.withValues(alpha: 0.6),
                  borderColor: Colors.deepOrange,
                  borderStrokeWidth: 1,
                ),
          ]),
          MarkerLayer(markers: _marcadores(st, man)),
        ],
      ),
    );
  }

  List<double> _aneis(double raio) {
    final out = <double>[10, 30, raio];
    return out.where((k) => k <= raio).toSet().toList()..sort();
  }

  List<Marker> _marcadores(MapaTempoState st, ManifestMapa man) {
    final ms = <Marker>[];
    final vistos = <String>{};
    void granja(String id, String nome, double lat, double lon, bool atual) {
      if (!vistos.add(id)) return;
      ms.add(Marker(
        point: LatLng(lat, lon),
        width: 44,
        height: 44,
        child: Semantics(
          label: 'Granja $nome',
          child: Tooltip(
            message: nome,
            child: Icon(Icons.home_work,
                key: Key('mapa_marcador_granja_$id'),
                size: atual ? 36 : 28,
                color: atual ? Colors.deepOrange : Colors.brown),
          ),
        ),
      ));
    }

    granja(man.granja.id, man.granja.nome, man.granja.lat, man.granja.lon, true);
    for (final g in st.granjas) {
      if (g.lat != null && g.lon != null) granja(g.id, g.nome, g.lat!, g.lon!, false);
    }
    for (final g in man.galpoes) {
      ms.add(Marker(
        point: LatLng(g.lat, g.lon),
        width: 32,
        height: 32,
        child: Semantics(
          label: 'Galpão ${g.nome}',
          child: Tooltip(
            message: g.nome,
            child: Icon(Icons.warehouse,
                key: Key('mapa_marcador_galpao_${g.id}'), size: 22, color: Colors.indigo),
          ),
        ),
      ));
    }
    return ms;
  }

  void _valorNoPonto(MapaTempoState st, LatLng p) {
    final g = st.grade;
    if (g == null || !g.contem(p.latitude, p.longitude)) return;
    final i = st.indiceGrade;
    final t = g.valor('temperatura', i, p.latitude, p.longitude);
    final c = g.valor('chuva', i, p.latitude, p.longitude);
    final v = g.valor('vento', i, p.latitude, p.longitude);
    final u = g.valor('umidade', i, p.latitude, p.longitude);
    final partes = <String>[
      if (t != null) '${numeroBR(t)} °C',
      if (u != null) 'umidade ${numeroBR(u)}%',
      if (c != null) 'chuva ${numeroBR(c)} mm/h',
      if (v != null) 'vento ${numeroBR(v)} km/h',
    ];
    if (partes.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const Key('mapa_valor_ponto'),
      content: Text('${rotuloInstante(g.tempos[i], DateTime.now().toUtc())}: ${partes.join(' · ')}'),
    ));
  }

  void _abrirCamadas() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const CamadasSheet(),
    );
  }

  String _hora(DateTime t) {
    final l = t.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }
}

/// Planta orientada do galpao (retangulo comprimento x largura girado pela
/// orientacao), para desenhar no mapa.
List<LatLng> plantaGalpao(LocalMapa g) {
  final c = (g.comprimentoM ?? 0) / 2, l = (g.larguraM ?? 0) / 2;
  final ang = (g.orientacaoGraus ?? 0) * math.pi / 180;
  const mPorGrauLat = 111320.0;
  final mPorGrauLon = mPorGrauLat * math.cos(g.lat * math.pi / 180);
  LatLng ponto(double ao, double ac) {
    // ac: ao longo do comprimento (direcao da orientacao); ao: transversal.
    final norte = ac * math.cos(ang) - ao * math.sin(ang);
    final leste = ac * math.sin(ang) + ao * math.cos(ang);
    return LatLng(g.lat + norte / mPorGrauLat, g.lon + leste / mPorGrauLon);
  }

  return [ponto(-l, -c), ponto(l, -c), ponto(l, c), ponto(-l, c)];
}

class _Faixa extends StatelessWidget {
  final String texto;
  final IconData icone;
  const _Faixa({super.key, required this.texto, required this.icone});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFFFFF3C4),
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(children: [
          Icon(icone, size: 18, color: Colors.black87),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: const TextStyle(color: Colors.black87))),
        ]),
      ),
    );
  }
}

/// Seletor de camadas: uma raster principal (nuvens ou campo do modelo) mais
/// vento, e o modo internet ruim. Chips grandes (luva e sol).
class CamadasSheet extends ConsumerWidget {
  const CamadasSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(mapaTempoProvider);
    final n = ref.read(mapaTempoProvider.notifier);
    final rasters = st.manifest?.camadas.where((c) => c.raster).toList() ?? const [];
    final vento = st.manifest?.camada('vento');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          key: const Key('mapa_sheet_camadas'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Camada principal', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('mapa_camada_nenhuma'),
                  label: const Text('Nenhuma'),
                  selected: st.raster == null,
                  onSelected: (_) => n.selecionarRaster(null),
                ),
                for (final c in rasters)
                  Semantics(
                    label: 'Camada ${c.titulo}',
                    selected: st.raster == c.id,
                    child: ChoiceChip(
                      key: Key('mapa_camada_${c.id}'),
                      label: Text(c.titulo),
                      selected: st.raster == c.id,
                      onSelected: (_) => n.selecionarRaster(c.id),
                    ),
                  ),
              ],
            ),
            if (vento != null) ...[
              const SizedBox(height: 12),
              Semantics(
                label: 'Partículas de vento',
                toggled: st.vento,
                child: FilterChip(
                  key: const Key('mapa_camada_vento'),
                  avatar: const Icon(Icons.air, size: 18),
                  label: Text(st.internetRuim
                      ? 'Vento (desligado no modo internet ruim)'
                      : 'Vento (partículas)'),
                  selected: st.vento,
                  onSelected: (_) => n.alternarVento(),
                ),
              ),
            ],
            const Divider(height: 24),
            SwitchListTile(
              key: const Key('mapa_switch_internet_ruim'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Modo internet ruim'),
              subtitle: const Text('Menos frames, tiles menores e sem animação'),
              value: st.internetRuim,
              onChanged: (v) => n.definirInternetRuim(v),
            ),
          ],
        ),
      ),
    );
  }
}
