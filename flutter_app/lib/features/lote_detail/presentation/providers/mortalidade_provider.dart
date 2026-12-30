import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/mortalidade.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_mortalidade.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';

// ── Estado ──────────────────────────────────────────────────────────────

class MortalidadeState {
  final List<Mortalidade> mortalidades;
  final bool isLoading;
  final bool isSaving;
  final PaginationMeta? pagination;
  final String? errorMessage;
  final String? successMessage;

  const MortalidadeState({
    this.mortalidades = const [],
    this.isLoading = false,
    this.isSaving = false,
    this.pagination,
    this.errorMessage,
    this.successMessage,
  });

  MortalidadeState copyWith({
    List<Mortalidade>? mortalidades,
    bool? isLoading,
    bool? isSaving,
    PaginationMeta? pagination,
    String? errorMessage,
    String? successMessage,
  }) {
    return MortalidadeState(
      mortalidades: mortalidades ?? this.mortalidades,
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

/// Mortalidades do lote, lidas do aparelho (offline-first, P2-B).
///
/// A lista vem do Drift e se atualiza sozinha quando o sync recebe dados;
/// [criar] grava no aparelho e enfileira o envio. [SYNC-001] [REQ-001]
class MortalidadeNotifier extends StateNotifier<MortalidadeState> {
  final SyncedRecords _repo;
  final String _loteId;
  final Future<void> Function()? _sync;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  MortalidadeNotifier({
    required SyncedRecords repo,
    required String loteId,
    Future<void> Function()? sync,
  })  : _repo = repo,
        _loteId = loteId,
        _sync = sync,
        super(const MortalidadeState()) {
    _sub = _repo.watch(SyncEntity.mortalidade, parentId: _loteId).listen(_apply, onError: (_) {});
  }

  void _apply(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final list = sortByDateDesc(rows).map(Mortalidade.fromJson).toList();
    state = state.copyWith(
      isLoading: false,
      mortalidades: list,
      pagination: localPagination(list.length),
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Lê as mortalidades do aparelho e pede um sync em segundo plano.
  Future<void> fetch() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      _apply(await _repo.list(SyncEntity.mortalidade, parentId: _loteId));
      final sync = _sync;
      if (sync != null) unawaited(sync());
    } catch (e) {
      debugPrint('[MortalidadeNotifier] Erro ao ler mortalidades: $e');
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: 'Erro ao carregar mortalidades.');
    }
  }

  /// A lista local já está completa.
  Future<void> loadMore() async {}

  /// Registra a mortalidade no aparelho (funciona sem rede).
  Future<bool> criar({
    required String data,
    required int quantidade,
    required String causa,
    String? tipoBaixa,
    String? observacao,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    try {
      final id = _repo.newId();
      final obs = (observacao != null && observacao.isNotEmpty) ? observacao : null;
      final payload = <String, dynamic>{
        'lote_id': _loteId,
        'data': data,
        'quantidade': quantidade,
        'causa': causa,
        'tipo_baixa': ?tipoBaixa,
        'observacao': ?obs,
      };
      await _repo.save(
        entity: SyncEntity.mortalidade,
        id: id,
        payload: payload,
        record: {...payload, 'id': id, 'created_at': nowIsoUtc()},
      );
      if (!mounted) return true;
      state = state.copyWith(isSaving: false, successMessage: msgSalvoNoAparelho('Mortalidade salva'));
      return true;
    } catch (e) {
      debugPrint('[MortalidadeNotifier] Erro ao salvar mortalidade: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar mortalidade. Tente novamente.');
      return false;
    }
  }

  /// Lançamento rápido do dia (D114): cada contador vira um registro do dia
  /// com a marca [kMarcaLancamentoRapido]. Relançar o mesmo dia edita esses
  /// registros (mesmo id), exclui os que zeraram e cria os que faltam.
  Future<bool> salvarLancamentoRapido({
    required String data,
    required Map<String, ContadorBaixa> contadores,
    List<CausaMortalidade>? causas,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    try {
      final existentes = <String, List<Mortalidade>>{};
      for (final row in await _repo.list(SyncEntity.mortalidade, parentId: _loteId)) {
        final m = Mortalidade.fromJson(row);
        if (m.data.length < 10 || m.data.substring(0, 10) != data || !ehLancamentoRapido(m)) continue;
        existentes.putIfAbsent(grupoDoRegistro(m, causas: causas), () => []).add(m);
      }
      var total = 0;
      for (final grupo in GrupoFicha.ordem) {
        final c = contadores[grupo] ?? ContadorBaixa(grupo: grupo);
        final antigos = existentes[grupo] ?? const <Mortalidade>[];
        // Um registro por contador: o primeiro antigo é editado; os demais saem.
        for (final extra in antigos.skip(1)) {
          await _repo.delete(SyncEntity.mortalidade, extra.id);
        }
        final antigo = antigos.isEmpty ? null : antigos.first;
        if (c.quantidade <= 0) {
          if (antigo != null) await _repo.delete(SyncEntity.mortalidade, antigo.id);
          continue;
        }
        total += c.quantidade;
        final payload = <String, dynamic>{
          'lote_id': _loteId,
          'data': data,
          'quantidade': c.quantidade,
          'causa': c.causaEfetiva,
          'tipo_baixa': GrupoFicha.tipoBaixa(grupo),
          'observacao': kMarcaLancamentoRapido,
        };
        final id = antigo?.id ?? _repo.newId();
        await _repo.save(
          entity: SyncEntity.mortalidade,
          id: id,
          payload: payload,
          record: {...payload, 'id': id, 'created_at': antigo?.createdAt ?? nowIsoUtc()},
        );
      }
      if (!mounted) return true;
      state = state.copyWith(
        isSaving: false,
        successMessage: msgSalvoNoAparelho(total == 0 ? 'Dia sem baixas salvo' : 'Lançamento do dia salvo'),
      );
      return true;
    } catch (e) {
      debugPrint('[MortalidadeNotifier] Erro no lançamento rápido: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar o lançamento do dia. Tente novamente.');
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

final mortalidadeProvider = StateNotifierProvider.autoDispose.family<MortalidadeNotifier,
    MortalidadeState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    return MortalidadeNotifier(
      repo: ref.watch(syncedRecordsProvider),
      loteId: loteId,
      sync: () async => ref.read(syncProvider.notifier).triggerSync(),
    );
  },
);
