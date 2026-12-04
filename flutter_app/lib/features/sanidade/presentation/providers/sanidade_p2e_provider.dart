import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';

import '../../data/sanidade_p2e_api.dart';
import '../../domain/entities/sanidade_models.dart';

/// API de sanidade do P2-E (GTA, biosseguridade, vacinas programadas).
final sanidadeP2eApiProvider = Provider<SanidadeP2eApi>((ref) {
  return SanidadeP2eApi(ref.watch(apiClientProvider));
});

/// Lista unica de causas de mortalidade (D25). O formulario de mortalidade
/// deve montar o seletor a partir deste provider, nao de uma lista fixa.
final causasMortalidadeProvider =
    FutureProvider.autoDispose<List<CausaMortalidade>>((ref) {
  return ref.watch(sanidadeP2eApiProvider).fetchCausasMortalidade();
});

/// Resumo do lote para a GTA e GTAs emitidas.
final gtaResumoProvider =
    FutureProvider.autoDispose.family<GtaResumo, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(sanidadeP2eApiProvider).fetchGta(loteId);
});

/// Catalogo de itens da biosseguridade.
final itensBiosseguridadeProvider =
    FutureProvider.autoDispose<List<ItemBiosseguranca>>((ref) {
  return ref.watch(sanidadeP2eApiProvider).fetchItensBiosseguranca();
});

/// Checklists de biosseguridade ja registrados na granja.
final biosseguridadeProvider = FutureProvider.autoDispose
    .family<List<ChecklistBiosseguranca>, String>((ref, granjaId) {
  ref.scopeToUser();
  return ref.watch(sanidadeP2eApiProvider).fetchBiosseguranca(granjaId);
});

/// Calendario de vacinas do lote.
final vacinasProgramadasProvider = FutureProvider.autoDispose
    .family<List<VacinaProgramada>, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(sanidadeP2eApiProvider).fetchProgramadas(loteId);
});
