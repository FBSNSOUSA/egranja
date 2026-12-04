import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/database/app_database.dart';
import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';

/// Banco Drift em memória (SQLite real) para testes.
AppDatabase memoryDb() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase.forTesting(NativeDatabase.memory());
}

/// Overrides para telas/providers offline-first: banco em memória, usuário
/// logado fixo e sync desligado (o motor tem testes próprios).
List<Override> offlineOverrides(LocalStore store, {String user = 'u1'}) => [
      localStoreProvider.overrideWithValue(store),
      currentUserIdProvider.overrideWithValue(user),
      syncProvider.overrideWith((ref) => SyncNotifier(null)),
    ];

/// [SyncedRecords] de teste sobre o [store].
SyncedRecords testRepo(LocalStore store, {String user = 'u1'}) =>
    SyncedRecords(store: store, userId: user);
