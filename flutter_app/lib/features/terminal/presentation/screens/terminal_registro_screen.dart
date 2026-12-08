import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/sync/logout_flow.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/operacional/domain/regras_operacionais.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/op_widgets.dart';

import '../providers/terminal_provider.dart';
import '../widgets/teclado_numerico.dart';

/// Causas de mortalidade mais comuns, usadas no terminal (os códigos são os
/// da lista única do servidor, D25). Sem rede não há como buscar a lista.
const List<(String, String)> kCausasTerminal = [
  ('Indefinida', 'Não sei'),
  ('Morte Subita', 'Morte súbita'),
  ('Problemas Locomotores', 'Pernas'),
  ('Esmagamento', 'Esmagamento'),
  ('Refugo', 'Refugo'),
  ('Outra', 'Outra'),
];

/// Registro diário simplificado do tablet (L7): botões grandes, teclado
/// numérico próprio e gravação no aparelho (Drift + sync), então funciona
/// sem rede.
class TerminalRegistroScreen extends ConsumerWidget {
  const TerminalRegistroScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctx = ref.watch(terminalContextoProvider);
    final sync = ref.watch(syncProvider);
    final estreito = MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      appBar: AppBar(
        // Galpão em cima, operador embaixo: cabe no celular sem cortar.
        title: ctx.maybeWhen(
          data: (c) => Column(
            key: const Key('terminal_titulo'),
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${c?['galpao_nome'] ?? 'Galpão'}', overflow: TextOverflow.ellipsis),
              if (((c?['operador'] as Map?)?['nome'] ?? '').toString().isNotEmpty)
                Text(
                  '${(c?['operador'] as Map?)?['nome']}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.white70),
                ),
            ],
          ),
          orElse: () => const Text('Terminal'),
        ),
        actions: [
          Semantics(
            label: sync.pendingCount > 0 ? '${sync.pendingCount} registros aguardando envio' : 'Tudo enviado',
            child: Padding(
              key: const Key('terminal_sync'),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(sync.pendingCount > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
                    size: 20, color: Colors.white),
                if (sync.pendingCount > 0 || !estreito) ...[
                  const SizedBox(width: 4),
                  Text(sync.pendingCount > 0 ? '${sync.pendingCount} a enviar' : 'Enviado',
                      style: const TextStyle(color: Colors.white, fontSize: 14)),
                ],
              ]),
            ),
          ),
          estreito
              ? IconButton(
                  key: const Key('terminal_sair'),
                  tooltip: 'Trocar operador',
                  onPressed: () => sairComPendencias(context, ref),
                  icon: const Icon(Icons.logout, color: Colors.white),
                )
              : TextButton.icon(
                  key: const Key('terminal_sair'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () => sairComPendencias(context, ref),
                  icon: const Icon(Icons.logout),
                  label: const Text('Trocar operador'),
                ),
          const SizedBox(width: 4),
        ],
      ),
      body: ctx.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(mensagemDoErro(e))),
        data: (c) => c == null
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Sem dados deste galpão no aparelho. Conecte à internet uma vez.')))
            : _Painel(contexto: c),
      ),
    );
  }
}

class _Painel extends ConsumerWidget {
  const _Painel({required this.contexto});

  final Map<String, dynamic> contexto;

  String get _galpaoId => '${contexto['galpao_id']}';
  String? get _loteId => (contexto['lote_ativo'] as Map?)?['id'] as String?;

  Future<void> _salvar(BuildContext context, WidgetRef ref, String entity, Map<String, dynamic> payload, String mensagem) async {
    final repo = ref.read(syncedRecordsProvider);
    await repo.save(entity: entity, id: repo.newId(), record: {...payload, 'created_at': nowIsoUtc()}, payload: payload);
    if (context.mounted) mostrarSnack(context, msgSalvoNoAparelho(mensagem));
  }

