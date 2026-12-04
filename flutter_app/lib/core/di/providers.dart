import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/daos/pesagens_dao.dart';
import '../network/api_client.dart';
import '../utils/media_upload_helper.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';

// Providers de infraestrutura: vivem o app todo (sem autoDispose).

// ── Database ────────────────────────────────────────────────────────────
/// Singleton do banco de dados local Drift.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// DAO de pesagens e itens de pesagem.
final pesagensDaoProvider = Provider<PesagensDao>((ref) {
  return ref.watch(databaseProvider).pesagensDao;
});

// ── Network ─────────────────────────────────────────────────────────────
/// [ApiClient] com JWT e refresh rotativo.
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    authService: ref.watch(authServiceProvider),
    storage: ref.watch(secureStorageProvider),
  );
});

// ── Media Upload ───────────────────────────────────────────────────
/// Helper para upload de mídias (fotos e áudios).
final mediaUploadHelperProvider = Provider<MediaUploadHelper>((ref) {
  return MediaUploadHelper(apiClient: ref.watch(apiClientProvider));
});

// ── Connectivity ───────────────────────────────────────────────────────
/// `true` quando há rede e `false` quando offline.
///
/// Emite primeiro o estado atual (`checkConnectivity`) e depois as mudanças.
/// Mede o rádio, não o acesso real à internet (ver SYNC-010, P2-B).
final connectivityProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  bool online(List<ConnectivityResult> r) =>
      r.any((c) => c != ConnectivityResult.none);
  try {
    yield online(await connectivity.checkConnectivity());
  } catch (_) {
    yield true;
  }
  yield* connectivity.onConnectivityChanged.map(online);
});

/// URL atual (pré-assinada, 15 min) de uma mídia guardada pelo id. As telas
/// guardam o `midia_id` e pedem a URL na hora de exibir. [INT-001]
final midiaUrlProvider = FutureProvider.autoDispose.family<String, String>((ref, midiaId) {
  return ref.watch(mediaUploadHelperProvider).buscarUrl(midiaId);
});
