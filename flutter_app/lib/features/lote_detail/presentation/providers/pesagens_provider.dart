import 'dart:async';
import 'dart:math' as math;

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
  /// [items]: amostras `{quantidade, peso_g}`, com o peso TOTAL da amostra em
  /// gramas inteiros (D24, DOM-018). Se todas as amostras têm 1 ave (e há 2
  /// ou mais), a pesagem é ave a ave e vai como `pesos_g`, com CV e
  /// uniformidade; senão vai em grupo (`items`). O servidor recalcula tudo
  /// (MontarPesagem) e o pull substitui a prévia local.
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
            'peso_g': (it['peso_g'] as num).round(),
          }
      ];
      final qtd = amostras.fold<int>(0, (s, it) => s + (it['quantidade'] as int));
      final peso = amostras.fold<int>(0, (s, it) => s + (it['peso_g'] as int));
      if (qtd <= 0 || peso <= 0) throw ArgumentError('pesagem sem aves');
      final aveAAve = amostras.length >= 2 && amostras.every((it) => it['quantidade'] == 1);
      final payload = <String, dynamic>{
        'lote_id': _loteId,
        'data': data,
        if (aveAAve) ...{
          'metodo': 'ave_a_ave',
          'pesos_g': [for (final it in amostras) it['peso_g']],
        } else ...{
          'metodo': 'grupo',
          'items': amostras,
        },
      };
      final est = aveAAve
          ? estatisticaPesagem([for (final it in amostras) (it['peso_g'] as int).toDouble()])
          : null;
      await _repo.save(
        entity: SyncEntity.pesagem,
        id: id,
        payload: payload,
        record: {
          'id': id,
          'lote_id': _loteId,
          'data': data,
          'quantidade_total': qtd,
          'peso_total_g': peso,
          'peso_medio_g': _round(peso / qtd, 2),
          'metodo': aveAAve ? 'ave_a_ave' : 'grupo',
          if (est != null) 'cv_pct': est.cvPct,
          if (est != null) 'uniformidade_pct': est.uniformidadePct,
          'items': [
            for (final it in amostras)
              {
                'id': _repo.newId(),
                'quantidade': it['quantidade'],
                'peso_g': it['peso_g'],
                'peso_medio_g': _round((it['peso_g'] as int) / (it['quantidade'] as int), 2),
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

// ── Estatística da pesagem ave a ave (D24) ──────────────────────────────

double _round(double v, int casas) {
  final f = math.pow(10, casas);
  return (v * f).round() / f;
}

/// CV (%) e uniformidade (% das aves em ±10% da média) da pesagem ave a ave,
/// com a mesma fórmula do backend (`EstatisticaPesagem`): desvio padrão
/// amostral (n − 1), CV com 2 casas e uniformidade com 1. Serve de prévia
/// offline; o valor oficial vem do servidor no pull.
({double? cvPct, double? uniformidadePct}) estatisticaPesagem(List<double> pesosG) {
  final n = pesosG.length;
  if (n < 2) return (cvPct: null, uniformidadePct: null);
  final media = pesosG.reduce((a, b) => a + b) / n;
  if (media <= 0) return (cvPct: null, uniformidadePct: null);
  var q = 0.0;
  var dentro = 0;
  for (final p in pesosG) {
    q += (p - media) * (p - media);
    if (p >= media * 0.9 && p <= media * 1.1) dentro++;
  }
  final dp = math.sqrt(q / (n - 1));
  return (cvPct: _round(dp / media * 100, 2), uniformidadePct: _round(dentro / n * 100, 1));
}
