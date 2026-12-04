import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/notifications/domain/entities/notificacao.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/notificacoes_provider.dart';

/// Central de notificações (D42): lista ao vivo, marcar como lida e abrir a
/// tela de origem ao tocar.
class CentralNotificacoesView extends ConsumerWidget {
  const CentralNotificacoesView({super.key});

  static IconData iconeDe(String tipo) {
    switch (tipo) {
      case 'alerta_iot':
      case 'sensor_offline':
        return Icons.sensors;
      case 'alerta_clima':
        return Icons.thunderstorm_outlined;
      case 'alerta_zootecnico':
        return Icons.warning_amber_rounded;
      case 'chat_mensagem':
      case 'chat_solicitacao':
        return Icons.chat_bubble_outline;
      case 'sanidade':
        return Icons.vaccines_outlined;
      default:
        return Icons.notifications_none;
    }
  }

  static Color corDe(String prioridade) {
    switch (prioridade) {
      case 'critica':
        return AppColors.danger;
      case 'alta':
        return AppColors.warning;
      default:
        return AppColors.primary;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(notificacoesProvider);
    final notifier = ref.read(notificacoesProvider.notifier);
    final fmt = DateFormat('dd/MM HH:mm');

    if (st.isLoading && st.itens.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (st.error != null && st.itens.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(st.error!),
          const SizedBox(height: 12),
          FilledButton(onPressed: notifier.carregar, child: const Text('Tentar novamente')),
        ]),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Icon(st.aoVivo ? Icons.circle : Icons.circle_outlined,
                  size: 10, color: st.aoVivo ? AppColors.primary : AppColors.gray400),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  st.naoLidas == 0 ? 'Tudo lido' : '${st.naoLidas} não lida${st.naoLidas == 1 ? '' : 's'}',
                  key: const Key('notificacoes_contador'),
                ),
              ),
              TextButton(
                key: const Key('marcar_todas_lidas'),
                onPressed: st.naoLidas == 0 ? null : notifier.marcarTodas,
                child: const Text('Marcar todas como lidas'),
              ),
            ],
          ),
        ),
        Expanded(
          child: st.itens.isEmpty
              ? const Center(child: Text('Nenhuma notificação por enquanto.'))
              : RefreshIndicator(
                  onRefresh: notifier.carregar,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.pixels >= n.metrics.maxScrollExtent - 200) notifier.carregarMais();
                      return false;
                    },
                    child: ListView.separated(
                      itemCount: st.itens.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final n = st.itens[i];
                        return _ItemNotificacao(
                          n: n,
                          data: fmt.format(n.createdAt),
                          onTap: () {
                            notifier.marcarLida(n);
                            final rota = n.rota;
                            if (rota != null) context.push(rota);
                          },
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _ItemNotificacao extends StatelessWidget {
  const _ItemNotificacao({required this.n, required this.data, required this.onTap});
  final Notificacao n;
  final String data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cor = CentralNotificacoesView.corDe(n.prioridade);
    return Semantics(
      button: true,
      label: '${n.lida ? '' : 'Não lida. '}${n.titulo}. ${n.corpo}',
      child: ListTile(
        key: Key('notificacao_${n.id}'),
        minVerticalPadding: 12,
        leading: CircleAvatar(
          backgroundColor: cor.withValues(alpha: 0.12),
          child: Icon(CentralNotificacoesView.iconeDe(n.tipo), color: cor),
        ),
        title: Text(n.titulo, style: TextStyle(fontWeight: n.lida ? FontWeight.w400 : FontWeight.w700)),
        subtitle: Text('${n.corpo}\n$data', maxLines: 3, overflow: TextOverflow.ellipsis),
        isThreeLine: true,
        trailing: n.lida ? null : Icon(Icons.circle, size: 10, color: cor),
        onTap: onTap,
      ),
    );
  }
}
