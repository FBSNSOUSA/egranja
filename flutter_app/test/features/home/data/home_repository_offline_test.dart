import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/features/home/data/models/novo_lote_payload.dart';
import 'package:egranja_flutter/features/home/data/repositories/home_repository_impl.dart';
import 'package:egranja_flutter/features/lote_detail/domain/curva_padrao.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/providers/mortalidade_provider.dart';

import '../../../helpers/offline_test_helpers.dart';

/// Lote criado offline (SYNC-007): nasce no aparelho com UUID definitivo,
/// aparece na Home com o resumo calculado localmente e já recebe registros.
void main() {
  late AppDatabase db;
  late LocalStore store;
  late HomeRepositoryImpl repo;

  setUp(() async {
    db = memoryDb();
    store = LocalStore(db);
    repo = HomeRepositoryImpl(repo: testRepo(store));
    await store.applyServerRecord('u1', 'galpao', {'id': 'P1', 'granja_id': 'G1', 'nome': 'Galpão 1', 'updated_at': 'v'});
  });
  tearDown(() => db.close());

  test('criar lote offline, registrar mortalidade e ver o resumo na Home', () async {
    final hoje = DateTime.now();
    final aloj = hoje.subtract(const Duration(days: 10));
    String d(DateTime x) =>
        '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';

    final lote = await repo.criarLote(NovoLotePayload(
      galpaoId: 'P1',
      dataAlojamento: d(aloj),
      dataPrevistaAbate: d(aloj.add(const Duration(days: 42))),
      quantidade: 18000,
      tipo: 'Misto',
      linhagem: 'Cobb 500',
      pesoInicialG: 42,
    ));
    expect(lote.id, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(lote.galpaoNome, 'Galpão 1');

    // Filho do lote ainda nao enviado: mesmo id, sem remapeamento.
    final mort = MortalidadeNotifier(repo: testRepo(store), loteId: lote.id);
    expect(await mort.criar(data: d(hoje), quantidade: 12, causa: 'Refugo'), isTrue);
    mort.dispose();

    final ops = await store.outbox('u1');
    expect(ops.map((o) => o.entity), ['lote', 'mortalidade'], reason: 'ordem causal: pai antes do filho');
    expect(ops.first.entityId, lote.id);
    expect(ops.last.parentId, lote.id);
    expect(jsonDecode(ops.first.payloadJson!)['galpao_id'], 'P1');

    final (lotes, meta) = await repo.fetchLotesAtivos();
    expect(lotes.single.id, lote.id);
    expect(lotes.single.mortalidadeTotal, 12);
    expect(lotes.single.avesVivas, 17988);
    expect(lotes.single.diasDeVida, 10);
    expect(meta!.hasMore, isFalse);
  });

  test('galpoes vem do aparelho em ordem alfabetica', () async {
    await store.applyServerRecord('u1', 'galpao', {'id': 'P0', 'granja_id': 'G1', 'nome': 'Aviário A', 'updated_at': 'v'});
    final g = await repo.fetchGalpaos();
    expect(g.map((e) => e.nome), ['Aviário A', 'Galpão 1']);
  });

  test('aparelho vazio: devolve em esperaSync e o sync segue em segundo plano', () async {
    final sync = Completer<void>();
    final r = HomeRepositoryImpl(
      repo: testRepo(store),
      sync: () => sync.future,
      esperaSync: const Duration(milliseconds: 50),
    );
    final relogio = Stopwatch()..start();
    final (lotes, _) = await r.fetchLotesAtivos();
    expect(lotes, isEmpty);
    expect(relogio.elapsed, lessThan(const Duration(seconds: 2)), reason: 'não espera o sync inteiro');
    expect(sync.isCompleted, isFalse);
    sync.complete();
  });

  test('peso médio da última pesagem (peso_medio_g) e padrão da linhagem no resumo', () async {
    await store.applyServerRecord('u1', 'lote', {
      'id': 'L1', 'galpao_id': 'P1', 'status': 'ativo', 'data_alojamento': '2026-11-01',
      'quantidade': 1000, 'tipo': 'Misto', 'linhagem': 'Cobb 500', 'peso_inicial_g': 42,
      'updated_at': 'v', 'created_at': 'c',
    });
    await store.applyServerRecord('u1', 'pesagem', {
      'id': 'W1', 'lote_id': 'L1', 'data': '2026-11-15', 'peso_medio_g': 400, 'updated_at': 'v',
    });
    await store.applyServerRecord('u1', 'pesagem', {
      'id': 'W2', 'lote_id': 'L1', 'data': '2026-11-22', 'peso_medio_g': 980, 'updated_at': 'v',
    });
    final (lotes, _) = await repo.fetchLotesAtivos();
    final l = lotes.single;
    expect(l.ultimoPesoMedio, 980, reason: 'pesagem mais recente');
    expect(l.pesoPadraoG, closeTo(CurvaPadrao.daLinhagem('Cobb 500')!.pesoNoDia(21)!, 0.001));
  });

  test('lotes finalizados nao aparecem entre os ativos', () async {
    await store.applyServerRecord('u1', 'lote', {
      'id': 'LF', 'galpao_id': 'P1', 'status': 'finalizado', 'data_alojamento': '2026-01-01',
      'quantidade': 10, 'tipo': 'Misto', 'peso_inicial_g': 42, 'updated_at': 'v', 'created_at': 'c',
    });
    final (lotes, _) = await repo.fetchLotesAtivos();
    expect(lotes, isEmpty);
  });
}
