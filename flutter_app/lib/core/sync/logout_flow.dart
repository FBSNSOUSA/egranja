import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/local_store.dart';
import '../di/provider_cache.dart';
import '../theme/app_colors.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import 'sync_state.dart';

/// Logout com pendências (D32, SYNC-011):
///
/// 1. com registros não enviados e rede, tenta enviar primeiro;
/// 2. se ainda sobrar algo, só sai com confirmação explícita de descarte
///    (caixa "entendo que serão perdidos" + botão de descartar);
/// 3. ao sair, apaga do aparelho os dados e a fila deste usuário, para o
///    próximo usuário do mesmo aparelho não ver nem enviar nada dele.
///
/// Devolve `true` se saiu.
Future<bool> sairComPendencias(
  BuildContext context,
  WidgetRef ref, {
  Duration envioTimeout = const Duration(seconds: 30),
  Duration bancoTimeout = const Duration(seconds: 3),
}) async {
  // Tudo lido antes do primeiro await: quem chama pode ser um widget que
  // some durante o fluxo (ex.: o drawer).
  final user = ref.read(currentUserIdProvider);
  final notifier = ref.read(syncProvider.notifier);
  final auth = ref.read(authNotifierProvider.notifier);
  final state = ref.read(syncProvider);
  final online = state.isOnline;
  LocalStore? store;
  try {
    store = ref.read(localStoreProvider);
  } catch (e) {
    debugPrint('[logout] banco local indisponível: $e');
  }

  Future<OutboxCounts> counts() async {
    if (user == null || store == null) {
      return OutboxCounts(pending: state.pendingCount, rejected: state.rejectedCount);
    }
    // O banco pode estar ocupado com uma página grande do pull (transação):
    // não prende o "Sair"; vale a contagem que a tela já observa da fila.
    final atual = OutboxCounts(pending: state.pendingCount, rejected: state.rejectedCount);
    try {
      return await store.counts(user).timeout(bancoTimeout, onTimeout: () => atual);
    } catch (e) {
      debugPrint('[logout] não foi possível ler a fila: $e');
      return OutboxCounts(pending: state.pendingCount, rejected: state.rejectedCount);
    }
  }

  var pendentes = await counts();
  if (pendentes.total > 0 && online && context.mounted) {
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('Enviando registros pendentes antes de sair…')),
          ],
        ),
      ),
    ));
    await notifier.triggerSync().timeout(envioTimeout, onTimeout: () => null);
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    pendentes = await counts();
  }

  if (pendentes.total > 0) {
    if (!context.mounted) return false;
    final descartar = await showDialog<bool>(
      context: context,
      builder: (_) => DescartarPendenciasDialog(quantidade: pendentes.total),
    );
    if (descartar != true) return false;
  }

  // Nada mais deste usuário é gravado (o pull em andamento para na próxima
  // página) e os dados dele saem do aparelho. Se o banco estiver ocupado, a
  // limpeza termina sozinha logo depois, sem segurar a saída (e o próximo
  // login apaga o que for de outro usuário, LGPD-007).
  notifier.parar();
  try {
    if (user != null && store != null) {
      await store.clearUser(user).timeout(bancoTimeout, onTimeout: () {
        debugPrint('[logout] limpeza dos dados locais continua em segundo plano');
      });
    }
  } catch (e) {
    debugPrint('[logout] falha ao limpar dados locais: $e');
  }
  await auth.logout();
  return true;
}

/// Confirmação explícita do descarte das pendências no logout.
class DescartarPendenciasDialog extends StatefulWidget {
  final int quantidade;

  const DescartarPendenciasDialog({super.key, required this.quantidade});

  @override
  State<DescartarPendenciasDialog> createState() => _DescartarPendenciasDialogState();
}

class _DescartarPendenciasDialogState extends State<DescartarPendenciasDialog> {
  bool _entendi = false;

  @override
  Widget build(BuildContext context) {
    final n = widget.quantidade;
    final registros = n == 1 ? '1 registro ainda não foi enviado' : '$n registros ainda não foram enviados';
    return AlertDialog(
      title: const Text('Registros não enviados'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$registros ao servidor. Se você sair agora, '
            '${n == 1 ? 'ele será APAGADO' : 'eles serão APAGADOS'} deste aparelho e não '
            'poderão ser recuperados.\n\nPara não perder nada, fique no app e tente '
            'enviar quando houver conexão.',
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const Key('logout_entendi_descarte'),
            contentPadding: EdgeInsets.zero,
            value: _entendi,
            onChanged: (v) => setState(() => _entendi = v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Entendo que esses registros serão perdidos'),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('logout_ficar'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Ficar no app'),
        ),
        FilledButton(
          key: const Key('logout_descartar_e_sair'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: _entendi ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Descartar e sair'),
        ),
      ],
    );
  }
}
