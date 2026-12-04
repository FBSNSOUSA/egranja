import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/websocket/websocket_client.dart';
import 'package:egranja_flutter/core/websocket/websocket_message.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/notifications/data/repositories/notificacoes_repository.dart';
import 'package:egranja_flutter/features/notifications/domain/entities/notificacao.dart';

final notificacoesRepositoryProvider = Provider<NotificacoesRepository>((ref) {
  return NotificacoesRepository(apiClient: ref.watch(apiClientProvider));
});

/// Estado da central de notificações.
class NotificacoesState {
  final List<Notificacao> itens;
  final int naoLidas;
  final bool isLoading;
  final bool hasMore;
  final int page;
  final bool aoVivo;
  final String? error;

  const NotificacoesState({
    this.itens = const [],
    this.naoLidas = 0,
    this.isLoading = false,
    this.hasMore = false,
    this.page = 1,
    this.aoVivo = false,
    this.error,
  });

  NotificacoesState copyWith({
    List<Notificacao>? itens,
    int? naoLidas,
    bool? isLoading,
    bool? hasMore,
    int? page,
    bool? aoVivo,
    String? error,
    bool clearError = false,
  }) =>
      NotificacoesState(
        itens: itens ?? this.itens,
        naoLidas: naoLidas ?? this.naoLidas,
        isLoading: isLoading ?? this.isLoading,
        hasMore: hasMore ?? this.hasMore,
        page: page ?? this.page,
        aoVivo: aoVivo ?? this.aoVivo,
        error: clearError ? null : (error ?? this.error),
      );
}

/// Central de notificações (D42): lista paginada, contador de não lidas e
/// atualização ao vivo pelo WebSocket `/ws/usuario` (ticket, IOT-003).
class NotificacoesNotifier extends StateNotifier<NotificacoesState> {
  final NotificacoesRepository _repo;
  final WebSocketClient? _ws;
  final void Function(Notificacao)? _aoReceber;
  final List<void Function()> _unsubs = [];

  NotificacoesNotifier({
    required NotificacoesRepository repository,
    WebSocketClient? ws,
    void Function(Notificacao)? aoReceber,
  })  : _repo = repository,
        _ws = ws,
        _aoReceber = aoReceber,
        super(const NotificacoesState()) {
    final w = _ws;
    if (w != null) {
      _unsubs.add(w.onMessage(_onFrame));
      _unsubs.add(w.onConnectionChange((c) {
        if (mounted) state = state.copyWith(aoVivo: c);
      }));
      w.connect('/usuario');
    }
  }

  Future<void> carregar() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final (itens, hasMore) = await _repo.listar(page: 1);
      final n = await _repo.contarNaoLidas();
      if (!mounted) return;
      state = state.copyWith(itens: itens, hasMore: hasMore, page: 1, naoLidas: n, isLoading: false);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: 'Não foi possível carregar as notificações.');
    }
  }

  Future<void> carregarMais() async {
    if (state.isLoading || !state.hasMore) return;
    final prox = state.page + 1;
    try {
      final (itens, hasMore) = await _repo.listar(page: prox);
      if (!mounted) return;
      final ids = state.itens.map((n) => n.id).toSet();
      state = state.copyWith(
        itens: [...state.itens, ...itens.where((n) => !ids.contains(n.id))],
        hasMore: hasMore,
        page: prox,
      );
    } catch (_) {}
  }

  void _onFrame(WSMessage msg) {
    if (msg.type != WSTipo.notificacao || !mounted) return;
    try {
      final n = Notificacao.fromJson(msg.data);
      if (state.itens.any((x) => x.id == n.id)) return;
      state = state.copyWith(itens: [n, ...state.itens], naoLidas: state.naoLidas + 1);
      _aoReceber?.call(n);
    } catch (e) {
      debugPrint('[Notificacoes] frame invalido: $e');
    }
  }

  /// Recebe uma notificação vinda de fora do WebSocket (testes).
  @visibleForTesting
  void receber(WSMessage msg) => _onFrame(msg);

  Future<void> marcarLida(Notificacao n) async {
    if (n.lida) return;
    final agora = DateTime.now();
    state = state.copyWith(
      itens: [for (final x in state.itens) x.id == n.id ? x.marcarLida(agora) : x],
      naoLidas: state.naoLidas > 0 ? state.naoLidas - 1 : 0,
    );
    try {
      await _repo.marcarLida(n.id);
    } catch (_) {
      // Sem rede: a central recarrega o estado real na próxima abertura.
    }
  }

  Future<void> marcarTodas() async {
    final agora = DateTime.now();
    state = state.copyWith(itens: [for (final x in state.itens) x.marcarLida(agora)], naoLidas: 0);
    try {
      await _repo.marcarTodas();
    } catch (_) {
      await carregar();
    }
  }

  @override
  void dispose() {
    for (final u in _unsubs) {
      u();
    }
    _ws?.dispose();
    super.dispose();
  }
}

/// Central de notificações do usuário logado. O AppShell observa o contador
/// (sino), o que mantém a conexão ao vivo aberta enquanto o app está aberto.
final notificacoesProvider =
    StateNotifierProvider.autoDispose<NotificacoesNotifier, NotificacoesState>((ref) {
  final logado = ref.watch(authNotifierProvider.select((s) => s.user != null));
  final repo = ref.watch(notificacoesRepositoryProvider);
  final notifier = NotificacoesNotifier(
    repository: repo,
    ws: logado ? ref.watch(webSocketClientFactoryProvider)() : null,
  );
  if (logado) notifier.carregar();
  return notifier;
});

/// Contador de não lidas (sino do AppShell).
final notificacoesNaoLidasProvider = Provider.autoDispose<int>((ref) {
  return ref.watch(notificacoesProvider.select((s) => s.naoLidas));
});
