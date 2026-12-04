import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/local_store.dart';
import '../di/provider_cache.dart';
import '../network/api_response.dart';
import 'sync_state.dart';

/// Fachada do armazenamento offline para as features.
///
/// As telas leem e gravam SEMPRE no aparelho; o [SyncService] envia e recebe
/// em segundo plano. Os mapas seguem o formato do protocolo (as colunas do
/// servidor), então os `fromJson` das entidades funcionam sem mudança. Cada
/// mapa traz também `sync_status` (`synced`, `pending` ou `error`).
class SyncedRecords {
  final LocalStore store;
  final String? userId;
  final void Function() _onSaved;

  SyncedRecords({required this.store, required this.userId, void Function()? onSaved})
      : _onSaved = onSaved ?? (() {});

  String get _user {
    final u = userId;
    if (u == null) throw StateError('Sessão encerrada: entre de novo para registrar.');
    return u;
  }

  /// Novo UUID v4 para um registro criado no aparelho.
  String newId() => store.newId();

  static Map<String, dynamic> _withStatus(LocalRecordView r) => {...r.data, 'sync_status': r.syncStatus};

  /// Registros de uma entidade (opcionalmente de um pai).
  Future<List<Map<String, dynamic>>> list(String entity, {String? parentId}) async {
    final u = userId;
    if (u == null) return const [];
    return (await store.list(u, entity, parentId: parentId)).map(_withStatus).toList();
  }

  /// Observa os registros de uma entidade (opcionalmente de um pai).
  Stream<List<Map<String, dynamic>>> watch(String entity, {String? parentId}) {
    final u = userId;
    if (u == null) return Stream.value(const []);
    return store.watch(u, entity, parentId: parentId).map((rows) => rows.map(_withStatus).toList());
  }

  /// Um registro.
  Future<Map<String, dynamic>?> get(String entity, String id) async {
    final u = userId;
    if (u == null) return null;
    final r = await store.get(u, entity, id);
    return r == null ? null : _withStatus(r);
  }

  /// Grava no aparelho e enfileira o envio. Devolve o id do registro.
  Future<String> save({
    required String entity,
    required String id,
    required Map<String, dynamic> record,
    required Map<String, dynamic> payload,
  }) async {
    await store.saveLocal(
      user: _user,
      entity: entity,
      id: id,
      record: {...record, 'id': id}..remove('sync_status'),
      payload: payload,
    );
    _onSaved();
    return id;
  }

  /// Exclui no aparelho e enfileira o tombstone.
  Future<void> delete(String entity, String id) async {
    await store.deleteLocal(user: _user, entity: entity, id: id);
    _onSaved();
  }
}

/// [SyncedRecords] do usuário logado.
final syncedRecordsProvider = Provider<SyncedRecords>((ref) {
  return SyncedRecords(
    store: ref.watch(localStoreProvider),
    userId: ref.watch(currentUserIdProvider),
    onSaved: () => ref.read(syncProvider.notifier).requestSync(),
  );
});

/// Mensagem padrão de um registro salvo no aparelho, ex.:
/// `msgSalvoNoAparelho('Mortalidade salva')`. [UX-002]
String msgSalvoNoAparelho(String registroSalvo) =>
    '$registroSalvo no aparelho. O envio ao servidor é automático.';

/// Ordena registros do mais recente para o mais antigo por [field] (data de
/// negócio) e depois por `created_at`.
List<Map<String, dynamic>> sortByDateDesc(List<Map<String, dynamic>> rows, {String field = 'data'}) {
  String k(Map<String, dynamic> m, String f) => (m[f] ?? '').toString();
  return [...rows]..sort((a, b) {
      final c = k(b, field).compareTo(k(a, field));
      return c != 0 ? c : k(b, 'created_at').compareTo(k(a, 'created_at'));
    });
}

/// Instante atual em UTC no formato do protocolo.
String nowIsoUtc() => DateTime.now().toUtc().toIso8601String();

/// Paginação de uma lista local completa (sem "carregar mais").
PaginationMeta localPagination(int total) =>
    PaginationMeta(page: 1, pageSize: total == 0 ? 1 : total, total: total);
