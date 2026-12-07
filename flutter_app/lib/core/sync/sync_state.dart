import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/local_store.dart';
import '../di/providers.dart';
import '../di/provider_cache.dart';
import 'sync_api.dart';
import 'sync_service.dart';

/// Estado do sync exibido na UI (banner, configurações, logout). [UX-002]
class SyncState {
  /// Há rede (rádio). O acesso real ao servidor aparece em [syncError].
  final bool isOnline;

  /// Um ciclo de sync está em andamento.
  final bool isSyncing;

  /// Operações salvas no aparelho aguardando envio.
  final int pendingCount;

  /// Operações recusadas pelo servidor (precisam de ação do usuário).
  final int rejectedCount;

  /// Último ciclo completo (envio + recebimento) bem-sucedido.
  final DateTime? lastSync;

  /// Por que o último ciclo não terminou, em pt-BR.
  final String? syncError;

  /// Pendentes seguradas pelo servidor por bloqueio de escrita da assinatura
  /// (contam também em [pendingCount]).
  final int blockedCount;

  const SyncState({
    this.isOnline = true,
    this.isSyncing = false,
    this.pendingCount = 0,
    this.rejectedCount = 0,
    this.lastSync,
    this.syncError,
    this.blockedCount = 0,
  });

  /// Total que impede um logout sem confirmação (D32).
  int get unsentCount => pendingCount + rejectedCount;

  /// Há registros guardados no aparelho por causa da assinatura (banner
  /// "serão enviados quando a assinatura for regularizada").
  bool get escritaBloqueada => blockedCount > 0;

