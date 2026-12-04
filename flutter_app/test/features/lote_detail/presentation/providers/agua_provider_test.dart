import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/agua_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Consumo de água offline-first. [SYNC-001]
void main() {
  late AppDatabase db;
  late LocalStore store;
  late AguaNotifier notifier;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    notifier = AguaNotifier(repo: testRepo(store), loteId: 'L1');
  });
  tearDown(() async {
    notifier.dispose();
    await db.close();
  });

  test('fetch le do aparelho em ordem decrescente de data', () async {
    for (final (id, data) in [('a1', '2026-11-01'), ('a2', '2026-11-02')]) {
      await store.applyServerRecord('u1', 'consumo_agua',
          {'id': id, 'lote_id': 'L1', 'data': data, 'quantidade_litros': 1000, 'created_at': data, 'updated_at': 'v'});
    }
    await notifier.fetch();
    expect(notifier.state.consumos.map((c) => c.id), ['a2', 'a1']);
    expect(notifier.state.consumos.first.quantidadeLitros, 1000.0);
  });

  test('criar sem rede grava registro e operacao com litros decimais', () async {
    expect(await notifier.criar(data: '2026-11-20', quantidadeLitros: 1500.75), isTrue);
    final op = (await store.outbox('u1')).single;
    expect(op.entity, 'consumo_agua');
    expect(jsonDecode(op.payloadJson!), {'lote_id': 'L1', 'data': '2026-11-20', 'quantidade_litros': 1500.75});
    expect(notifier.state.successMessage, contains('no aparelho'));
    await pumpEventQueue();
    expect(notifier.state.consumos.single.quantidadeLitros, 1500.75);
  });
}
