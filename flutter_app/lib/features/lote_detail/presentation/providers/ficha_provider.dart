import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';

/// Retirada de aves vivas para consumo próprio (D113): reduz as aves vivas
/// sem contar como mortalidade nem entrar na viabilidade. Offline-first,
/// entidade de sync `retirada_aves`.
class RetiradaAves {
  final String id;
  final String data;
  final int quantidade;
  final String motivo;
  final String? observacao;
  final String? syncStatus;

  const RetiradaAves({
    required this.id,
    required this.data,
    required this.quantidade,
    this.motivo = 'consumo_proprio',
    this.observacao,
    this.syncStatus,
  });

  factory RetiradaAves.fromJson(Map<String, dynamic> j) => RetiradaAves(
        id: j['id'] as String,
        data: (j['data'] as String? ?? '').length >= 10 ? (j['data'] as String).substring(0, 10) : j['data'] as String? ?? '',
        quantidade: (j['quantidade'] as num?)?.toInt() ?? 0,
        motivo: j['motivo'] as String? ?? 'consumo_proprio',
        observacao: j['observacao'] as String?,
        syncStatus: j['sync_status'] as String?,
      );
}

/// Retiradas do lote, do aparelho (atualiza sozinho com o sync).
final retiradasAvesProvider = StreamProvider.autoDispose.family<List<RetiradaAves>, String>((ref, loteId) {
  final repo = ref.watch(syncedRecordsProvider);
  return repo
      .watch(SyncEntity.retiradaAves, parentId: loteId)
      .map((rows) => sortByDateDesc(rows).map(RetiradaAves.fromJson).toList());
});

/// Grava e exclui retiradas no aparelho (fila de envio).
class RetiradasRepo {
  final SyncedRecords _repo;

  RetiradasRepo(this._repo);

  Future<String> registrar({
    required String loteId,
    required String data,
    required int quantidade,
    String motivo = 'consumo_proprio',
    String? observacao,
  }) {
    final id = _repo.newId();
    final obs = (observacao ?? '').trim();
    final payload = <String, dynamic>{
      'lote_id': loteId,
      'data': data,
      'quantidade': quantidade,
      'motivo': motivo,
      if (obs.isNotEmpty) 'observacao': obs,
    };
    return _repo.save(
      entity: SyncEntity.retiradaAves,
      id: id,
      payload: payload,
      record: {...payload, 'id': id, 'created_at': nowIsoUtc()},
    );
  }

  Future<void> excluir(String id) => _repo.delete(SyncEntity.retiradaAves, id);
}

final retiradasRepoProvider = Provider<RetiradasRepo>((ref) => RetiradasRepo(ref.watch(syncedRecordsProvider)));
