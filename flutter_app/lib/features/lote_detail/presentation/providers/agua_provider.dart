import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/agua.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';

// ── Estado ──────────────────────────────────────────────────────────────

class AguaState {
  final List<ConsumoAgua> consumos;
  final bool isLoading;
  final bool isSaving;
  final PaginationMeta? pagination;
  final String? errorMessage;
  final String? successMessage;

  const AguaState({
    this.consumos = const [],
    this.isLoading = false,
    this.isSaving = false,
    this.pagination,
    this.errorMessage,
    this.successMessage,
  });

  AguaState copyWith({
    List<ConsumoAgua>? consumos,
    bool? isLoading,
    bool? isSaving,
    PaginationMeta? pagination,
    String? errorMessage,
    String? successMessage,
  }) {
    return AguaState(
      consumos: consumos ?? this.consumos,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      pagination: pagination ?? this.pagination,
      errorMessage: errorMessage,
      successMessage: successMessage,
    );
  }

  bool get hasMore {
    if (pagination == null) return true;
    return pagination!.page < pagination!.totalPages;
  }
}

// ── Notifier ────────────────────────────────────────────────────────────

/// Consumo de água do lote, lido do aparelho (offline-first, P2-B).
class AguaNotifier extends StateNotifier<AguaState> {
  final SyncedRecords _repo;
  final String _loteId;
  final Future<void> Function()? _sync;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  AguaNotifier({
    required SyncedRecords repo,
    required String loteId,
    Future<void> Function()? sync,
  })  : _repo = repo,
        _loteId = loteId,
        _sync = sync,
        super(const AguaState()) {
    _sub = _repo.watch(SyncEntity.consumoAgua, parentId: _loteId).listen(_apply, onError: (_) {});
  }

  void _apply(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final list = sortByDateDesc(rows).map(ConsumoAgua.fromJson).toList();
    state = state.copyWith(
      isLoading: false,
      consumos: list,
      pagination: localPagination(list.length),
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Lê os consumos do aparelho e pede um sync em segundo plano.
  Future<void> fetch() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      _apply(await _repo.list(SyncEntity.consumoAgua, parentId: _loteId));
      final sync = _sync;
      if (sync != null) unawaited(sync());
    } catch (e) {
      debugPrint('[AguaNotifier] Erro ao ler consumos de agua: $e');
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: 'Erro ao carregar consumo de água.');
    }
  }

  /// A lista local já está completa.
  Future<void> loadMore() async {}

  /// Registra o consumo de água no aparelho (funciona sem rede): em litros
  /// ([quantidadeLitros]) ou pela leitura do hidrômetro ([leituraM3] e
  /// [lidoEm], D118). Na leitura, o consumo local é derivado da leitura
  /// anterior do aparelho só para exibir; o servidor recalcula e devolve.
  Future<bool> criar({
    required String data,
    double? quantidadeLitros,
    double? leituraM3,
    DateTime? lidoEm,
    bool trocaHidrometro = false,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    try {
      final id = _repo.newId();
      final Map<String, dynamic> payload;
      double? derivado;
      if (leituraM3 != null) {
        final quando = (lidoEm ?? DateTime.now()).toUtc();
        payload = {
          'lote_id': _loteId,
          'data': data,
          'leitura_hidrometro_m3': leituraM3,
          'lido_em': quando.toIso8601String(),
          if (trocaHidrometro) 'troca_hidrometro': true,
        };
        final anteriores = await _repo.list(SyncEntity.consumoAgua, parentId: _loteId);
        derivado = consumoDerivadoLitros(leituraAnterior(anteriores, quando), leituraM3, troca: trocaHidrometro);
      } else {
        payload = {'lote_id': _loteId, 'data': data, 'quantidade_litros': quantidadeLitros};
      }
      await _repo.save(
        entity: SyncEntity.consumoAgua,
        id: id,
        payload: payload,
        record: {
          ...payload,
          if (leituraM3 != null) 'quantidade_litros': derivado,
          'id': id,
          'created_at': nowIsoUtc(),
        },
      );
      if (!mounted) return true;
      state = state.copyWith(isSaving: false, successMessage: msgSalvoNoAparelho('Consumo de água salvo'));
      return true;
    } catch (e) {
      debugPrint('[AguaNotifier] Erro ao salvar consumo de agua: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar consumo de água. Tente novamente.');
      return false;
    }
  }

  void clearMessages() {
    state = state.copyWith(errorMessage: null, successMessage: null);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

// ── Provider ────────────────────────────────────────────────────────────

final aguaProvider =
    StateNotifierProvider.autoDispose.family<AguaNotifier, AguaState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    return AguaNotifier(
      repo: ref.watch(syncedRecordsProvider),
      loteId: loteId,
      sync: () async => ref.read(syncProvider.notifier).triggerSync(),
    );
  },
);
