import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/checklist/data/repositories/checklist_repository_impl.dart';

import '../../helpers/offline_test_helpers.dart';

/// Checklist offline-first: o do dia nasce no aparelho com os itens padrão e
/// as marcações vão para a fila sem duplicar o checklist.
void main() {
  late AppDatabase db;
  late LocalStore store;
  late ChecklistRepositoryImpl repo;
  final hoje = DateTime(2026, 12, 3);

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    repo = ChecklistRepositoryImpl(repo: testRepo(store), now: () => hoje);
  });
  tearDown(() => db.close());

  test('cria o checklist de hoje no aparelho e atualiza os itens', () async {
    final c = await repo.fetchChecklist('L1', '2026-12-03');
    expect(c, isNotNull);
    expect(c!.itens, hasLength(10));
    expect(c.porcentagemConclusao, 0);

    final marcados = [c.itens.first.copyWith(completado: true), ...c.itens.skip(1)];
    final atualizado = await repo.atualizarItens('L1', '2026-12-03', marcados);
    expect(atualizado.id, c.id);
    expect(atualizado.porcentagemConclusao, 10);

    final ops = await store.outbox('u1');
    expect(ops, hasLength(1), reason: 'edicao antes do envio reaproveita a operacao');
    final payload = jsonDecode(ops.single.payloadJson!) as Map;
    expect(payload['data'], '2026-12-03');
    expect((payload['itens'] as List).first['completado'], isTrue);

    // Relido do aparelho.
    expect((await repo.fetchChecklist('L1', '2026-12-03'))!.porcentagemConclusao, 10);
  });

  test('dia passado sem checklist: nada e criado', () async {
    expect(await repo.fetchChecklist('L1', '2026-11-01'), isNull);
    expect(await store.outbox('u1'), isEmpty);
  });

  test('le o checklist vindo do servidor (data em timestamp)', () async {
    await store.applyServerRecord('u1', 'checklist', {
      'id': 'srv', 'lote_id': 'L1', 'data': '2026-11-30T00:00:00Z',
      'itens': [{'descricao': 'Agua', 'completado': true}], 'completado': true, 'updated_at': 'v1', 'created_at': 'c',
    });
    final c = await repo.fetchChecklist('L1', '2026-11-30');
    expect(c!.id, 'srv');
    expect(c.porcentagemConclusao, 100);
  });
}
