import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';

import '../../data/trilha_api.dart';
import '../../domain/trilha_models.dart';

/// API da trilha de auditoria.
final trilhaApiProvider = Provider<TrilhaApi>((ref) {
  return TrilhaApi(ref.watch(apiClientProvider));
});

/// Elos da trilha do lote.
final trilhaCadeiaProvider =
    FutureProvider.autoDispose.family<TrilhaCadeia, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(trilhaApiProvider).fetchCadeia(loteId);
});

/// Certificado do lote (`null` se nao houver eventos).
final trilhaCertificadoProvider = FutureProvider.autoDispose
    .family<CertificadoTrilha?, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(trilhaApiProvider).certificado(loteId);
});
