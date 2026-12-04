import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/features/mapa_tempo/domain/mapa_models.dart';

/// Granja do usuario para o seletor e os marcadores do mapa.
class GranjaResumo {
  final String id;
  final String nome;
  final double? lat;
  final double? lon;
  const GranjaResumo({required this.id, required this.nome, this.lat, this.lon});
}

/// Acesso ao backend do mapa de tempo. Tudo passa pelo [ApiClient] (JWT e
/// renovacao do token), inclusive os tiles.
abstract class MapaTempoApi {
  Future<ManifestMapa> manifest(String granjaId, {required bool baixa});
  Future<GradeMapa> grade(String granjaId, {required bool baixa});
  Future<List<AlertaAproximacao>> alertas(String granjaId);
  Future<List<GranjaResumo>> granjas();

  /// Granja do galpao (para abrir o mapa a partir da tela de clima).
  Future<String?> granjaDoGalpao(String galpaoId);

  /// Bytes de um tile (caminho relativo a `/api/v1`).
  Future<Uint8List> tile(String caminho);
}

class MapaTempoApiImpl implements MapaTempoApi {
  final ApiClient _api;
  MapaTempoApiImpl(this._api);

  String _q(bool baixa) => baixa ? 'baixa' : 'normal';

  @override
  Future<ManifestMapa> manifest(String granjaId, {required bool baixa}) async {
    final r = await _api.apiGet<ManifestMapa>(
      '/granjas/$granjaId/clima/mapa/manifest',
      queryParams: {'qualidade': _q(baixa)},
      fromJson: (j) => ManifestMapa.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  @override
  Future<GradeMapa> grade(String granjaId, {required bool baixa}) async {
    final r = await _api.apiGet<GradeMapa>(
      '/granjas/$granjaId/clima/mapa/grade',
      queryParams: {'qualidade': _q(baixa)},
      fromJson: (j) => GradeMapa.fromJson(j as Map<String, dynamic>),
    );
    return r.data;
  }

  @override
  Future<List<AlertaAproximacao>> alertas(String granjaId) async {
    final r = await _api.apiGet<List<AlertaAproximacao>>(
      '/granjas/$granjaId/clima/mapa/aproximacao',
      fromJson: (j) => (((j as Map<String, dynamic>)['alertas'] as List?) ??
              const [])
          .map((e) => AlertaAproximacao.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return r.data;
  }

  @override
  Future<List<GranjaResumo>> granjas() async {
    final r = await _api.apiGet<List<GranjaResumo>>(
      '/granjas',
      queryParams: {'page_size': 100},
      fromJson: (j) => ((j as List?) ?? const []).map((e) {
        final m = e as Map<String, dynamic>;
        return GranjaResumo(
          id: m['id'].toString(),
          nome: m['nome'] as String? ?? '',
          lat: (m['latitude'] as num?)?.toDouble(),
          lon: (m['longitude'] as num?)?.toDouble(),
        );
      }).toList(),
    );
    return r.data;
  }

  @override
  Future<String?> granjaDoGalpao(String galpaoId) async {
    final r = await _api.apiGet<String?>(
      '/galpaos',
      queryParams: {'page_size': 200},
      fromJson: (j) {
        for (final e in (j as List?) ?? const []) {
          final m = e as Map<String, dynamic>;
          if (m['id']?.toString() == galpaoId) return m['granja_id']?.toString();
        }
        return null;
      },
    );
    return r.data;
  }

  @override
  Future<Uint8List> tile(String caminho) async {
    final r = await _api.dio.get<List<int>>(
      caminho,
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(r.data ?? const []);
  }
}

final mapaTempoApiProvider = Provider<MapaTempoApi>(
  (ref) => MapaTempoApiImpl(ref.watch(apiClientProvider)),
);