  Future<void> _mortalidade(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<({double valor, String extra})>(
      context: context,
      builder: (_) => const _EntradaDialog(titulo: 'Aves mortas', unidade: 'aves', casas: 0, opcoes: kCausasTerminal, opcaoPadrao: 'Indefinida'),
    );
    if (r == null || !context.mounted) return;
    await _salvar(context, ref, SyncEntity.mortalidade,
        {'lote_id': _loteId, 'data': hojeIso(), 'quantidade': r.valor.round(), 'causa': r.extra}, 'Mortalidade salva');
  }

  Future<void> _racao(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<({double valor, String extra})>(
      context: context,
      builder: (_) => const _EntradaDialog(titulo: 'Ração consumida hoje', unidade: 'kg', casas: 1),
    );
    if (r == null || !context.mounted) return;
    await _salvar(context, ref, SyncEntity.consumoRacao, {'lote_id': _loteId, 'data': hojeIso(), 'quantidade_kg': r.valor}, 'Consumo de ração salvo');
  }

  Future<void> _agua(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<({double valor, String extra})>(
      context: context,
      builder: (_) => const _EntradaDialog(titulo: 'Água consumida hoje', unidade: 'litros', casas: 0),
    );
    if (r == null || !context.mounted) return;
    await _salvar(context, ref, SyncEntity.consumoAgua, {'lote_id': _loteId, 'data': hojeIso(), 'quantidade_litros': r.valor}, 'Consumo de água salvo');
  }

