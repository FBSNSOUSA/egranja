import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagens_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Pesagem offline-first em gramas (D24): o `true` de [PesagensNotifier.criar]
/// garante que a pesagem inteira está no aparelho (a tela apaga o rascunho) e
/// o payload da fila segue o contrato do POST /pesagens. [SYNC-001] [DOM-018]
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

  test('em grupo: grava totais em gramas e enfileira items com peso_g', () async {
    final ok = await notifier.criar(data: '2026-11-26', items: [
      {'quantidade': 10, 'peso_g': 4500},
      {'quantidade': 10, 'peso_g': 4705.4},
    ]);
    expect(ok, isTrue);

    final op = (await store.outbox('u1')).single;
    expect(jsonDecode(op.payloadJson!), {
      'lote_id': 'L1',
      'data': '2026-11-26',
      'metodo': 'grupo',
      'items': [
        {'quantidade': 10, 'peso_g': 4500},
        {'quantidade': 10, 'peso_g': 4705},
      ],
    });

    await pumpEventQueue();
    final p = notifier.state.pesagens.single;
    expect(p.metodo, 'grupo');
    expect(p.quantidadeTotal, 20);
    expect(p.pesoTotal, 9205);
    expect(p.pesoMedio, 460.25);
    expect(p.cvPct, isNull);
    expect(p.items, hasLength(2));
    expect(p.items.first.pesoMedio, 450.0);
  });

  test('ave a ave: envia pesos_g e mostra CV e uniformidade da prévia', () async {
    final ok = await notifier.criar(data: '2026-11-26', items: [
      for (final g in [170, 200, 230, 200]) {'quantidade': 1, 'peso_g': g},
    ]);
    expect(ok, isTrue);

    final payload = jsonDecode((await store.outbox('u1')).single.payloadJson!);
    expect(payload['metodo'], 'ave_a_ave');
    expect(payload['pesos_g'], [170, 200, 230, 200]);
    expect(payload.containsKey('items'), isFalse);

    await pumpEventQueue();
    final p = notifier.state.pesagens.single;
    expect(p.metodo, 'ave_a_ave');
    expect(p.pesoMedio, 200);
    // dp amostral = sqrt(1800/3) = 24,49 -> CV 12,25%; 170 e 230 fora de +-10%.
    expect(p.cvPct, 12.25);
    expect(p.uniformidadePct, 50.0);
  });

  test('estatisticaPesagem segue a fórmula do backend', () {
    final e = estatisticaPesagem([170, 200, 230, 200]);
    expect(e.cvPct, 12.25);
    expect(e.uniformidadePct, 50.0);
    expect(estatisticaPesagem([200]).cvPct, isNull);
  });

  test('pesagem sem aves nao e salva', () async {
    expect(await notifier.criar(data: '2026-11-26', items: const []), isFalse);
    expect(notifier.state.errorMessage, isNotNull);
    expect(await store.outbox('u1'), isEmpty);
  });

  test('fetch le pesagens vindas do servidor (com itens, em gramas)', () async {
    await store.applyServerRecord('u1', 'pesagem', {
      'id': 'p1',
      'lote_id': 'L1',
      'data': '2026-11-20',
      'quantidade_total': 2,
      'peso_total_g': 1000,
      'peso_medio_g': 500.0,
      'metodo': 'ave_a_ave',
      'cv_pct': 4.2,
      'uniformidade_pct': 100.0,
      'items': [
        {'id': 'i1', 'quantidade': 1, 'peso_g': 480, 'peso_medio_g': 480.0},
        {'id': 'i2', 'quantidade': 1, 'peso_g': 520, 'peso_medio_g': 520.0},
      ],
      'created_at': '2026-11-20T10:00:00Z',
      'updated_at': 'v1',
    });
    await notifier.fetch();
    final p = notifier.state.pesagens.single;
    expect(p.items.first.id, 'i1');
    expect(p.pesoMedio, 500.0);
    expect(p.cvPct, 4.2);
  });
}
