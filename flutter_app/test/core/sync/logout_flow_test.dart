import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/sync/logout_flow.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/features/auth/domain/repositories/auth_repository.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

import '../../helpers/offline_test_helpers.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _FakeAuth extends AuthNotifier {
  _FakeAuth() : super(repository: _MockAuthRepository());
  int logouts = 0;

  @override
  Future<void> logout() async => logouts++;
}

/// Logout com pendências (D32): sem conseguir enviar, só sai com
/// confirmação explícita, e sair apaga os dados do usuário (SYNC-011).
void main() {
  late AppDatabase db;
  late LocalStore store;
  late _FakeAuth auth;

  setUp(() {
    db = memoryDb();
    store = LocalStore(db);
    auth = _FakeAuth();
  });
  tearDown(() => db.close());

  Future<void> pendencia(WidgetTester tester) => tester.runAsync(() => store.saveLocal(
        user: 'u1',
        entity: 'mortalidade',
        id: 'm1',
        record: {'id': 'm1', 'lote_id': 'L1'},
        payload: {'lote_id': 'L1', 'data': '2026-12-03', 'quantidade': 1},
      ));

  Future<void> pumpSair(WidgetTester tester, List<bool> result) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        currentUserIdProvider.overrideWithValue('u1'),
        // Offline: nada a tentar enviar antes de perguntar.
        syncProvider.overrideWith((ref) => SyncNotifier(null)..setOnline(false)),
        authNotifierProvider.overrideWith((ref) => auth),
      ],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => result.add(await sairComPendencias(context, ref)),
              child: const Text('Sair'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Sair'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  testWidgets('sem pendencias: sai direto e limpa o aparelho', (tester) async {
    await tester.runAsync(() => store.applyServerRecord('u1', 'lote', {'id': 'L1', 'updated_at': 'v'}));
    final result = <bool>[];
    await pumpSair(tester, result);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(result, [true]);
    expect(auth.logouts, 1);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await tester.runAsync(() => store.list('u1', 'lote')), isEmpty);
  });

  testWidgets('com pendencias: "Ficar no app" nao sai nem apaga nada', (tester) async {
    await pendencia(tester);
    final result = <bool>[];
    await pumpSair(tester, result);

    expect(find.text('Registros não enviados'), findsOneWidget);
    expect(find.textContaining('1 registro ainda não foi enviado'), findsOneWidget);
    await tester.tap(find.byKey(const Key('logout_ficar')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(result, [false]);
    expect(auth.logouts, 0);
    expect(await tester.runAsync(() => store.outbox('u1')), hasLength(1));
  });

  testWidgets('descartar exige marcar a confirmacao; depois sai e apaga', (tester) async {
    await pendencia(tester);
    final result = <bool>[];
    await pumpSair(tester, result);

    final descartar = find.byKey(const Key('logout_descartar_e_sair'));
    expect(tester.widget<FilledButton>(descartar).onPressed, isNull, reason: 'desabilitado sem confirmar');

    await tester.tap(find.byKey(const Key('logout_entendi_descarte')));
    await tester.pump();
    expect(tester.widget<FilledButton>(descartar).onPressed, isNotNull);

    await tester.tap(descartar);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();

    expect(result, [true]);
    expect(auth.logouts, 1);
    expect(await tester.runAsync(() => store.outbox('u1')), isEmpty);
  });

  testWidgets('banco ocupado por uma página do pull: sai sem esperar e limpa depois', (tester) async {
    await tester.runAsync(() => store.applyServerRecord('u1', 'lote', {'id': 'L1', 'updated_at': 'v'}));
    // Transação longa (página grande do pull no navegador) segurando o banco.
    final liberar = Completer<void>();
    late Future<void> transacao;
    await tester.runAsync(() async {
      transacao = db.transaction(() => liberar.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    final result = <bool>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        currentUserIdProvider.overrideWithValue('u1'),
        syncProvider.overrideWith((ref) => SyncNotifier(null)..setOnline(false)),
        authNotifierProvider.overrideWith((ref) => auth),
      ],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => result.add(
                  await sairComPendencias(context, ref, bancoTimeout: const Duration(milliseconds: 100))),
              child: const Text('Sair'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Sair'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pumpAndSettle();
    expect(result, [true], reason: 'saiu sem esperar o banco');
    expect(auth.logouts, 1);

    // Quando a transação termina, a limpeza agendada apaga os dados do usuário.
    await tester.runAsync(() async {
      liberar.complete();
      await transacao;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(await tester.runAsync(() => store.list('u1', 'lote')), isEmpty);
  });
}
