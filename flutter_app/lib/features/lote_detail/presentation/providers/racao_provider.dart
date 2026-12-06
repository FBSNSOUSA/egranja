import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/racao.dart';

// ── Estado ──────────────────────────────────────────────────────────────

class RacaoState {
  final List<RecebimentoRacao> recebimentos;
  final List<ConsumoRacao> consumos;
  final bool isLoading;
  final bool isSaving;
  final PaginationMeta? paginationRecebimentos;
  final PaginationMeta? paginationConsumos;
  final String? errorMessage;
  final String? successMessage;

  const RacaoState({
    this.recebimentos = const [],
    this.consumos = const [],
    this.isLoading = false,
    this.isSaving = false,
    this.paginationRecebimentos,
    this.paginationConsumos,
    this.errorMessage,
    this.successMessage,
  });

  RacaoState copyWith({
    List<RecebimentoRacao>? recebimentos,
    List<ConsumoRacao>? consumos,
    bool? isLoading,
    bool? isSaving,
    PaginationMeta? paginationRecebimentos,
    PaginationMeta? paginationConsumos,
    String? errorMessage,
    String? successMessage,
  }) {
    return RacaoState(
      recebimentos: recebimentos ?? this.recebimentos,
      consumos: consumos ?? this.consumos,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      paginationRecebimentos:
          paginationRecebimentos ?? this.paginationRecebimentos,
      paginationConsumos: paginationConsumos ?? this.paginationConsumos,
      errorMessage: errorMessage,
      successMessage: successMessage,
    );
  }
}

// ── Notifier ────────────────────────────────────────────────────────────

/// Recebimentos e consumo de ração do lote, lidos do aparelho
/// (offline-first, P2-B).
class RacaoNotifier extends StateNotifier<RacaoState> {
  final SyncedRecords _repo;
  final String _loteId;
  final Future<void> Function()? _sync;
  final List<StreamSubscription<List<Map<String, dynamic>>>> _subs = [];

  RacaoNotifier({
    required SyncedRecords repo,
    required String loteId,
    Future<void> Function()? sync,
  })  : _repo = repo,
        _loteId = loteId,
        _sync = sync,
        super(const RacaoState()) {
    _subs.add(_repo
        .watch(SyncEntity.recebimentoRacao, parentId: _loteId)
        .listen(_applyRecebimentos, onError: (_) {}));
    _subs.add(_repo
        .watch(SyncEntity.consumoRacao, parentId: _loteId)
        .listen(_applyConsumos, onError: (_) {}));
  }

  void _applyRecebimentos(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final list = sortByDateDesc(rows, field: 'data_recebimento').map(RecebimentoRacao.fromJson).toList();
    state = state.copyWith(
      isLoading: false,
      recebimentos: list,
      paginationRecebimentos: localPagination(list.length),
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  void _applyConsumos(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final list = sortByDateDesc(rows).map(ConsumoRacao.fromJson).toList();
    state = state.copyWith(
      isLoading: false,
      consumos: list,
      paginationConsumos: localPagination(list.length),
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Lê recebimentos e consumos do aparelho e pede um sync em segundo plano.
  Future<void> fetch() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      _applyRecebimentos(await _repo.list(SyncEntity.recebimentoRacao, parentId: _loteId));
      _applyConsumos(await _repo.list(SyncEntity.consumoRacao, parentId: _loteId));
      final sync = _sync;
      if (sync != null) unawaited(sync());
    } catch (e) {
      debugPrint('[RacaoNotifier] Erro ao ler racao: $e');
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: 'Erro ao carregar dados de ração.');
    }
  }

  /// Registra um recebimento de ração no aparelho (funciona sem rede).
  Future<bool> criarRecebimento({
    required String dataRecebimento,
    required double quantidadeKg,
    required String tipoRacao,
    String? fornecedor,
    String? loteRacao,
    required String origem,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    try {
      final id = _repo.newId();
      final forn = (fornecedor != null && fornecedor.isNotEmpty) ? fornecedor : null;
      final lr = (loteRacao != null && loteRacao.isNotEmpty) ? loteRacao : null;
      final payload = <String, dynamic>{
        'lote_id': _loteId,
        'data_recebimento': dataRecebimento,
        'quantidade_kg': quantidadeKg,
        'tipo_racao_nome': tipoRacao,
        'fornecedor': ?forn,
        'lote_racao': ?lr,
        'origem': origem,
      };
      await _repo.save(
        entity: SyncEntity.recebimentoRacao,
        id: id,
        payload: payload,
        record: {...payload, 'id': id, 'created_at': nowIsoUtc()},
      );
      if (!mounted) return true;
      state = state.copyWith(isSaving: false, successMessage: msgSalvoNoAparelho('Recebimento salvo'));
      return true;
    } catch (e) {
      debugPrint('[RacaoNotifier] Erro ao salvar recebimento: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar recebimento. Tente novamente.');
      return false;
    }
  }

  /// Registra um consumo de ração no aparelho (funciona sem rede).
  Future<bool> criarConsumo({
    required String data,
    required double quantidadeKg,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    try {
      final id = _repo.newId();
      final payload = <String, dynamic>{'lote_id': _loteId, 'data': data, 'quantidade_kg': quantidadeKg};
      await _repo.save(
        entity: SyncEntity.consumoRacao,
        id: id,
        payload: payload,
        record: {...payload, 'id': id, 'created_at': nowIsoUtc()},
      );
      if (!mounted) return true;
      state = state.copyWith(isSaving: false, successMessage: msgSalvoNoAparelho('Consumo salvo'));
      return true;
    } catch (e) {
      debugPrint('[RacaoNotifier] Erro ao salvar consumo: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar consumo. Tente novamente.');
      return false;
    }
  }

  void clearMessages() {
    state = state.copyWith(errorMessage: null, successMessage: null);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

// ── Provider ────────────────────────────────────────────────────────────

final racaoProvider =
    StateNotifierProvider.autoDispose.family<RacaoNotifier, RacaoState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    return RacaoNotifier(
      repo: ref.watch(syncedRecordsProvider),
      loteId: loteId,
      sync: () async => ref.read(syncProvider.notifier).triggerSync(),
    );
  },
);
