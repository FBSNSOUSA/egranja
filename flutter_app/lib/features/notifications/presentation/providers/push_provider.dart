import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/notifications/data/push/notificacao_local.dart';
import 'package:egranja_flutter/features/notifications/data/push/ntfy_subscriber.dart';
import 'package:egranja_flutter/features/notifications/data/repositories/notificacoes_repository.dart';
import 'package:egranja_flutter/features/notifications/domain/entities/notificacao.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/notificacoes_provider.dart';

/// Guarda se o push foi ativado neste aparelho (substituível nos testes).
abstract class PushFlagStore {
  Future<bool> ativo();
  Future<void> salvar(bool ativo);
}

class SecurePushFlagStore implements PushFlagStore {
  static const _key = 'egr_push_ativo';
  final FlutterSecureStorage _s;
  SecurePushFlagStore([FlutterSecureStorage? s]) : _s = s ?? const FlutterSecureStorage();

  @override
  Future<bool> ativo() async {
    try {
      return (await _s.read(key: _key)) == '1';
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> salvar(bool ativo) async {
    try {
      await _s.write(key: _key, value: ativo ? '1' : '0');
    } catch (_) {}
  }
}

final pushFlagStoreProvider = Provider<PushFlagStore>((_) => SecurePushFlagStore());

class PushAparelhoState {
  final bool ativo;
  final bool carregando;
  final AssinaturaPush? assinatura;
  final String? erro;

  const PushAparelhoState({this.ativo = false, this.carregando = false, this.assinatura, this.erro});

  PushAparelhoState copyWith({bool? ativo, bool? carregando, AssinaturaPush? assinatura, String? erro, bool limparErro = false, bool limparAssinatura = false}) =>
      PushAparelhoState(
        ativo: ativo ?? this.ativo,
        carregando: carregando ?? this.carregando,
        assinatura: limparAssinatura ? null : (assinatura ?? this.assinatura),
        erro: limparErro ? null : (erro ?? this.erro),
      );
}

/// Push deste aparelho via ntfy (D42). Ativar pede ao backend um token
/// só-leitura do tópico do usuário e assina; desativar revoga no servidor.
class PushAparelhoNotifier extends StateNotifier<PushAparelhoState> {
  final NotificacoesRepository _repo;
  final PushFlagStore _flag;
  final NtfySubscriber _sub;
  final void Function(PushRecebido) _aoReceber;

  PushAparelhoNotifier({
    required NotificacoesRepository repository,
    required PushFlagStore flag,
    NtfySubscriber? subscriber,
    void Function(PushRecebido)? aoReceber,
  })  : _repo = repository,
        _flag = flag,
        _sub = subscriber ?? NtfySubscriber(),
        _aoReceber = aoReceber ?? ((p) => mostrarNotificacaoLocal(p.titulo, p.corpo)),
        super(const PushAparelhoState());

  /// Retoma a assinatura se o usuário tinha ativado neste aparelho.
  Future<void> restaurar() async {
    if (await _flag.ativo()) await ativar(pedirPermissao: false);
  }

  Future<void> ativar({bool pedirPermissao = true}) async {
    state = state.copyWith(carregando: true, limparErro: true);
    try {
      if (pedirPermissao && kIsWeb) await pedirPermissaoNotificacao();
      final a = await _repo.assinarPush();
      if (!mounted) return;
      _sub.iniciar(a, _aoReceber);
      await _flag.salvar(true);
      state = state.copyWith(ativo: true, carregando: false, assinatura: a);
    } on ServerException catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        ativo: false,
        carregando: false,
        erro: e.statusCode == 501 ? 'Push não está configurado neste servidor.' : e.message,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(ativo: false, carregando: false, erro: 'Não foi possível ativar o push agora.');
    }
  }

  Future<void> desativar() async {
    _sub.parar();
    await _flag.salvar(false);
    state = state.copyWith(ativo: false, carregando: true, limparAssinatura: true, limparErro: true);
    try {
      await _repo.revogarPush();
    } catch (_) {}
    if (mounted) state = state.copyWith(carregando: false);
  }

  @override
  void dispose() {
    _sub.parar();
    super.dispose();
  }
}

final pushAparelhoProvider =
    StateNotifierProvider.autoDispose<PushAparelhoNotifier, PushAparelhoState>((ref) {
  final logado = ref.watch(authNotifierProvider.select((s) => s.user != null));
  final n = PushAparelhoNotifier(
    repository: ref.watch(notificacoesRepositoryProvider),
    flag: ref.watch(pushFlagStoreProvider),
  );
  if (logado) n.restaurar();
  return n;
});
