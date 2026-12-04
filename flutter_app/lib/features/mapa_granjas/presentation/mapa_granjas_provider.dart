import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_provider.dart';

/// Galpão do usuário com a posição (quando cadastrada) e o lote ativo.
class MapaGalpao {
  const MapaGalpao({
    required this.id,
    required this.nome,
    this.granjaId,
    this.granjaNome,
    this.posicao,
    this.lote,
  });

  final String id;
  final String nome;
  final String? granjaId;
  final String? granjaNome;
  final LatLng? posicao;

  /// Lote ativo do galpão (indicadores oficiais do painel), se houver.
  final PainelLote? lote;
}

/// Granja com a posição (quando cadastrada).
class MapaGranja {
  const MapaGranja({required this.id, required this.nome, this.posicao, required this.totalGalpoes});

  final String id;
  final String nome;
  final LatLng? posicao;
  final int totalGalpoes;
}

/// Tudo o que o mapa desenha.
class MapaDados {
  const MapaDados({required this.granjas, required this.galpoes});

  final List<MapaGranja> granjas;
  final List<MapaGalpao> galpoes;

  /// Coordenadas válidas de granjas e galpões, para enquadrar a câmera.
  List<LatLng> get pontos => [
        for (final g in granjas)
          if (g.posicao != null) g.posicao!,
        for (final g in galpoes)
          if (g.posicao != null) g.posicao!,
      ];

  List<MapaGalpao> get semPosicao => galpoes.where((g) => g.posicao == null).toList();
}

/// Coordenada válida: dentro dos limites e fora de (0, 0), que o app
/// antigo gravava como "sem posição".
LatLng? coordenadaValida(num? lat, num? lng) {
  if (lat == null || lng == null) return null;
  final la = lat.toDouble();
  final lo = lng.toDouble();
  if (la.abs() > 90 || lo.abs() > 180) return null;
  if (la == 0 && lo == 0) return null;
  return LatLng(la, lo);
}

/// Junta granjas e lotes ativos (`/granjas/dashboard`) com os galpões
/// (`/galpaos`). Função pura, testada.
MapaDados montarMapa(PainelDashboard dash, List<Map<String, dynamic>> galpoesJson) {
  final lotePorGalpao = <String, PainelLote>{
    for (final g in dash.granjas)
      for (final l in g.lotes)
        if (l.ativo) l.galpaoId: l,
  };
  final nomeGranja = {for (final g in dash.granjas) g.id: g.nome};
  return MapaDados(
    granjas: [
      for (final g in dash.granjas)
        MapaGranja(
          id: g.id,
          nome: g.nome,
          posicao: coordenadaValida(g.latitude, g.longitude),
          totalGalpoes: g.totalGalpoes,
        ),
    ],
    galpoes: [
      for (final j in galpoesJson)
        MapaGalpao(
          id: j['id'] as String,
          nome: j['nome'] as String? ?? 'Galpão',
          granjaId: j['granja_id'] as String?,
          granjaNome: (j['granja_nome'] as String?) ?? nomeGranja[j['granja_id']],
          posicao: coordenadaValida(j['latitude'] as num?, j['longitude'] as num?),
          lote: lotePorGalpao[j['id']],
        ),
    ],
  );
}

final mapaGranjasProvider = FutureProvider.autoDispose<MapaDados>((ref) async {
  ref.cacheForScreen();
  final api = ref.watch(apiClientProvider);
  final dash = await ref.watch(painelDashboardProvider.future);
  final r = await api.apiGet<List<Map<String, dynamic>>>(
    '/galpaos',
    fromJson: (j) => ((j as List?) ?? const []).cast<Map<String, dynamic>>(),
  );
  return montarMapa(dash, r.data);
});
