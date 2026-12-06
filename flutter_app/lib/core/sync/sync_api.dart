import 'dart:convert';

import '../database/app_database.dart';
import '../network/api_client.dart';

/// Resultado de uma operação no push (contrato em `docs/sync.md`).
class SyncOpResult {
  final String opId;
  final String entity;
  final String id;

  /// `applied`, `duplicate`, `rejected`, `blocked` ou `error`.
  final String status;
  final bool conflict;
  final Map<String, dynamic>? record;
  final String? errorCode;
  final String? errorMessage;

  const SyncOpResult({
    required this.opId,
    required this.entity,
    required this.id,
    required this.status,
    this.conflict = false,
    this.record,
    this.errorCode,
    this.errorMessage,
  });

  bool get isDone => status == 'applied' || status == 'duplicate';

  /// Escrita bloqueada pela assinatura (inadimplência): a operação fica
  /// guardada no aparelho até a regularização (nunca descartada).
  bool get isBlocked => status == 'blocked' || errorCode == 'ESCRITA_BLOQUEADA';

  factory SyncOpResult.fromJson(Map<String, dynamic> j) {
    final err = j['error'] as Map<String, dynamic>?;
    return SyncOpResult(
      opId: j['op_id'] as String,
      entity: j['entity'] as String? ?? '',
      id: j['id'] as String? ?? '',
      status: j['status'] as String,
      conflict: j['conflict'] as bool? ?? false,
      record: (j['record'] as Map?)?.cast<String, dynamic>(),
      errorCode: err?['code'] as String?,
      errorMessage: err?['message'] as String?,
    );
  }
}

/// Uma mudança do pull.
class SyncChange {
  final String entity;
  final String id;
  final bool deleted;
  final Map<String, dynamic>? record;

  const SyncChange({required this.entity, required this.id, required this.deleted, this.record});

  factory SyncChange.fromJson(Map<String, dynamic> j) => SyncChange(
        entity: j['entity'] as String,
        id: j['id'] as String,
        deleted: j['deleted'] as bool? ?? false,
        record: (j['record'] as Map?)?.cast<String, dynamic>(),
      );
}

/// Uma página do pull.
class SyncPullPage {
  final List<SyncChange> changes;
  final String cursor;
  final bool hasMore;
  final List<String> granjas;

  const SyncPullPage({
    required this.changes,
    required this.cursor,
    required this.hasMore,
    this.granjas = const [],
  });

  factory SyncPullPage.fromJson(Map<String, dynamic> j) => SyncPullPage(
        changes: ((j['changes'] as List?) ?? const [])
            .map((e) => SyncChange.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        cursor: j['cursor'] as String? ?? '',
        hasMore: j['has_more'] as bool? ?? false,
        granjas: ((j['granjas'] as List?) ?? const []).cast<String>(),
      );
}

/// Transporte do sync (troca por um fake nos testes).
abstract class SyncApi {
  /// POST /sync/push. Lança [NetworkException], [ServerException] ou
  /// [AuthException] quando o envio inteiro falha.
  Future<List<SyncOpResult>> push(String deviceId, List<OutboxOp> ops);

  /// GET /sync/pull.
  Future<SyncPullPage> pull(String? cursor, {int limit = 500});
}

/// Converte uma operação da fila no JSON do protocolo.
Map<String, dynamic> outboxOpToJson(OutboxOp op) => {
      'op_id': op.opId,
      'entity': op.entity,
      'action': op.action,
      'id': op.entityId,
      if (op.baseVersion != null) 'base_version': op.baseVersion,
      'client_ts': op.createdAt.toUtc().toIso8601String(),
      if (op.payloadJson != null) 'payload': jsonDecode(op.payloadJson!),
    };

/// [SyncApi] sobre o [ApiClient] (JWT, refresh e erros padronizados).
class HttpSyncApi implements SyncApi {
  final ApiClient _api;

  HttpSyncApi(this._api);

  @override
  Future<List<SyncOpResult>> push(String deviceId, List<OutboxOp> ops) async {
    final res = await _api.apiPost<List<SyncOpResult>>(
      '/sync/push',
      data: {'device_id': deviceId, 'ops': ops.map(outboxOpToJson).toList()},
      fromJson: (json) => (((json as Map)['results'] as List?) ?? const [])
          .map((e) => SyncOpResult.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
    );
    return res.data;
  }

  @override
  Future<SyncPullPage> pull(String? cursor, {int limit = 500}) async {
    final res = await _api.apiGet<SyncPullPage>(
      '/sync/pull',
      queryParams: {if (cursor != null && cursor.isNotEmpty) 'cursor': cursor, 'limit': limit},
      fromJson: (json) => SyncPullPage.fromJson((json as Map).cast<String, dynamic>()),
    );
    return res.data;
  }
}
