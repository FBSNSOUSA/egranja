import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../di/providers.dart';
import '../sync/pendencias_sheet.dart';
import '../sync/sync_state.dart';
import '../theme/app_colors.dart';

/// Banner indicador de estado de conectividade e sincronizacao.
///
/// Observa via Riverpod os providers de conectividade e sincronizacao
/// para exibir/ocultar automaticamente um banner colorido:
/// - Laranja: dispositivo offline
/// - Azul: sincronizando ou com operacoes pendentes
/// - Oculto: online sem operacoes pendentes
///
/// Portado do componente React Native `OfflineIndicator.tsx`.
class OfflineIndicator extends ConsumerWidget {
  const OfflineIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connectivityAsync = ref.watch(connectivityProvider);
    final syncState = ref.watch(syncProvider);

    final isOnline = connectivityAsync.when(
      data: (online) => online,
      loading: () => true,
      error: (_, _) => true,
    );

    // Determinar estado visual
    final _BannerState bannerState;

    if (!isOnline) {
      bannerState = _BannerState(
        visible: true,
        color: AppColors.offline,
        icon: Icons.wifi_off_outlined,
        message: 'Sem conexão com a internet',
        hint: syncState.unsentCount > 0
            ? '${syncState.unsentCount} salvo(s) no aparelho; serão enviados quando a conexão voltar.'
            : 'Lotes e registros do dia ficam salvos no aparelho e são enviados quando a conexão voltar.',
      );
    } else if (syncState.isSyncing) {
      bannerState = _BannerState(
        visible: true,
        color: AppColors.syncing,
        icon: Icons.sync_outlined,
        message: 'Sincronizando dados…',
        hint: null,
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
        color: const Color(0xFF8F4A00), // âmbar queimado (contraste AA com branco)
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
      bannerState = _BannerState(
        visible: false,
        color: Colors.transparent,
        icon: Icons.check,
        message: '',
        hint: null,
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      height: bannerState.visible ? null : 0,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(),
      child: bannerState.visible
          ? Material(
              color: bannerState.color,
              child: InkWell(
                onTap: bannerState.rota != null
                    ? () => GoRouter.maybeOf(context)?.go(bannerState.rota!)
                    : (syncState.unsentCount > 0
                        ? () => showPendenciasSheet(context)
                        : null),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        bannerState.icon,
                        color: AppColors.white,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              bannerState.message,
                              style: const TextStyle(
                                color: AppColors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (bannerState.hint != null)
                              Text(
                                bannerState.hint!,
                                style: const TextStyle(
                                  color: AppColors.white,
                                  fontSize: 14,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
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
    this.rota,
  });

  final bool visible;
  final Color color;
  final IconData icon;
  final String message;
  final String? hint;

  /// Rota aberta ao tocar (no lugar da folha de pendências).
  final String? rota;
}
