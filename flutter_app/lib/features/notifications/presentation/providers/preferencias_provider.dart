import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/notifications/data/repositories/notificacoes_repository.dart';
import 'package:egranja_flutter/features/notifications/domain/entities/notificacao.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/notificacoes_provider.dart';

class PreferenciasState {
  final List<PreferenciaNotificacao> preferencias;
  final bool pushDisponivel;
  final bool emailDisponivel;
  final bool carregando;
  final bool salvando;
  final String? erro;

  const PreferenciasState({
    this.preferencias = const [],
    this.pushDisponivel = false,
    this.emailDisponivel = false,
    this.carregando = false,
    this.salvando = false,
    this.erro,
  });

  PreferenciasState copyWith({
    List<PreferenciaNotificacao>? preferencias,
    bool? pushDisponivel,
    bool? emailDisponivel,
    bool? carregando,
    bool? salvando,
    String? erro,
    bool limparErro = false,
  }) =>
      PreferenciasState(
        preferencias: preferencias ?? this.preferencias,
        pushDisponivel: pushDisponivel ?? this.pushDisponivel,
        emailDisponivel: emailDisponivel ?? this.emailDisponivel,
        carregando: carregando ?? this.carregando,
        salvando: salvando ?? this.salvando,
        erro: limparErro ? null : (erro ?? this.erro),
      );
}

/// Preferências de canal por tipo (servidor). Cada mudança é salva na hora;
/// se o servidor recusar, volta ao valor anterior.
class PreferenciasNotifier extends StateNotifier<PreferenciasState> {
  final NotificacoesRepository _repo;

  PreferenciasNotifier(this._repo) : super(const PreferenciasState());

  void _aplicar(PreferenciasResposta r) {
    state = state.copyWith(
      preferencias: r.preferencias,
      pushDisponivel: r.pushDisponivel,
      emailDisponivel: r.emailDisponivel,
    );
  }

  Future<void> carregar() async {
    state = state.copyWith(carregando: true, limparErro: true);
    try {
      final r = await _repo.preferencias();
      if (!mounted) return;
      _aplicar(r);
      state = state.copyWith(carregando: false);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(carregando: false, erro: 'Não foi possível carregar as preferências.');
    }
  }

  Future<void> alterar(String tipo, {bool? push, bool? email}) async {
    final antes = state.preferencias;
    final novo = [
      for (final p in antes) p.tipo == tipo ? p.copyWith(push: push, email: email) : p,
    ];
    state = state.copyWith(preferencias: novo, salvando: true, limparErro: true);
    try {
      final r = await _repo.salvarPreferencias(novo.where((p) => p.tipo == tipo).toList());
      if (!mounted) return;
      _aplicar(r);
      state = state.copyWith(salvando: false);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(preferencias: antes, salvando: false, erro: 'Não foi possível salvar. Tente de novo.');
    }
  }
}

final preferenciasNotificacaoProvider =
    StateNotifierProvider.autoDispose<PreferenciasNotifier, PreferenciasState>((ref) {
  return PreferenciasNotifier(ref.watch(notificacoesRepositoryProvider))..carregar();
});
