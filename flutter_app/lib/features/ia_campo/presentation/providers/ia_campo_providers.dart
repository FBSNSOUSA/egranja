import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';

import '../../data/ia_campo_api.dart';
import '../../domain/ia_campo_models.dart';

final iaCampoApiProvider = Provider<IACampoApi>((ref) {
  return IACampoApi(ref.watch(apiClientProvider), ref.watch(mediaUploadHelperProvider));
});

/// Resumo da IA de campo do lote.
final iaCampoResumoProvider = FutureProvider.autoDispose.family<ResumoIACampo, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(iaCampoApiProvider).resumo(loteId);
});

/// Liga/desliga por granja.
final iaCampoConfigProvider = FutureProvider.autoDispose.family<ConfigIACampo, String>((ref, granjaId) {
  ref.scopeToUser();
  return ref.watch(iaCampoApiProvider).config(granjaId);
});

/// Fila de rotulagem do usuário no lote.
final iaCampoFilaProvider =
    FutureProvider.autoDispose.family<({String papel, List<CapturaIA> itens}), String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(iaCampoApiProvider).filaRotulagem(loteId);
});
