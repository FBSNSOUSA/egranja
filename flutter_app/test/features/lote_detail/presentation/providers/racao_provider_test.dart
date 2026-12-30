import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/racao_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Ração offline-first: recebimentos e consumo. [SYNC-001]
void main() {
  late AppDatabase db;
  late LocalStore store;
  late RacaoNotifier notifier;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    notifier = RacaoNotifier(repo: testRepo(store), loteId: 'L1');
  });
  tearDown(() async {
    notifier.dispose();
    await db.close();
  });

  test('criarRecebimento enfileira o tipo de racao pelo nome', () async {
    final ok = await notifier.criarRecebimento(
      dataRecebimento: '2026-11-10',
      quantidadeKg: 5000,
      tipoRacao: 'Inicial',
      fornecedor: '',
      nfNumero: ' 004512 ',
    );
    expect(ok, isTrue);
    final op = (await store.outbox('u1')).single;
    expect(op.entity, 'recebimento_racao');
    expect(jsonDecode(op.payloadJson!), {
      'lote_id': 'L1',
      'data_recebimento': '2026-11-10',
      'quantidade_kg': 5000.0,
      'movimento': 'recebimento_fabrica',
      'tipo_racao_nome': 'Inicial',
      'nf_numero': '004512',
    });
    await pumpEventQueue();
    expect(notifier.state.recebimentos.single.tipoRacaoNome, 'Inicial');
  });

  test('criarConsumo grava 12,5 kg como 12.5 e lista em ordem de data', () async {
    await notifier.criarConsumo(data: '2026-11-10', quantidadeKg: 12.5);
    await notifier.criarConsumo(data: '2026-11-12', quantidadeKg: 30);
    await pumpEventQueue();
    expect(notifier.state.consumos.map((c) => c.quantidadeKg), [30.0, 12.5]);
    expect((await store.outbox('u1')).map((o) => jsonDecode(o.payloadJson!)['quantidade_kg']), [12.5, 30.0]);
  });
}
