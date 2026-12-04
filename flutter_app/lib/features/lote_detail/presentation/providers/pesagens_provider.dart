import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/pesagem.dart';

// ── Estado ──────────────────────────────────────────────────────────────

class PesagensState {
  final List<Pesagem> pesagens;
  final bool isLoading;
  final bool isSaving;
  final PaginationMeta? pagination;
  final String? errorMessage;
  final String? successMessage;

  const PesagensState({
    this.pesagens = const [],
    this.isLoading = false,
    this.isSaving = false,
    this.pagination,
    this.errorMessage,
    this.successMessage,
  });

  PesagensState copyWith({
    List<Pesagem>? pesagens,
    bool? isLoading,
    bool? isSaving,
    PaginationMeta? pagination,
    String? errorMessage,
    String? successMessage,
  }) {
    return PesagensState(
      pesagens: pesagens ?? this.pesagens,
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

/// Pesagens do lote, lidas do aparelho (offline-first, P2-B).
///
/// [criar] grava a pesagem completa no aparelho antes de responder `true`,
/// então a tela pode apagar o rascunho sem perder dado. [SYNC-001]
class PesagensNotifier extends StateNotifier<PesagensState> {
  final SyncedRecords _repo;
  final String _loteId;
  final Future<void> Function()? _sync;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  PesagensNotifier({
    required SyncedRecords repo,
    required String loteId,
    Future<void> Function()? sync,
  })  : _repo = repo,
        _loteId = loteId,
        _sync = sync,
        super(const PesagensState()) {
    _sub = _repo.watch(SyncEntity.pesagem, parentId: _loteId).listen(_apply, onError: (_) {});
  }

  void _apply(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final list = sortByDateDesc(rows).map(Pesagem.fromJson).toList();
    state = state.copyWith(
      isLoading: false,
      pesagens: list,
      pagination: localPagination(list.length),
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Lê as pesagens do aparelho e pede um sync em segundo plano.
  Future<void> fetch() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      _apply(await _repo.list(SyncEntity.pesagem, parentId: _loteId));
      final sync = _sync;
      if (sync != null) unawaited(sync());
    } catch (e) {
      debugPrint('[PesagensNotifier] Erro ao ler pesagens: $e');
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: 'Erro ao carregar pesagens.');
    }
  }

  /// A lista local já está completa.
  Future<void> loadMore() async {}

  /// Registra a pesagem no aparelho (funciona sem rede).
  ///
  /// [items]: amostras `{quantidade, peso}` (peso em gramas).
  Future<bool> criar({
    required String data,
    required List<Map<String, dynamic>> items,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    try {
      final id = _repo.newId();
      final amostras = [
        for (final it in items)
          {
            'quantidade': (it['quantidade'] as num).toInt(),
            'peso': (it['peso'] as num).toDouble(),
          }
      ];
      final qtd = amostras.fold<int>(0, (s, it) => s + (it['quantidade'] as int));
      final peso = amostras.fold<double>(0, (s, it) => s + (it['peso'] as double));
      if (qtd <= 0) throw ArgumentError('pesagem sem aves');
      final payload = <String, dynamic>{'lote_id': _loteId, 'data': data, 'items': amostras};
      await _repo.save(
        entity: SyncEntity.pesagem,
        id: id,
        payload: payload,
        record: {
          'id': id,
          'lote_id': _loteId,
          'data': data,
          'quantidade_total': qtd,
          'peso_total': peso,
          'peso_medio': peso / qtd,
          'items': [
            for (final it in amostras)
              {
                'id': _repo.newId(),
                'quantidade': it['quantidade'],
                'peso': it['peso'],
                'peso_medio': (it['peso'] as double) / (it['quantidade'] as int),
              }
          ],
          'created_at': nowIsoUtc(),
        },
      );
      if (!mounted) return true;
      state = state.copyWith(isSaving: false, successMessage: msgSalvoNoAparelho('Pesagem salva'));
      return true;
    } catch (e) {
      debugPrint('[PesagensNotifier] Erro ao salvar pesagem: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar pesagem. Tente novamente.');
      return false;
    }
  }

  /// Limpa mensagens de sucesso/erro.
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

final pesagensProvider = StateNotifierProvider.autoDispose.family<PesagensNotifier,
    PesagensState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    return PesagensNotifier(
      repo: ref.watch(syncedRecordsProvider),
      loteId: loteId,
      sync: () async => ref.read(syncProvider.notifier).triggerSync(),
    );
  },
);
