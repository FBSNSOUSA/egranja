import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';

import '../../helpers/offline_test_helpers.dart';

/// Repositório offline (Drift real em memória): registro + fila na mesma
/// transação, edição sem duplicar operação, exclusão, versão do servidor,
/// tombstone, troca de id e isolamento por usuário. [SYNC-001] [SYNC-011]
void main() {
  late AppDatabase db;
  late LocalStore store;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
  });
  tearDown(() => db.close());

  Map<String, dynamic> mort(String id, int qtd, {String lote = 'L1'}) =>
      {'id': id, 'lote_id': lote, 'data': '2026-11-20', 'quantidade': qtd};

  Future<void> save(String id, int qtd, {String user = 'u1'}) => store.saveLocal(
        user: user,
        entity: 'mortalidade',
        id: id,
        record: mort(id, qtd),
        payload: {'lote_id': 'L1', 'data': '2026-11-20', 'quantidade': qtd},
      );

  test('salvar grava o registro pendente e a operacao juntos', () async {
    await save('m1', 3);

    final rec = await store.get('u1', 'mortalidade', 'm1');
    expect(rec!.syncStatus, LocalSyncStatus.pending);
    expect(rec.parentId, 'L1');
    expect(rec.data['quantidade'], 3);

    final ops = await store.outbox('u1');
    expect(ops, hasLength(1));
    expect(ops.single.action, 'upsert');
    expect(ops.single.entityId, 'm1');
    expect(ops.single.parentId, 'L1');
    expect(ops.single.baseVersion, isNull);
    expect(jsonDecode(ops.single.payloadJson!)['quantidade'], 3);
    expect(await store.counts('u1'), const OutboxCounts(pending: 1));
  });

  test('edicao antes do envio substitui a operacao (mesmo op_id)', () async {
    await save('m1', 3);
    final opId = (await store.outbox('u1')).single.opId;
    await save('m1', 5);

    final ops = await store.outbox('u1');
    expect(ops, hasLength(1));
    expect(ops.single.opId, opId);
    expect(jsonDecode(ops.single.payloadJson!)['quantidade'], 5);
  });

  test('edicao depois de uma tentativa de envio gera operacao nova', () async {
    await save('m1', 3);
    await store.markAttempted((await store.outbox('u1')).map((o) => o.seq));
    await save('m1', 5);

    final ops = await store.outbox('u1');
    expect(ops, hasLength(2), reason: 'o servidor pode ja ter aplicado o 1o op_id');
    expect(ops.map((o) => o.opId).toSet(), hasLength(2));
  });

  test('versao do servidor vira base_version da proxima edicao', () async {
    await save('m1', 3);
    await store.completeOp((await store.outbox('u1')).single.opId);
    await store.applyServerRecord('u1', 'mortalidade', {...mort('m1', 3), 'updated_at': '2026-11-20T10:00:00.123456+00:00'});

    final rec = await store.get('u1', 'mortalidade', 'm1');
    expect(rec!.syncStatus, LocalSyncStatus.synced);
    expect(rec.serverVersion, '2026-11-20T10:00:00.123456+00:00');

    await save('m1', 4);
    expect((await store.outbox('u1')).single.baseVersion, '2026-11-20T10:00:00.123456+00:00');
  });

  test('dado do servidor nao sobrescreve edicao local pendente', () async {
    await save('m1', 9);
    await store.applyServerRecord('u1', 'mortalidade', {...mort('m1', 1), 'updated_at': 'v2'});
    final rec = await store.get('u1', 'mortalidade', 'm1');
    expect(rec!.data['quantidade'], 9);
    expect(rec.isPending, isTrue);
    expect(rec.serverVersion, 'v2');
  });

  test('excluir registro nunca enviado some do aparelho e da fila', () async {
    await save('m1', 3);
    await store.deleteLocal(user: 'u1', entity: 'mortalidade', id: 'm1');
    expect(await store.get('u1', 'mortalidade', 'm1'), isNull);
    expect(await store.outbox('u1'), isEmpty);
  });

  test('excluir registro sincronizado enfileira o tombstone', () async {
    await store.applyServerRecord('u1', 'mortalidade', {...mort('m1', 3), 'updated_at': 'v1'});
    await store.deleteLocal(user: 'u1', entity: 'mortalidade', id: 'm1');
    final ops = await store.outbox('u1');
    expect(ops.single.action, 'delete');
    expect(ops.single.baseVersion, 'v1');
    expect(await store.list('u1', 'mortalidade', parentId: 'L1'), isEmpty);
  });

  test('tombstone do servidor apaga o registro e as operacoes dele', () async {
    await save('m1', 3);
    await store.applyTombstone('u1', 'mortalidade', 'm1');
    expect(await store.get('u1', 'mortalidade', 'm1'), isNull);
    expect(await store.outbox('u1'), isEmpty);
  });

  test('id trocado pelo servidor (checklist do mesmo dia) migra registro e fila', () async {
    await store.saveLocal(
      user: 'u1',
      entity: 'checklist',
      id: 'local',
      record: {'id': 'local', 'lote_id': 'L1', 'data': '2026-11-20', 'itens': []},
      payload: {'lote_id': 'L1', 'data': '2026-11-20', 'itens': []},
    );
    final first = (await store.outbox('u1')).single;
    await store.markAttempted([first.seq]);
    // Edicao feita enquanto o primeiro envio estava no ar.
    await store.saveLocal(
      user: 'u1',
      entity: 'checklist',
      id: 'local',
      record: {'id': 'local', 'lote_id': 'L1', 'data': '2026-11-20', 'itens': [1]},
      payload: {'lote_id': 'L1', 'data': '2026-11-20', 'itens': [1]},
    );
    await store.completeOp(first.opId);
    await store.applyServerRecord('u1', 'checklist',
        {'id': 'srv', 'lote_id': 'L1', 'data': '2026-11-20', 'itens': [], 'updated_at': 'v1'},
        replacesId: 'local');

    expect(await store.get('u1', 'checklist', 'local'), isNull);
    expect((await store.outbox('u1')).single.entityId, 'srv');
  });

  test('recusa marca o registro com erro e conta como recusada', () async {
    await save('m1', 3);
    final op = (await store.outbox('u1')).single;
    await store.rejectOp(op, code: 'VALIDATION_ERROR', message: 'Dados invalidos.');
    expect((await store.get('u1', 'mortalidade', 'm1'))!.hasError, isTrue);
    expect(await store.counts('u1'), const OutboxCounts(rejected: 1));

    // Descartar um registro que nunca chegou ao servidor: some do aparelho.
    expect(await store.discardOp('u1', op.opId), isFalse);
    expect(await store.get('u1', 'mortalidade', 'm1'), isNull);
    expect(await store.counts('u1'), const OutboxCounts());
  });

  test('dados e fila sao separados por usuario e limpos no logout', () async {
    await save('m1', 3, user: 'u1');
    await save('m2', 4, user: 'u2');
    expect(await store.list('u1', 'mortalidade'), hasLength(1));
    expect((await store.outbox('u2')).single.entityId, 'm2');

    await store.clearUser('u1');
    expect(await store.list('u1', 'mortalidade'), isEmpty);
    expect(await store.outbox('u1'), isEmpty);
    expect(await store.outbox('u2'), hasLength(1));
  });

  test('troca de usuario apaga os dados offline do anterior e preserva a fila dele [LGPD-007]', () async {
    await save('m1', 3, user: 'u1');
    await store.setMeta('u1', 'pull_cursor', 'c1');
    final device = await store.deviceId();
    await save('m2', 4, user: 'u2');

    await store.purgeOtherUsers('u2');

    expect(await store.list('u1', 'mortalidade'), isEmpty);
    expect(await store.getMeta('u1', 'pull_cursor'), isNull);
    expect(await store.outbox('u1'), hasLength(1), reason: 'D32: sem descarte silencioso');
    expect(await store.list('u2', 'mortalidade'), hasLength(1));
    expect(await store.deviceId(), device);
  });

  test('purga o que pertence a granjas fora do escopo', () async {
    Future<void> srv(String entity, Map<String, dynamic> r) =>
        store.applyServerRecord('u1', entity, {...r, 'updated_at': 'v'});
    await srv('granja', {'id': 'G1'});
    await srv('granja', {'id': 'G2'});
    await srv('galpao', {'id': 'P1', 'granja_id': 'G1'});
    await srv('galpao', {'id': 'P2', 'granja_id': 'G2'});
    await srv('lote', {'id': 'L1', 'galpao_id': 'P1'});
    await srv('lote', {'id': 'L2', 'galpao_id': 'P2'});
    await srv('mortalidade', mort('m1', 1, lote: 'L1'));
    await srv('mortalidade', mort('m2', 1, lote: 'L2'));

    await store.purgeOutsideGranjas('u1', {'G1'});

    expect((await store.list('u1', 'granja')).map((r) => r.id), ['G1']);
    expect((await store.list('u1', 'lote')).map((r) => r.id), ['L1']);
    expect((await store.list('u1', 'mortalidade')).map((r) => r.id), ['m1']);
  });

  test('id do aparelho e estavel', () async {
    final a = await store.deviceId();
    expect(await store.deviceId(), a);
  });

  group('página do pull numa transação só', () {
    test('aplica registros e tombstones e mantém a edição local pendente', () async {
      await save('m1', 9); // edição local ainda não enviada
      await store.applyServerRecord('u1', 'mortalidade', {...mort('m2', 2), 'updated_at': 'v1'});
      await store.applyServerPage('u1', [
        (entity: 'mortalidade', id: 'm1', record: {...mort('m1', 1), 'updated_at': 'v2'}),
        (entity: 'mortalidade', id: 'm2', record: null),
        (entity: 'mortalidade', id: 'm3', record: {...mort('m3', 4), 'updated_at': 'v1'}),
      ]);
      final m1 = await store.get('u1', 'mortalidade', 'm1');
      expect(m1!.data['quantidade'], 9, reason: 'o dado local (mais novo) fica');
      expect(m1.isPending, isTrue);
      expect(await store.get('u1', 'mortalidade', 'm2'), isNull);
      expect((await store.get('u1', 'mortalidade', 'm3'))!.data['quantidade'], 4);
    });

    test('tombstone de registro pendente remove também a operação', () async {
      await save('m1', 9);
      await store.applyServerPage('u1', [(entity: 'mortalidade', id: 'm1', record: null)]);
      expect(await store.get('u1', 'mortalidade', 'm1'), isNull);
      expect(await store.outbox('u1'), isEmpty);
    });

    test('as telas que observam são avisadas uma vez por página, não por registro', () async {
      var avisos = 0;
      final sub = store.watch('u1', 'mortalidade').listen((_) => avisos++);
      await Future<void>.delayed(Duration.zero);
      final inicial = avisos;
      await store.applyServerPage('u1', [
        for (var i = 0; i < 50; i++) (entity: 'mortalidade', id: 'm$i', record: {...mort('m$i', i), 'updated_at': 'v'}),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(avisos - inicial, lessThanOrEqualTo(1));
      expect(await store.list('u1', 'mortalidade'), hasLength(50));
      unawaited(sub.cancel());
    });
  });
}
