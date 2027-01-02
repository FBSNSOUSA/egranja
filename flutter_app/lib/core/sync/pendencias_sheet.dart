import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../database/local_store.dart';
import '../di/provider_cache.dart';
import '../theme/app_colors.dart';
import 'sync_entities.dart';
import 'sync_state.dart';

/// Rótulo pt-BR de uma entidade do sync.
String rotuloEntidade(String entity) => switch (entity) {
      SyncEntity.lote => 'Lote',
      SyncEntity.pesagem => 'Pesagem',
      SyncEntity.mortalidade => 'Mortalidade',
      SyncEntity.recebimentoRacao => 'Movimento de ração',
      SyncEntity.consumoRacao => 'Consumo de ração',
      SyncEntity.consumoAgua => 'Consumo de água',
      SyncEntity.ambiencia => 'Ambiência',
      SyncEntity.checklist => 'Checklist',
      SyncEntity.medicaoCloro => 'Medição de cloro',
      SyncEntity.higienizacaoCaixa => "Higienização da caixa d'água",
      SyncEntity.pontoPraga => 'Ponto de controle de pragas',
      SyncEntity.inspecaoPraga => 'Inspeção de pragas',
      SyncEntity.tarefa => 'Tarefa',
      SyncEntity.romaneio => 'Romaneio',
      SyncEntity.loteOrigem => 'Origem do lote',
      SyncEntity.loteRecebimento => 'Recebimento dos pintos',
      SyncEntity.vacinacao => 'Vacinação',
      SyncEntity.gta => 'GTA',
      SyncEntity.retiradaAves => 'Retirada de aves (consumo próprio)',
      SyncEntity.medicamento => 'Medicamento',
      SyncEntity.produtoQuimico => 'Produto químico',
      SyncEntity.acaoAmbiente => 'Ação no ambiente',
      SyncEntity.visitaTecnica => 'Visita técnica',
      SyncEntity.orientacaoTecnica => 'Orientação técnica',
      _ => entity,
    };

/// Texto do estado de uma operação da fila. [SYNC-006]
String descreverOperacao(OutboxOp op, {DateTime? now}) {
  if (op.status == OutboxStatus.rejected) {
    return 'Recusado pelo servidor: ${op.lastErrorMessage ?? op.lastErrorCode ?? 'sem detalhe'}';
  }
  final next = op.nextAttemptAt;
  if (next != null && next.isAfter(now ?? DateTime.now())) {
    return 'Falhou (${op.lastErrorMessage ?? 'sem conexão'}). Nova tentativa às '
        '${DateFormat('HH:mm').format(next.toLocal())}.';
  }
  return op.attempts == 0 ? 'Salvo no aparelho, aguardando envio.' : 'Aguardando reenvio.';
}

/// Observa a fila do usuário logado.
final outboxProvider = StreamProvider.autoDispose<List<OutboxOp>>((ref) {
  final user = ref.watch(currentUserIdProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(localStoreProvider).watchOutbox(user);
});

/// Abre a lista de pendências (enviar agora, ver erros, descartar).
Future<void> showPendenciasSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const SafeArea(top: false, child: FractionallySizedBox(heightFactor: 0.8, child: PendenciasSheet())),
  );
}

/// Lista das operações que ainda não chegaram ao servidor.
class PendenciasSheet extends ConsumerWidget {
  const PendenciasSheet({super.key});

  Future<void> _descartar(BuildContext context, WidgetRef ref, OutboxOp op) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Descartar registro?'),
        content: Text(
          '${rotuloEntidade(op.entity)} não será enviado ao servidor e sai deste aparelho. '
          'Esta ação não pode ser desfeita.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Manter')),
          FilledButton(
            key: const Key('pendencias_confirmar_descarte'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(syncProvider.notifier).discard(op.opId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ops = ref.watch(outboxProvider).valueOrNull ?? const <OutboxOp>[];
    final sync = ref.watch(syncProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Pendências de envio', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            ops.isEmpty
                ? 'Tudo enviado ao servidor.'
                : '${ops.length} ${ops.length == 1 ? 'registro ainda não chegou' : 'registros ainda não chegaram'} ao servidor. '
                    'Eles estão salvos neste aparelho.',
          ),
          if (sync.syncError != null) ...[
            const SizedBox(height: 8),
            Text(sync.syncError!, style: const TextStyle(color: AppColors.danger)),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('pendencias_enviar_agora'),
            onPressed: sync.isSyncing || !sync.isOnline || ops.isEmpty
                ? null
                : () => ref.read(syncProvider.notifier).triggerSync(),
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(sync.isSyncing
                ? 'Enviando…'
                : sync.isOnline
                    ? 'Enviar agora'
                    : 'Sem conexão'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: ops.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final op = ops[i];
                final rejected = op.status == OutboxStatus.rejected;
                return ListTile(
                  key: Key('pendencia_${op.opId}'),
                  leading: Icon(
                    rejected ? Icons.error_outline : Icons.schedule,
                    color: rejected ? AppColors.danger : AppColors.gray700,
                  ),
                  title: Text('${rotuloEntidade(op.entity)}'
                      '${op.action == 'delete' ? ' (exclusão)' : ''}'),
                  subtitle: Text(descreverOperacao(op)),
                  trailing: rejected
                      ? TextButton(
                          onPressed: () => _descartar(context, ref, op),
                          child: const Text('Descartar'),
                        )
                      : null,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
