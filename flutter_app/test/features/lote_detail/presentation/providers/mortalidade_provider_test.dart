import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_mortalidade.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/mortalidade_provider.dart';

import '../../../../helpers/offline_test_helpers.dart';

/// Mortalidade offline-first: lê do aparelho, salva sem rede (registro +
/// fila) e se atualiza quando o sync recebe dados. [SYNC-001] [REQ-001]
void main() {
  late AppDatabase db;
  late LocalStore store;
  late MortalidadeNotifier notifier;
  var syncCalls = 0;

  const loteId = 'lote-test-456';

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    syncCalls = 0;
    notifier = MortalidadeNotifier(
      repo: testRepo(store),
      loteId: loteId,
      sync: () async => syncCalls++,
    );
  });
  tearDown(() async {
    notifier.dispose();
    await db.close();
  });

  Future<void> servidor(String id, String data, int qtd) => store.applyServerRecord('u1', 'mortalidade', {
        'id': id,
        'lote_id': loteId,
        'data': data,
        'quantidade': qtd,
        'causa': 'Ascite',
        'created_at': '${data}T08:00:00Z',
        'updated_at': 'v1',
      });

  test('fetch le do aparelho, ordena por data e pede sync', () async {
    await servidor('m1', '2026-11-01', 2);
    await servidor('m2', '2026-11-03', 5);
    await store.applyServerRecord('u1', 'mortalidade', {'id': 'outro', 'lote_id': 'X', 'data': '2026-11-02', 'quantidade': 1, 'created_at': 'x'});

    await notifier.fetch();

    expect(notifier.state.isLoading, isFalse);
    expect(notifier.state.mortalidades.map((m) => m.id), ['m2', 'm1']);
    expect(notifier.state.hasMore, isFalse);
    expect(syncCalls, 1);
  });

  test('criar sem rede salva no aparelho, enfileira e responde true', () async {
    final ok = await notifier.criar(data: '2026-11-20', quantidade: 3, causa: 'Refugo', observacao: 'canto');

    expect(ok, isTrue);
    expect(notifier.state.errorMessage, isNull);
    expect(notifier.state.successMessage, contains('salva no aparelho'));
    expect(notifier.state.successMessage, isNot(contains('sucesso')));

    final ops = await store.outbox('u1');
    expect(ops.single.entity, 'mortalidade');
    expect(jsonDecode(ops.single.payloadJson!), {
      'lote_id': loteId,
      'data': '2026-11-20',
      'quantidade': 3,
      'causa': 'Refugo',
      'observacao': 'canto',
    });
    // UUID v4 gerado no aparelho e usado como id definitivo.
    expect(ops.single.entityId, matches(RegExp(r'^[0-9a-f-]{36}$')));

    await pumpEventQueue();
    expect(notifier.state.mortalidades.single.quantidade, 3);
  });

  test('a lista se atualiza quando o sync recebe dados', () async {
    await notifier.fetch();
    expect(notifier.state.mortalidades, isEmpty);
    await servidor('m9', '2026-11-05', 7);
    await pumpEventQueue();
    expect(notifier.state.mortalidades.single.id, 'm9');
  });

  test('sem usuario logado nao salva e avisa', () async {
    final semUsuario = MortalidadeNotifier(repo: SyncedRecords(store: store, userId: null), loteId: loteId);
    final ok = await semUsuario.criar(data: '2026-11-20', quantidade: 1, causa: 'Indefinida');
    expect(ok, isFalse);
    expect(semUsuario.state.errorMessage, isNotNull);
    expect(await store.outbox('u1'), isEmpty);
    semUsuario.dispose();
  });

  test('lançamento rápido: um registro por contador; relançar o dia edita e exclui (D114)', () async {
    final ok = await notifier.salvarLancamentoRapido(data: '2026-11-20', contadores: {
      GrupoFicha.natural: const ContadorBaixa(grupo: GrupoFicha.natural, quantidade: 4),
      GrupoFicha.locomotor: const ContadorBaixa(grupo: GrupoFicha.locomotor, quantidade: 2),
      GrupoFicha.refugo: const ContadorBaixa(grupo: GrupoFicha.refugo, quantidade: 1, causa: 'Caquetico'),
    });
    expect(ok, isTrue);
    var ops = await store.outbox('u1');
    final lista0 = [for (final o in ops) jsonDecode(o.payloadJson!) as Map];
    final payloads = {for (final p in lista0) p['causa']: p};
    expect(payloads.keys.toSet(), {'Natural', 'Problemas Locomotores', 'Caquetico'});
    expect(payloads['Natural']!['tipo_baixa'], 'natural');
    expect(payloads['Problemas Locomotores']!['tipo_baixa'], 'eliminado');
    expect(payloads['Caquetico']!['quantidade'], 1);
    expect(payloads['Natural']!['observacao'], kMarcaLancamentoRapido);

    await pumpEventQueue();
    final idNatural = notifier.state.mortalidades.firstWhere((m) => m.causa == 'Natural').id;

    // Relança o mesmo dia: natural 5 (edita), locomotor 0 (exclui), refugo igual.
    await notifier.salvarLancamentoRapido(data: '2026-11-20', contadores: {
      GrupoFicha.natural: const ContadorBaixa(grupo: GrupoFicha.natural, quantidade: 5),
      GrupoFicha.refugo: const ContadorBaixa(grupo: GrupoFicha.refugo, quantidade: 1, causa: 'Caquetico'),
    });
    await pumpEventQueue();
    final lista = notifier.state.mortalidades;
    expect(lista, hasLength(2), reason: 'não duplica');
    final natural = lista.firstWhere((m) => m.causa == 'Natural');
    expect(natural.id, idNatural);
    expect(natural.quantidade, 5);
    expect(lista.any((m) => m.causa == 'Problemas Locomotores'), isFalse);
    ops = await store.outbox('u1');
    expect(ops.where((o) => o.entity == 'mortalidade' && o.action == 'delete'), isEmpty,
        reason: 'o locomotor nunca foi enviado: a exclusão só tira da fila');
  });
}
