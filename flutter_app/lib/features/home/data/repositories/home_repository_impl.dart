import 'dart:async';

import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/home/data/lote_local.dart';
import 'package:egranja_flutter/features/home/data/models/galpao_model.dart';
import 'package:egranja_flutter/features/home/data/models/lote_model.dart';
import 'package:egranja_flutter/features/home/data/models/novo_lote_payload.dart';
import 'package:egranja_flutter/features/home/domain/entities/galpao.dart';
import 'package:egranja_flutter/features/home/domain/entities/lote.dart';
import 'package:egranja_flutter/features/home/domain/repositories/home_repository.dart';

/// [HomeRepository] offline-first (P2-B): lotes e galpões vêm do aparelho
/// (preenchido pelo pull) e o lote novo é criado no aparelho, com UUID
/// definitivo, recebendo registros antes mesmo do envio. [SYNC-007]
class HomeRepositoryImpl implements HomeRepository {
  final SyncedRecords _repo;

  /// Ciclo de sync, usado quando o aparelho ainda está vazio (1º acesso).
  final Future<void> Function()? _sync;

  HomeRepositoryImpl({
    required SyncedRecords repo,
    Future<void> Function()? sync,
    this.esperaSync = const Duration(seconds: 3),
  })  : _repo = repo,
        _sync = sync;

  /// Quanto a 1ª carga (aparelho vazio) espera pelo ciclo de sync antes de
  /// devolver o que já houver. O ciclo segue em segundo plano e a Home se
  /// atualiza por [changes] quando os dados chegam: ninguém fica olhando só
  /// o esqueleto.
  final Duration esperaSync;

  Future<List<Map<String, dynamic>>> _listOrSync(String entity) async {
    var rows = await _repo.list(entity);
    final sync = _sync;
    if (rows.isEmpty && sync != null) {
      await sync().timeout(esperaSync, onTimeout: () {});
      rows = await _repo.list(entity);
    }
    return rows;
  }

  @override
  Future<(List<Lote>, PaginationMeta?)> fetchLotesAtivos({int page = 1}) async {
    final rows = (await _listOrSync(SyncEntity.lote))
        .where((l) => (l['status'] ?? 'ativo') == 'ativo')
        .toList()
      ..sort((a, b) => (b['data_alojamento'] ?? '').toString().compareTo((a['data_alojamento'] ?? '').toString()));
    final lotes = <Lote>[
      for (final r in rows) LoteModel.fromJson(await enrichLoteLocal(_repo, r)),
    ];
    return (lotes, localPagination(lotes.length));
  }

  @override
  Future<Lote> criarLote(NovoLotePayload payload) async {
    final id = _repo.newId();
    final body = payload.toJson();
    final agora = nowIsoUtc();
    await _repo.save(
      entity: SyncEntity.lote,
      id: id,
      payload: body,
      record: {...body, 'id': id, 'status': 'ativo', 'created_at': agora, 'updated_at': agora},
    );
    final rec = await _repo.get(SyncEntity.lote, id);
    return LoteModel.fromJson(await enrichLoteLocal(_repo, rec ?? {...body, 'id': id, 'status': 'ativo'}));
  }

  @override
  Future<List<Galpao>> fetchGalpaos() async {
    final rows = await _listOrSync(SyncEntity.galpao);
    final galpoes = rows.map(GalpaoModel.fromJson).toList()
      ..sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));
    return galpoes;
  }

  /// Mudanças locais de lotes e registros (a Home se atualiza sozinha).
  /// Agrupa as rajadas do pull em um aviso a cada [debounce].
  Stream<void> changes({Duration debounce = const Duration(milliseconds: 400)}) {
    final ctrl = StreamController<void>.broadcast();
    final subs = <StreamSubscription<dynamic>>[];
    Timer? timer;
    void notify() {
      timer?.cancel();
      timer = Timer(debounce, () {
        if (!ctrl.isClosed) ctrl.add(null);
      });
    }

    ctrl.onListen = () {
      for (final e in [SyncEntity.lote, SyncEntity.mortalidade, SyncEntity.pesagem, SyncEntity.galpao]) {
        subs.add(_repo.watch(e).skip(1).listen((_) => notify()));
      }
    };
    ctrl.onCancel = () async {
      timer?.cancel();
      for (final s in subs) {
        await s.cancel();
      }
      subs.clear();
    };
    return ctrl.stream;
  }
}
