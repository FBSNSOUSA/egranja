import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';

import '../../data/operacional_api.dart';

final operacionalApiProvider = Provider<OperacionalApi>((ref) {
  return OperacionalApi(ref.watch(apiClientProvider));
});

/// Galpões do aparelho (vêm do pull do sync, funcionam offline).
final galpoesLocaisProvider = StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  ref.scopeToUser();
  final lista = ref.watch(syncedRecordsProvider).watch(SyncEntity.galpao);
  return lista.map((l) => [...l]..sort((a, b) => '${a['nome']}'.compareTo('${b['nome']}')));
});

/// Registros de uma entidade do sync para um pai, do mais novo ao mais antigo
/// por [campoData].
final registrosLocaisProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, ({String entity, String parentId, String campoData})>((ref, q) {
  ref.scopeToUser();
  return ref
      .watch(syncedRecordsProvider)
      .watch(q.entity, parentId: q.parentId)
      .map((l) => sortByDateDesc(l, field: q.campoData));
});

/// Resumo da água do galpão (faixa e última medição). Só online.
final resumoAguaProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, galpaoId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).resumoAgua(galpaoId);
});

final resumoPragasProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, galpaoId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).resumoPragas(galpaoId);
});

final linhaDoTempoProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, ({String loteId, String? tipo})>((ref, q) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).linhaDoTempo(q.loteId, tipo: q.tipo);
});

/// Mês no formato `AAAA-MM`.
final caixaListaProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, ({String granjaId, String mes})>((ref, q) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).caixa(q.granjaId, mes: q.mes);
});

final caixaResumoProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, ({String granjaId, String mes})>((ref, q) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).resumoCaixa(q.granjaId, q.mes);
});

final notasProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, granjaId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).notas(granjaId);
});

final resumoRomaneiosProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).resumoRomaneios(loteId);
});

final colaboradoresProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, granjaId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).colaboradores(granjaId);
});