  Future<void> _cloro(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<({double valor, String extra})>(
      context: context,
      builder: (_) => const _EntradaDialog(
        titulo: 'Cloro medido',
        unidade: 'ppm',
        casas: 2,
        opcoes: [('caixa', 'Caixa'), ('ponta_linha', 'Ponta de linha')],
        opcaoPadrao: 'caixa',
        semaforo: true,
      ),
    );
    if (r == null || !context.mounted) return;
    await _salvar(context, ref, SyncEntity.medicaoCloro,
        {'galpao_id': _galpaoId, 'ponto': r.extra, 'ppm': r.valor, 'medido_em': nowIsoUtc(), 'origem': 'manual'}, 'Medição de cloro salva');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final temLote = _loteId != null;
    final lote = contexto['lote_ativo'] as Map?;
    // No celular, dois botões por linha ocupando a largura; no tablet, 260 px.
    final larguraTela = MediaQuery.sizeOf(context).width;
    final larguraTile = larguraTela < 600 ? (larguraTela - 48 - 16) / 2 : 260.0;
    Widget tile(String chave, String rotulo, IconData icone, Future<void> Function() acao, {bool precisaLote = true}) {
      final ativo = !precisaLote || temLote;
      return Semantics(
        button: true,
        enabled: ativo,
        label: rotulo,
        child: SizedBox(
          width: larguraTile,
          height: 140,
          child: FilledButton(
            key: Key(chave),
            onPressed: ativo ? acao : null,
            style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icone, size: 48),
              const SizedBox(height: 8),
              // Reduz a fonte em vez de quebrar a palavra no meio ("Mortalida/de").
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(rotulo, maxLines: 1, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
        ),
      );
    }

    final tarefas = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.tarefa, parentId: '${contexto['granja_id']}', campoData: 'prazo')))
            .valueOrNull ??
        const <Map<String, dynamic>>[];
    final pendentes = tarefas.where((t) => t['status'] == 'pendente' && (t['galpao_id'] == null || t['galpao_id'] == _galpaoId)).toList();

    return ListView(padding: const EdgeInsets.all(24), children: [
      if (!temLote)
        const Card(
          color: AppColors.warningLight,
          child: Padding(padding: EdgeInsets.all(16), child: Text('Este galpão não tem lote ativo. Só a medição de cloro está liberada.')),
        )
      else
        Text('Lote com ${NumberUtils.formatInt((lote?['quantidade'] as num?) ?? 0)} aves, ${lote?['idade_dias'] ?? '-'} dias de vida.',
            style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 16),
      Wrap(spacing: 16, runSpacing: 16, children: [
        tile('terminal_mortalidade', 'Mortalidade', Icons.heart_broken_outlined, () => _mortalidade(context, ref)),
        tile('terminal_racao', 'Ração', Icons.grain, () => _racao(context, ref)),
        tile('terminal_agua', 'Água', Icons.water_drop_outlined, () => _agua(context, ref)),
        tile('terminal_cloro', 'Cloro', Icons.science_outlined, () => _cloro(context, ref), precisaLote: false),
      ]),
      const SizedBox(height: 24),
      Text('Tarefas de hoje', style: Theme.of(context).textTheme.titleMedium),
      if (pendentes.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Nenhuma tarefa pendente.')),
      for (final t in pendentes)
        Card(
          key: Key('terminal_tarefa_${t['id']}'),
          child: ListTile(
            minTileHeight: 72,
            title: Text('${t['titulo']}', style: const TextStyle(fontSize: 18)),
            trailing: SizedBox(
              height: 56,
              child: FilledButton.icon(
                key: Key('terminal_concluir_${t['id']}'),
                onPressed: () async {
                  final repo = ref.read(syncedRecordsProvider);
                  final base = {...t}..remove('sync_status');
                  await repo.save(
                    entity: SyncEntity.tarefa,
                    id: '${t['id']}',
                    record: {...base, 'status': 'concluida', 'concluida_em': nowIsoUtc()},
                    payload: {
                      'granja_id': t['granja_id'],
                      'galpao_id': t['galpao_id'],
                      'lote_id': t['lote_id'],
                      'titulo': t['titulo'],
                      'descricao': t['descricao'],
                      'responsavel_id': t['responsavel_id'],
                      'prazo': t['prazo'],
                      'recorrencia': t['recorrencia'],
                      'critica': t['critica'] ?? false,
                      'status': 'concluida',
                    },
                  );
                  if (context.mounted) mostrarSnack(context, msgSalvoNoAparelho('Tarefa concluída'));
                },
                icon: const Icon(Icons.check),
                label: const Text('Concluir'),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Entrada numérica em tela cheia de botões grandes, com opções (causa ou
/// ponto) e, no cloro, o semáforo ao vivo.
class _EntradaDialog extends StatefulWidget {
  const _EntradaDialog({
    required this.titulo,
    required this.unidade,
    required this.casas,
    this.opcoes = const [],
    this.opcaoPadrao,
    this.semaforo = false,
  });

  final String titulo;
  final String unidade;
  final int casas;
  final List<(String, String)> opcoes;
  final String? opcaoPadrao;
  final bool semaforo;

  @override
  State<_EntradaDialog> createState() => _EntradaDialogState();
}

class _EntradaDialogState extends State<_EntradaDialog> {
  String _texto = '';
  late String _opcao = widget.opcaoPadrao ?? '';

  @override
  Widget build(BuildContext context) {
    final valor = valorDoTeclado(_texto);
    return AlertDialog(
      title: Text('${widget.titulo} (${widget.unidade})'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.opcoes.isNotEmpty)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in widget.opcoes)
                ChoiceChip(
                  key: Key('opcao_${o.$1}'),
                  label: Text(o.$2, style: const TextStyle(fontSize: 16)),
                  selected: _opcao == o.$1,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => setState(() => _opcao = o.$1),
                ),
            ]),
          if (widget.opcoes.isNotEmpty) const SizedBox(height: 12),
          TecladoNumerico(valor: _texto, casasDecimais: widget.casas, onChanged: (v) => setState(() => _texto = v)),
          if (widget.semaforo && valor != null) ...[const SizedBox(height: 8), SemaforoChip(semaforo: semaforoCloro(valor))],
        ]),
      ),
      actions: [
        TextButton(key: const Key('entrada_cancelar'), onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('entrada_salvar'),
          style: FilledButton.styleFrom(minimumSize: const Size(120, 56)),
          onPressed: valor == null || valor <= 0 && !widget.semaforo ? null : () => Navigator.pop(context, (valor: valor, extra: _opcao)),
          child: const Text('Registrar'),
        ),
      ],
    );
  }
}
