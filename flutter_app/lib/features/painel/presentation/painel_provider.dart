import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';

/// Dashboard consolidado (`GET /granjas/dashboard`), recriado na troca de usuário.
final painelDashboardProvider =
    FutureProvider.autoDispose<PainelDashboard>((ref) async {
  ref.cacheForScreen();
  final api = ref.watch(apiClientProvider);
  final r = await api.apiGet<PainelDashboard>(
    '/granjas/dashboard',
    fromJson: (j) => PainelDashboard.fromJson(j as Map<String, dynamic>),
  );
  return r.data;
});

/// Comparativo entre granjas e lotes; parâmetro: ativo, finalizado ou todos.
final painelComparativoProvider =
    FutureProvider.autoDispose.family<PainelComparativo, String>((ref, status) async {
  ref.cacheForScreen();
  final api = ref.watch(apiClientProvider);
  final r = await api.apiGet<PainelComparativo>(
    '/granjas/comparativo',
    queryParams: {'status': status},
    fromJson: (j) => PainelComparativo.fromJson(j as Map<String, dynamic>),
  );
  return r.data;
});

/// Predição de peso do lote. O texto da IA só vem com [explicar] (botão).
final predicaoPesoProvider = FutureProvider.autoDispose
    .family<PredicaoResposta, ({String loteId, bool explicar})>((ref, p) async {
  ref.scopeToUser();
  final api = ref.watch(apiClientProvider);
  final r = await api.apiGet<PredicaoResposta>(
    '/lotes/${p.loteId}/predicao-peso',
    queryParams: p.explicar ? {'explicar': 'true'} : null,
    fromJson: (j) => PredicaoResposta.fromJson(j as Map<String, dynamic>),
  );
  return r.data;
});

/// Anomalias do lote.
final anomaliasLoteProvider = FutureProvider.autoDispose
    .family<AnomaliasResposta, ({String loteId, bool explicar})>((ref, p) async {
  ref.scopeToUser();
  final api = ref.watch(apiClientProvider);
  final r = await api.apiGet<AnomaliasResposta>(
    '/lotes/${p.loteId}/anomalias',
    queryParams: p.explicar ? {'explicar': 'true'} : null,
    fromJson: (j) => AnomaliasResposta.fromJson(j as Map<String, dynamic>),
  );
  return r.data;
});
