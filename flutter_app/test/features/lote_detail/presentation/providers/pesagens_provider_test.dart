import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagens_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Pesagem offline-first: o `true` de [PesagensNotifier.criar] garante que a
/// pesagem inteira está no aparelho (a tela apaga o rascunho). [SYNC-001]
void main() {
  late AppDatabase db;
  late LocalStore store;
  late PesagensNotifier notifier;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    notifier = PesagensNotifier(repo: testRepo(store), loteId: 'L1');
  });
  tearDown(() async {
    notifier.dispose();
    await db.close();
  });

  test('criar grava a pesagem com totais e itens e enfileira as amostras', () async {
    final ok = await notifier.criar(data: '2026-11-26', items: [
      {'quantidade': 10, 'peso': 450},
      {'quantidade': 10, 'peso': 470.5},
    ]);
    expect(ok, isTrue);

    final op = (await store.outbox('u1')).single;
    expect(jsonDecode(op.payloadJson!), {
      'lote_id': 'L1',
      'data': '2026-11-26',
      'items': [
        {'quantidade': 10, 'peso': 450.0},
        {'quantidade': 10, 'peso': 470.5},
      ],
    });

    await pumpEventQueue();
    final p = notifier.state.pesagens.single;
    expect(p.quantidadeTotal, 20);
    expect(p.pesoTotal, 920.5);
    expect(p.pesoMedio, closeTo(46.025, 1e-9));
    expect(p.items, hasLength(2));
    expect(p.items.first.pesoMedio, 45.0);
  });

  test('pesagem sem aves nao e salva', () async {
    expect(await notifier.criar(data: '2026-11-26', items: const []), isFalse);
    expect(notifier.state.errorMessage, isNotNull);
    expect(await store.outbox('u1'), isEmpty);
  });

  test('fetch le pesagens vindas do servidor (com itens)', () async {
    await store.applyServerRecord('u1', 'pesagem', {
      'id': 'p1',
      'lote_id': 'L1',
      'data': '2026-11-20',
      'quantidade_total': 2,
      'peso_total': 100.0,
      'peso_medio': 50.0,
      'items': [
        {'id': 'i1', 'quantidade': 2, 'peso': 100.0, 'peso_medio': 50.0}
      ],
      'created_at': '2026-11-20T10:00:00Z',
      'updated_at': 'v1',
    });
    await notifier.fetch();
    expect(notifier.state.pesagens.single.items.single.id, 'i1');
  });
}
