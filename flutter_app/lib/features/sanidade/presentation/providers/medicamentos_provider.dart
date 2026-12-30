import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/medicamento.dart';

// ── Estado ──────────────────────────────────────────────────────────────

class MedicamentosState {
  final List<Medicamento> medicamentos;
  final bool isLoading;
  final bool isSaving;
  final String? errorMessage;
  final String? successMessage;

  const MedicamentosState({
    this.medicamentos = const [],
    this.isLoading = false,
    this.isSaving = false,
    this.errorMessage,
    this.successMessage,
  });

  MedicamentosState copyWith({
    List<Medicamento>? medicamentos,
    bool? isLoading,
    bool? isSaving,
    String? errorMessage,
    String? successMessage,
  }) {
    return MedicamentosState(
      medicamentos: medicamentos ?? this.medicamentos,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: errorMessage,
      successMessage: successMessage,
    );
  }

  /// A lista vem toda do aparelho.
  bool get hasMore => false;
}

// ── Notifier ────────────────────────────────────────────────────────────

/// Medicamentos do lote, offline-first (D121): lê os registros do aparelho
/// (entidade `medicamento`) e grava na fila de envio. O operador também
/// registra (ação Registro no servidor).
class MedicamentosNotifier extends StateNotifier<MedicamentosState> {
  final SyncedRecords _repo;
  final String _loteId;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  MedicamentosNotifier({required SyncedRecords repo, required String loteId})
      : _repo = repo,
        _loteId = loteId,
        super(const MedicamentosState(isLoading: true)) {
    _sub = _repo.watch(SyncEntity.medicamento, parentId: _loteId).listen(_aplicar, onError: (Object e) {
      debugPrint('[MedicamentosNotifier] Erro ao ler medicamentos: $e');
      if (mounted) state = state.copyWith(isLoading: false, errorMessage: 'Erro ao carregar medicamentos.');
    });
  }

  void _aplicar(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final lista = sortByDateDesc(rows, field: 'data_inicio').map(Medicamento.fromJson).toList();
    state = state.copyWith(isLoading: false, medicamentos: lista);
  }

  /// Relê do aparelho (o stream já atualiza sozinho).
  Future<void> fetch() async {
    _aplicar(await _repo.list(SyncEntity.medicamento, parentId: _loteId));
  }

  Future<void> loadMore() async {}

  /// Registra o medicamento no aparelho (funciona sem rede).
  Future<bool> criar({
    required String medicamento,
    required String dataInicio,
    String? dataFim,
    String? dosagem,
    String? via,
    int? periodoCarenciaDias,
    String? responsavel,
    String? observacao,
    double? quantidade,
    String? unidade,
    String? partida,
    String? validade,
    String? veterinarioNome,
    String? veterinarioCrmv,
    String? prescricao,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    String? t(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
    try {
      final id = _repo.newId();
      final m = Medicamento(
        id: id,
        loteId: _loteId,
        dataInicio: dataInicio,
        dataFim: t(dataFim),
        medicamento: medicamento.trim(),
        dosagem: t(dosagem),
        via: t(via),
        periodoCarenciaDias: periodoCarenciaDias,
        responsavel: t(responsavel),
        observacao: t(observacao),
        quantidade: quantidade,
        unidade: quantidade == null ? null : t(unidade),
        partida: t(partida),
        validade: t(validade),
        veterinarioNome: t(veterinarioNome),
        veterinarioCrmv: t(veterinarioCrmv),
        prescricao: t(prescricao),
      );
      await _repo.save(
        entity: SyncEntity.medicamento,
        id: id,
        payload: m.toPayload(),
        record: {...m.toPayload(), 'id': id, 'created_at': nowIsoUtc()},
      );
      if (!mounted) return true;
      state = state.copyWith(isSaving: false, successMessage: msgSalvoNoAparelho('Medicamento salvo'));
      return true;
    } catch (e) {
      debugPrint('[MedicamentosNotifier] Erro ao salvar medicamento: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar medicamento. Tente novamente.');
      return false;
    }
  }

  /// Exclui no aparelho (tombstone na fila; sai da carência).
  Future<void> excluir(String id) => _repo.delete(SyncEntity.medicamento, id);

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

final medicamentosProvider =
    StateNotifierProvider.autoDispose.family<MedicamentosNotifier, MedicamentosState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    return MedicamentosNotifier(repo: ref.watch(syncedRecordsProvider), loteId: loteId);
  },
);
