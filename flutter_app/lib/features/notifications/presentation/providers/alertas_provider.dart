import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/features/notifications/data/repositories/alertas_repository.dart';
import 'package:egranja_flutter/features/notifications/domain/entities/alerta.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/notificacoes_provider.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/push_provider.dart';

// ── Repositorio ─────────────────────────────────────────────────────────

/// Provider do [AlertasRepository].
final alertasRepositoryProvider = Provider<AlertasRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return AlertasRepository(apiClient: apiClient);
});

// ── Estado ──────────────────────────────────────────────────────────────

/// Estado imutavel da tela de alertas/notificacoes.
class AlertasState {
  final List<Alerta> alertas;
  final bool isLoading;
  final String? error;

  const AlertasState({
    this.alertas = const [],
    this.isLoading = false,
    this.error,
  });

  AlertasState copyWith({
    List<Alerta>? alertas,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return AlertasState(
      alertas: alertas ?? this.alertas,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }

  /// Total de alertas criticos.
  int get totalCriticos =>
      alertas.where((a) => a.prioridade == AlertaPrioridade.critica).length;

  /// Total de alertas altos.
  int get totalAltos =>
      alertas.where((a) => a.prioridade == AlertaPrioridade.alta).length;
}

// ── Notifier ────────────────────────────────────────────────────────────

/// Gerenciador de estado de alertas/notificacoes.
class AlertasNotifier extends StateNotifier<AlertasState> {
  final AlertasRepository _repository;

  AlertasNotifier({required AlertasRepository repository})
      : _repository = repository,
        super(const AlertasState());

  /// Busca todos os alertas do usuario.
  Future<void> fetchAlertas() async {
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final alertas = await _repository.fetchAlertas();
      if (!mounted) return;

      // Ordenar por prioridade: critica primeiro, depois alta, depois media
      alertas.sort((a, b) {
        final prioridadeOrder = {
          AlertaPrioridade.critica: 0,
          AlertaPrioridade.alta: 1,
          AlertaPrioridade.media: 2,
        };
        return (prioridadeOrder[a.prioridade] ?? 3)
            .compareTo(prioridadeOrder[b.prioridade] ?? 3);
      });

      state = state.copyWith(
        alertas: alertas,
        isLoading: false,
      );
    } catch (e) {
      debugPrint('[AlertasNotifier] Erro ao buscar alertas: $e');
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: mensagemDoErro(e),
      );
    }
  }

  /// Recarrega alertas (pull-to-refresh).
  Future<void> refresh() async {
    await fetchAlertas();
  }
}

// ── Provider principal ──────────────────────────────────────────────────

/// Provider do [AlertasNotifier] e seu [AlertasState].
final alertasProvider =
    StateNotifierProvider.autoDispose<AlertasNotifier, AlertasState>((ref) {
  ref.cacheForScreen();
  final repository = ref.watch(alertasRepositoryProvider);
  return AlertasNotifier(repository: repository);
});

/// Badge do sino no AppBar: notificações não lidas da central (D42).
///
/// Observar este provider mantém a central ao vivo (WebSocket /ws/usuario)
/// e a assinatura push do aparelho enquanto o app está aberto.
final alertasCountProvider = Provider.autoDispose<int>((ref) {
  ref.watch(pushAparelhoProvider);
  return ref.watch(notificacoesNaoLidasProvider);
});
