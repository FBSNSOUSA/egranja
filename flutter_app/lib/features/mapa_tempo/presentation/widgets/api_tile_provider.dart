import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/mapa_tempo/data/mapa_tempo_api.dart';

/// Busca os bytes de um tile pelo caminho relativo a `/api/v1`.
typedef BuscarTile = Future<Uint8List> Function(String caminho);

/// [TileProvider] que busca os tiles no proxy do backend pelo [ApiClient]
/// (JWT e renovacao do token). O template e relativo, ex.:
/// `/clima/mapa/tiles/base/{z}/{x}/{y}`.
class ApiTileProvider extends TileProvider {
  final BuscarTile buscar;
  ApiTileProvider(this.buscar);

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      ApiTileImage(getTileUrl(coordinates, options), buscar);
}

/// Imagem de um tile do proxy. A chave e o caminho (o [ImageCache] reusa os
/// frames ja baixados ao animar).
@immutable
class ApiTileImage extends ImageProvider<ApiTileImage> {
  final String caminho;
  final BuscarTile buscar;
  const ApiTileImage(this.caminho, this.buscar);

  @override
  Future<ApiTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<ApiTileImage>(this);

  @override
  ImageStreamCompleter loadImage(ApiTileImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _carregar(decode), scale: 1);

  Future<ui.Codec> _carregar(ImageDecoderCallback decode) async {
    final bytes = await buscar(caminho);
    if (bytes.isEmpty) throw StateError('tile vazio: $caminho');
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is ApiTileImage && other.caminho == caminho;

  @override
  int get hashCode => caminho.hashCode;
}

/// Fabrica dos tile providers (os testes trocam por imagens locais).
final mapaTileProviderFactory = Provider<TileProvider Function()>((ref) {
  final api = ref.watch(mapaTempoApiProvider);
  return () => ApiTileProvider(api.tile);
});
