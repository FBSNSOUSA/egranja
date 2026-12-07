import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../di/providers.dart';
import '../sync/pendencias_sheet.dart';
import '../sync/sync_state.dart';
import '../theme/app_colors.dart';
import '../theme/granjex_tokens.dart';

/// Progresso do ciclo de sincronização em andamento: [atual] de [total]
/// registros da fila.
@immutable
class ProgressoSync {
  const ProgressoSync(this.atual, this.total);
  final int atual;
  final int total;

  @override
  bool operator ==(Object other) => other is ProgressoSync && other.atual == atual && other.total == total;

  @override
  int get hashCode => Object.hash(atual, total);
}

/// Guarda o tamanho da fila no início do ciclo para mostrar "3 de 8"
/// enquanto a fila esvazia (a contagem vem do aparelho, em tempo real).
class _ProgressoNotifier extends StateNotifier<ProgressoSync?> {
  _ProgressoNotifier() : super(null);
  int _total = 0;

  void atualizar(SyncState s) {
    if (!s.isSyncing) {
      _total = 0;
      state = null;
      return;
    }
    if (s.pendingCount > _total) _total = s.pendingCount;
    // Com um registro só, "1 de 1" não ajuda: só a mensagem.
    if (_total < 2) {
      state = null;
      return;
    }
    final enviados = _total - s.pendingCount;
    state = ProgressoSync(math.min(enviados + 1, _total), _total);
  }
}

/// Progresso do envio da fila (`null` quando não está enviando ou há só 1).
final progressoSyncProvider = StateNotifierProvider<_ProgressoNotifier, ProgressoSync?>((ref) {
  final n = _ProgressoNotifier();
  ref.listen<SyncState>(syncProvider, (_, s) => n.atualizar(s), fireImmediately: true);
  return n;
});

/// "Sincronizando dados…" ou "Sincronizando dados… 3 de 8".
String textoSincronizando(ProgressoSync? p) =>
    p == null ? 'Sincronizando dados…' : 'Sincronizando dados… ${p.atual} de ${p.total}';

/// Banner de conectividade e sincronização, observando os providers de
/// conectividade e sync:
/// - âmbar: sem internet (o que for anotado fica no aparelho);
/// - faixa verde-clara discreta: sincronizando, com progresso quando há fila;
/// - vermelho: registros recusados pelo servidor;
/// - azul: registros aguardando envio;
/// - oculto: online e sem nada na fila.
class OfflineIndicator extends ConsumerWidget {
  const OfflineIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connectivityAsync = ref.watch(connectivityProvider);
    final syncState = ref.watch(syncProvider);
    final progresso = ref.watch(progressoSyncProvider);

    final isOnline = connectivityAsync.when(data: (online) => online, loading: () => true, error: (_, _) => true);

    final _BannerState bannerState;

    if (!isOnline) {
      bannerState = _BannerState(
        visible: true,
        color: AppColors.offline,
        icon: Icons.wifi_off_outlined,
        message: 'Sem conexão com a internet',
        hint: syncState.unsentCount > 0
            ? '${syncState.unsentCount} ${syncState.unsentCount == 1 ? 'salvo' : 'salvos'} no aparelho; serão enviados quando a conexão voltar.'
            : 'Lotes e registros do dia ficam salvos no aparelho e são enviados quando a conexão voltar.',
      );
    } else if (syncState.isSyncing) {
      bannerState = _BannerState(
        visible: true,
        // sincronização de rotina: faixa clara da marca, sem gritar
        color: GranjexCores.verdeBroto,
        corTexto: GranjexCores.verdeMata,
        icon: Icons.sync_outlined,
        message: textoSincronizando(progresso),
        hint: null,
        discreto: true,
        progresso: progresso == null ? null : (progresso.atual - 1) / progresso.total,
      );
    } else if (syncState.rejectedCount > 0) {
      bannerState = _BannerState(
        visible: true,
        color: AppColors.danger,
        icon: Icons.error_outline,
        message: syncState.rejectedCount == 1
            ? '1 registro recusado pelo servidor'
            : '${syncState.rejectedCount} registros recusados pelo servidor',
        hint: 'Toque para revisar',
      );
    } else if (syncState.escritaBloqueada) {
      // Assinatura com escrita bloqueada: os registros ficam no aparelho.
      bannerState = _BannerState(
        visible: true,
        color: AppColors.warning,
        icon: Icons.lock_clock_outlined,
        message: syncState.blockedCount == 1
            ? '1 registro guardado no aparelho'
            : '${syncState.blockedCount} registros guardados no aparelho',
        hint: 'Serão enviados quando a assinatura for regularizada. Toque para ver seu plano.',
        rota: '/conta/plano',
      );
    } else if (syncState.pendingCount > 0) {
      bannerState = _BannerState(
        visible: true,
        color: AppColors.syncing,
        icon: Icons.cloud_upload_outlined,
        message: syncState.pendingCount == 1
            ? '1 registro aguardando envio'
            : '${syncState.pendingCount} registros aguardando envio',
        hint: syncState.syncError ?? 'Toque para ver ou enviar agora',
      );
    } else {
      bannerState = const _BannerState(
        visible: false,
        color: Colors.transparent,
        icon: Icons.check,
        message: '',
        hint: null,
      );
    }

    final s = bannerState;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      height: s.visible ? null : 0,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(),
      child: s.visible
          ? Material(
              color: s.color,
              child: InkWell(
                onTap: s.rota != null
                    ? () => GoRouter.maybeOf(context)?.go(s.rota!)
                    : (syncState.unsentCount > 0 ? () => showPendenciasSheet(context) : null),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: s.discreto ? 6 : 8),
                      child: Row(
                        children: [
                          Icon(s.icon, color: s.corTexto, size: s.discreto ? 18 : 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Semantics(
                              liveRegion: true,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    s.message,
                                    style: TextStyle(
                                      color: s.corTexto,
                                      fontSize: s.discreto ? 15 : 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (s.hint != null)
                                    Text(s.hint!, style: TextStyle(color: s.corTexto, fontSize: 14)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Barra fina de progresso do envio (só com fila de 2 ou mais).
                    if (s.progresso != null)
                      LinearProgressIndicator(
                        key: const Key('sync_progresso'),
                        value: s.progresso,
                        minHeight: 3,
                        color: s.corTexto,
                        backgroundColor: s.corTexto.withValues(alpha: 0.3),
                      ),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// Estado interno do banner.
class _BannerState {
  const _BannerState({
    required this.visible,
    required this.color,
    required this.icon,
    required this.message,
    required this.hint,
    this.corTexto = AppColors.white,
    this.discreto = false,
    this.progresso,
    this.rota,
  });

  /// Cor do ícone e do texto sobre [color].
  final Color corTexto;

  /// Rota aberta ao tocar (no lugar da folha de pendências).
  final String? rota;

  final bool visible;
  final Color color;
  final IconData icon;
  final String message;
  final String? hint;

  /// Faixa mais baixa (sincronização de rotina não deve gritar).
  final bool discreto;

  /// 0..1 do envio da fila.
  final double? progresso;
}