  SyncState copyWith({
    bool? isOnline,
    bool? isSyncing,
    int? pendingCount,
    int? rejectedCount,
    DateTime? lastSync,
    String? syncError,
    bool clearSyncError = false,
    int? blockedCount,
  }) {
    return SyncState(
      isOnline: isOnline ?? this.isOnline,
      isSyncing: isSyncing ?? this.isSyncing,
      pendingCount: pendingCount ?? this.pendingCount,
      rejectedCount: rejectedCount ?? this.rejectedCount,
      lastSync: lastSync ?? this.lastSync,
      syncError: clearSyncError ? null : (syncError ?? this.syncError),
      blockedCount: blockedCount ?? this.blockedCount,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncState &&
          isOnline == other.isOnline &&
          isSyncing == other.isSyncing &&
          pendingCount == other.pendingCount &&
          rejectedCount == other.rejectedCount &&
          lastSync == other.lastSync &&
          syncError == other.syncError &&
          blockedCount == other.blockedCount;

  @override
  int get hashCode =>
      Object.hash(isOnline, isSyncing, pendingCount, rejectedCount, lastSync, syncError, blockedCount);

  @override
  String toString() => 'SyncState(isOnline: $isOnline, isSyncing: $isSyncing, '
      'pendingCount: $pendingCount, rejectedCount: $rejectedCount, '
      'lastSync: $lastSync, syncError: $syncError)';
}

/// Liga o [SyncService] aos gatilhos: rede voltou, app voltou ao primeiro
/// plano, timer periódico e pedido explícito. [SYNC-010]
class SyncNotifier extends StateNotifier<SyncState> {
  final SyncService? _service;
  StreamSubscription<OutboxCounts>? _countsSub;
  Timer? _autoSyncTimer;
  Timer? _periodic;
  AppLifecycleListener? _lifecycle;
  DateTime? _lastRun;

  /// Intervalo do timer periódico.
  static const Duration tick = Duration(seconds: 30);

  /// Sem pendências, um pull a cada [idlePull].
  static const Duration idlePull = Duration(minutes: 5);

  /// `service == null`: sem usuário logado (ou testes de widget).
  SyncNotifier(this._service, {bool autoStart = true}) : super(const SyncState()) {
    final service = _service;
    if (service == null) return;
    // Outro usuário entrou neste aparelho: os dados offline do anterior saem
    // (a leitura já é filtrada por usuário; isto apaga a cópia). [LGPD-007]
    unawaited(service.store.purgeOtherUsers(service.userId).catchError((Object e) {
      debugPrint('[SyncNotifier] falha ao limpar dados de outros usuários: $e');
    }));
    _countsSub = service.store.watchCounts(service.userId).listen((c) {
      if (!mounted) return;
      state = state.copyWith(pendingCount: c.pending, rejectedCount: c.rejected, blockedCount: c.blocked);
    });
    unawaited(service.lastSync().then((v) {
      if (mounted && v != null) state = state.copyWith(lastSync: v);
    }));
    if (!autoStart) return;
    _periodic = Timer.periodic(tick, (_) => _onTick());
    try {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(triggerSync()));
    } catch (_) {
      // Sem binding (teste de unidade).
    }
    // Carga inicial ao entrar.
    _autoSyncTimer = Timer(Duration.zero, () => unawaited(triggerSync()));
  }

  void _onTick() {
    final since = _lastRun == null ? idlePull : DateTime.now().difference(_lastRun!);
    if (state.pendingCount > 0 || since >= idlePull) unawaited(triggerSync());
  }

  /// Atualiza a conectividade; ao voltar a rede, sincroniza em 2 s.
  void setOnline(bool online) {
    final wasOffline = !state.isOnline;
    state = state.copyWith(isOnline: online);
    if (wasOffline && online) {
      _autoSyncTimer?.cancel();
      _autoSyncTimer = Timer(const Duration(seconds: 2), () => unawaited(triggerSync()));
    }
  }

  /// Pede um ciclo em breve (depois de salvar no aparelho).
  void requestSync() {
    if (state.isOnline) _service?.requestSync();
  }

  /// Executa um ciclo agora. Devolve `null` quando não há o que fazer
  /// (sem usuário ou sem rede).
  Future<SyncRunResult?> triggerSync() async {
    final service = _service;
    if (service == null || service.parado || !state.isOnline) return null;
    if (mounted) state = state.copyWith(isSyncing: true);
    final result = await service.syncNow();
    _lastRun = DateTime.now();
    if (!mounted) return result;
    state = state.copyWith(
      isSyncing: false,
      lastSync: result.ok ? await service.lastSync() : null,
      syncError: result.ok ? null : describeSyncError(result.error!),
      clearSyncError: result.ok,
    );
    return result;
  }

  /// Libera os registros segurados por bloqueio de escrita e sincroniza
  /// (chamado ao assinar/pagar ou pelo botão do banner).
  Future<SyncRunResult?> liberarBloqueadas() async {
    final service = _service;
    if (service == null) return null;
    await service.store.releaseBlocked(service.userId);
    return triggerSync();
  }

  /// Para o sync (logout): timers cancelados e o ciclo em andamento para na
  /// próxima página, para não gravar dados de quem está saindo.
  void parar() {
    _autoSyncTimer?.cancel();
    _periodic?.cancel();
    _service?.parar();
    if (mounted) state = state.copyWith(isSyncing: false);
  }

  /// Descarta uma operação recusada ou pendente (confirmada na UI).
  Future<void> discard(String opId) async {
    await _service?.discard(opId);
  }

  /// Descarta toda a fila e apaga os dados locais do usuário (logout com
  /// descarte confirmado, D32).
  Future<void> clearAll() async {
    final service = _service;
    if (service == null) return;
    await service.store.clearUser(service.userId);
    if (mounted) state = state.copyWith(pendingCount: 0, rejectedCount: 0, clearSyncError: true);
  }

  @override
  void dispose() {
    _countsSub?.cancel();
    _autoSyncTimer?.cancel();
    _periodic?.cancel();
    _lifecycle?.dispose();
    _service?.dispose();
    super.dispose();
  }
}

/// Mensagem honesta para a falha de um ciclo.
String describeSyncError(Object error) {
  final s = error.toString();
  if (s.contains('NetworkException')) {
    return 'Sem conexão com o servidor. Os registros continuam salvos no aparelho.';
  }
  if (s.contains('AuthException')) {
    return 'Sessão expirada. Entre de novo para enviar os registros.';
  }
  return 'Não foi possível sincronizar agora. Nova tentativa automática em instantes.';
}

/// Mensagem do resultado de um "sincronizar agora", sem prometer o que não
/// aconteceu. [UX-002]
String mensagemResultadoSync(SyncRunResult? r, SyncState s) {
  if (r == null) {
    return s.isOnline
        ? 'Entre na sua conta para sincronizar.'
        : 'Sem conexão: os registros continuam salvos no aparelho e serão enviados quando a conexão voltar.';
  }
  if (!r.ok) return describeSyncError(r.error!);
  final partes = <String>[
    '${r.sent} ${r.sent == 1 ? 'registro enviado' : 'registros enviados'}',
    '${r.pulled} ${r.pulled == 1 ? 'atualização recebida' : 'atualizações recebidas'}',
  ];
  if (r.retrying > 0) partes.add('${r.retrying} aguardando nova tentativa');
  if (r.blocked > 0) {
    partes.add('${r.blocked} ${r.blocked == 1 ? 'guardado' : 'guardados'} no aparelho até a assinatura ser regularizada');
  }
  if (r.rejected > 0) partes.add('${r.rejected} ${r.rejected == 1 ? 'recusado' : 'recusados'}: veja as pendências');
  return 'Sincronização concluída: ${partes.join(', ')}.';
}

// ── Providers ────────────────────────────────────────────────────────────

/// Repositório offline (cópia local + fila).
final localStoreProvider = Provider<LocalStore>((ref) {
  return LocalStore(ref.watch(databaseProvider));
});

/// Transporte do sync.
final syncApiProvider = Provider<SyncApi>((ref) {
  return HttpSyncApi(ref.watch(apiClientProvider));
});

/// Motor do sync do usuário logado (`null` sem sessão).
final syncServiceProvider = Provider<SyncService?>((ref) {
  final user = ref.watch(currentUserIdProvider);
  if (user == null) return null;
  return SyncService(
    store: ref.watch(localStoreProvider),
    api: ref.watch(syncApiProvider),
    userId: user,
  );
});

/// Estado do sync para a UI.
final syncProvider = StateNotifierProvider<SyncNotifier, SyncState>((ref) {
  final notifier = SyncNotifier(ref.watch(syncServiceProvider));
  ref.listen<AsyncValue<bool>>(connectivityProvider, (_, next) {
    next.whenData(notifier.setOnline);
  }, fireImmediately: true);
  return notifier;
});
