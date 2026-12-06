import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/features/mapa_granjas/presentation/mapa_granjas_provider.dart';
import 'package:egranja_flutter/features/mapa_tempo/presentation/widgets/api_tile_provider.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_screen.dart';

/// Mapa base pelo proxy do backend (D50): o upstream (OSM em dev,
/// tileserver-gl em produção) é configurado no servidor.
const String kMapTileUrl = '/clima/mapa/tiles/base/{z}/{x}/{y}';

/// Mapa de granjas e galpões do usuário (`flutter_map`, BSD). Mostra as
/// granjas e os galpões com coordenadas; os sem posição aparecem numa lista
/// abaixo do mapa, com atalho para cadastrar a posição.
class MapaGranjasScreen extends ConsumerWidget {
  const MapaGranjasScreen({super.key, this.tiles});

  /// Camada de tiles alternativa (testes). Nula usa [kMapTileUrl].
  final Widget? tiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapaGranjasProvider);
    return async.when(
      loading: () => const SkeletonList(itemCount: 3),
      error: (e, _) => AppErrorWidget(
        message: 'Não foi possível carregar o mapa. Verifique a conexão.',
        onRetry: () => ref.invalidate(mapaGranjasProvider),
      ),
      data: (d) {
        if (d.granjas.isEmpty && d.galpoes.isEmpty) {
          return EmptyState(
            icon: Icons.map_outlined,
            titulo: 'Nenhuma granja no mapa',
            descricao: 'Cadastre uma granja com a localização para vê-la aqui.',
            actionLabel: 'Cadastrar granja',
            onAction: () => context.pushNamed(RouteNames.granjaForm),
          );
        }
        return _Mapa(dados: d, tiles: tiles);
      },
    );
  }
}

class _Mapa extends ConsumerStatefulWidget {
  const _Mapa({required this.dados, this.tiles});
  final MapaDados dados;
  final Widget? tiles;

  @override
  ConsumerState<_Mapa> createState() => _MapaState();
}

class _MapaState extends ConsumerState<_Mapa> {
  final _controller = MapController();
  TileProvider? _tilesBase;

  TileProvider get _tiles =>
      _tilesBase ??= ref.read(mapaTileProviderFactory)();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  MapOptions _opcoes(List<LatLng> pontos) {
    if (pontos.length >= 2) {
      return MapOptions(
        initialCameraFit: CameraFit.coordinates(coordinates: pontos, padding: const EdgeInsets.all(56), maxZoom: 16),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      );
    }
    return MapOptions(
      initialCenter: pontos.isEmpty ? const LatLng(-15.78, -47.93) : pontos.first,
      initialZoom: pontos.isEmpty ? 4 : 15,
      interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
    );
  }

  void _abrirGalpao(MapaGalpao g) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => _GalpaoSheet(galpao: g),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dados;
    final pontos = d.pontos;
    final semPos = d.semPosicao;
    return Column(
      children: [
        Expanded(
          child: Semantics(
            label: 'Mapa com ${d.granjas.where((g) => g.posicao != null).length} granjas e '
                '${d.galpoes.where((g) => g.posicao != null).length} galpões',
            child: FlutterMap(
              key: const Key('mapa_granjas_map'),
              mapController: _controller,
              options: _opcoes(pontos),
              children: [
                widget.tiles ??
                    TileLayer(
                      urlTemplate: kMapTileUrl,
                      tileProvider: _tiles,
                      userAgentPackageName: 'br.com.granjex.app',
                    ),
                MarkerLayer(markers: [
                  for (final g in d.granjas)
                    if (g.posicao != null)
                      Marker(
                        point: g.posicao!,
                        width: 48,
                        height: 48,
                        child: Semantics(
                          button: true,
                          label: 'Granja ${g.nome}',
                          child: Tooltip(
                            message: g.nome,
                            child: const Icon(Icons.agriculture, key: Key('marcador_granja'), size: 36, color: AppColors.primaryDark),
                          ),
                        ),
                      ),
                  for (final g in d.galpoes)
                    if (g.posicao != null)
                      Marker(
                        point: g.posicao!,
                        width: 48,
                        height: 48,
                        child: Semantics(
                          button: true,
                          label: 'Galpão ${g.nome}${g.lote != null ? ', lote ativo' : ', sem lote ativo'}',
                          child: GestureDetector(
                            key: Key('marcador_galpao_${g.id}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _abrirGalpao(g),
                            child: Icon(
                              g.lote != null ? Icons.home_work : Icons.home_work_outlined,
                              size: 34,
                              color: g.lote != null ? const Color(0xFF1B5E20) : AppColors.gray700,
                            ),
                          ),
                        ),
                      ),
                ]),
                const RichAttributionWidget(
                  attributions: [TextSourceAttribution('Colaboradores do OpenStreetMap')],
                ),
              ],
            ),
          ),
        ),
        if (pontos.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Nenhuma granja ou galpão tem localização cadastrada. Edite o cadastro e informe a latitude e a longitude.',
              key: Key('mapa_sem_coordenadas'),
            ),
          ),
        if (semPos.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 168),
            child: ListView(
              key: const Key('mapa_sem_posicao'),
              shrinkWrap: true,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text('Galpões sem localização', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                for (final g in semPos)
                  ListTile(
                    key: Key('galpao_sem_posicao_${g.id}'),
                    minTileHeight: 48,
                    leading: const Icon(Icons.location_off_outlined),
                    title: Text(g.nome),
                    subtitle: Text(g.granjaNome ?? ''),
                    onTap: () => context.pushNamed(RouteNames.galpaoDetalhe, pathParameters: {'galpaoId': g.id}),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _GalpaoSheet extends StatelessWidget {
  const _GalpaoSheet({required this.galpao});
  final MapaGalpao galpao;

  @override
  Widget build(BuildContext context) {
    final l = galpao.lote;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(galpao.nome, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            if (galpao.granjaNome != null) Text(galpao.granjaNome!, style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            if (l == null)
              const Text('Sem lote ativo neste galpão.', key: Key('sheet_sem_lote'))
            else ...[
              Text('Lote ativo · ${l.diasDeVida} dias · ${PainelFmt.int_(l.avesVivas)} aves vivas', key: const Key('sheet_lote')),
              Text('Peso ${PainelFmt.peso(l.pesoMedioG)} (${PainelFmt.pctSinal(l.desvioPesoPct)} do padrão)',
                  style: TextStyle(color: corDesvioPeso(l.desvioPesoPct), fontWeight: FontWeight.w600)),
              Text('CA ${PainelFmt.dec(l.ica, 3)} · IEP ${PainelFmt.dec(l.iep, 0)} · mortalidade ${PainelFmt.pct(l.mortalidadePct)}'),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                key: const Key('sheet_abrir_galpao'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () {
                  Navigator.of(context).pop();
                  context.pushNamed(RouteNames.galpaoDetalhe, pathParameters: {'galpaoId': galpao.id});
                },
                icon: const Icon(Icons.home_work_outlined),
                label: const Text('Abrir galpão'),
              ),
              if (l != null)
                OutlinedButton.icon(
                  key: const Key('sheet_abrir_lote'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.pushNamed(RouteNames.loteDetail, pathParameters: {'loteId': l.loteId});
                  },
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: const Text('Abrir lote'),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
