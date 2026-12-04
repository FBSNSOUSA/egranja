import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/admin_ia/data/admin_ia_repository.dart';
import 'package:egranja_flutter/features/admin_ia/domain/admin_ia_entities.dart';

/// Mensagem amigável para qualquer erro da API.
String mensagemErro(Object e) {
  if (e is ServerException) return e.message;
  if (e is NetworkException) return e.message;
  if (e is AuthException) return e.message;
  return 'Ocorreu um erro inesperado. Tente novamente.';
}

final adminIARepositoryProvider = Provider.autoDispose<AdminIARepository>(
  (ref) => AdminIARepository(ref.watch(apiClientProvider)),
);

final adaptadoresIAProvider =
    FutureProvider.autoDispose<List<AdaptadorIA>>((ref) {
  ref.cacheForScreen();
  return ref.watch(adminIARepositoryProvider).adaptadores();
});

final provedoresIAProvider =
    FutureProvider.autoDispose<List<ProvedorIA>>((ref) {
  ref.scopeToUser();
  return ref.watch(adminIARepositoryProvider).provedores();
});

final limiteDiarioIAProvider = FutureProvider.autoDispose<int>((ref) {
  ref.scopeToUser();
  return ref.watch(adminIARepositoryProvider).limiteDiario();
});

/// Mês do painel de uso (AAAA-MM; `null` = mês atual).
final usoIAProvider =
    FutureProvider.autoDispose.family<UsoIA, String?>((ref, mes) {
  ref.scopeToUser();
  return ref.watch(adminIARepositoryProvider).uso(mes: mes);
});

final auditoriaIAProvider =
    FutureProvider.autoDispose<List<AuditoriaIA>>((ref) async {
  ref.scopeToUser();
  final r = await ref.watch(adminIARepositoryProvider).auditoria();
  return r.data;
});

/// Estado da ordem de uso, com reordenação otimista.
class OrdemIANotifier extends StateNotifier<AsyncValue<OrdemIA>> {
  final AdminIARepository _repo;

  OrdemIANotifier(this._repo) : super(const AsyncValue.loading()) {
    carregar();
  }

  Future<void> carregar() async {
    state = const AsyncValue.loading();
    try {
      final o = await _repo.ordem();
      if (mounted) state = AsyncValue.data(o);
    } catch (e, st) {
      if (mounted) state = AsyncValue.error(e, st);
    }
  }

  /// Move um provedor na lista da [capacidade] e salva no servidor. Em caso
  /// de erro, volta à ordem anterior e relança para a tela avisar.
  Future<void> mover(String capacidade, int de, int para) async {
    final atual = state.valueOrNull;
    if (atual == null) return;
    final lista = [...(atual.ordem[capacidade] ?? const <ProvedorRef>[])];
    if (de < 0 || de >= lista.length) return;
    if (para > de) para -= 1; // semântica do ReorderableListView
    final item = lista.removeAt(de);
    lista.insert(para.clamp(0, lista.length), item);
    await _salvar(atual, capacidade, lista);
  }

  /// Inclui um provedor no fim da lista da capacidade.
  Future<void> incluir(String capacidade, ProvedorRef p) async {
    final atual = state.valueOrNull;
    if (atual == null) return;
    final lista = [...(atual.ordem[capacidade] ?? const <ProvedorRef>[])];
    if (lista.any((x) => x.id == p.id)) return;
    lista.add(p);
    await _salvar(atual, capacidade, lista);
  }

  /// Tira o provedor da lista da capacidade.
  Future<void> retirar(String capacidade, String id) async {
    final atual = state.valueOrNull;
    if (atual == null) return;
    final lista = [...(atual.ordem[capacidade] ?? const <ProvedorRef>[])]
      ..removeWhere((x) => x.id == id);
    await _salvar(atual, capacidade, lista);
  }

  Future<void> _salvar(
      OrdemIA atual, String capacidade, List<ProvedorRef> lista) async {
    state = AsyncValue.data(OrdemIA(
      escopoTipo: atual.escopoTipo,
      escopoId: atual.escopoId,
      ordem: {...atual.ordem, capacidade: lista},
      semProvedor: atual.semProvedor,
    ));
    try {
      final salvo =
          await _repo.salvarOrdem(capacidade, lista.map((e) => e.id).toList());
      if (mounted) state = AsyncValue.data(salvo);
    } catch (_) {
      if (mounted) state = AsyncValue.data(atual);
      rethrow;
    }
  }
}

final ordemIAProvider =
    StateNotifierProvider.autoDispose<OrdemIANotifier, AsyncValue<OrdemIA>>(
  (ref) {
    ref.scopeToUser();
    return OrdemIANotifier(ref.watch(adminIARepositoryProvider));
  },
);
