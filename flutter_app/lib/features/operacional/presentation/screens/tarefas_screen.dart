import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/granja/presentation/providers/granja_provider.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Papel do usuário na granja (proprietario, editor, tecnico, visualizador,
/// operador). `null` enquanto carrega.
final papelNaGranjaProvider = FutureProvider.autoDispose.family<String?, String>((ref, granjaId) async {
  ref.scopeToUser();
  final g = await ref.watch(granjaRepositoryProvider).fetchGranjaById(granjaId);
  return g.permissao;
});

/// Quem pode criar, editar e excluir tarefas. O operador só conclui.
bool podeGerirTarefas(String? papel) => papel != 'operador' && papel != 'visualizador' && papel != 'tecnico';

/// Tarefas da equipe (L3): minhas e da equipe, com atraso destacado.
class TarefasScreen extends StatelessWidget {
  const TarefasScreen({super.key, this.granjaId});

  final String? granjaId;

  @override
  Widget build(BuildContext context) {
    return ComGranjaSelecionada(
      granjaId: granjaId,
      icone: Icons.task_alt_outlined,
      builder: (context, id) => TarefasConteudo(key: ValueKey(id), granjaId: id),
    );
  }
}

/// Atrasada = pendente com prazo vencido.
bool tarefaAtrasada(Map<String, dynamic> t, DateTime agora) {
  if (t['status'] != 'pendente') return false;
  final prazo = DateTime.tryParse('${t['prazo'] ?? ''}');
  return prazo != null && prazo.isBefore(agora);
}

class TarefasConteudo extends ConsumerStatefulWidget {
  const TarefasConteudo({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<TarefasConteudo> createState() => _TarefasState();
}

class _TarefasState extends ConsumerState<TarefasConteudo> {
  bool _minhas = true;

  Future<void> _nova() async {
    final r = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(top: false, child: _TarefaForm(granjaId: widget.granjaId)),
    );
    if (r == null) return;
    final repo = ref.read(syncedRecordsProvider);
    final reg = {'granja_id': widget.granjaId, 'status': 'pendente', ...r};
    await repo.save(entity: SyncEntity.tarefa, id: repo.newId(), record: reg, payload: reg);
    if (mounted) mostrarSnack(context, msgSalvoNoAparelho('Tarefa salva'));
  }

  /// Conclui: o payload é a tarefa inteira com `status = concluida` (o
  /// operador só consegue esse tipo de alteração).
  Future<void> _concluir(Map<String, dynamic> t) async {
    final repo = ref.read(syncedRecordsProvider);
    final base = {...t}..remove('sync_status');
    final reg = {...base, 'status': 'concluida', 'concluida_em': nowIsoUtc()};
    final payload = <String, dynamic>{
      'granja_id': widget.granjaId,
      'galpao_id': t['galpao_id'],
      'lote_id': t['lote_id'],
      'titulo': t['titulo'],
      'descricao': t['descricao'],
      'responsavel_id': t['responsavel_id'],
      'prazo': t['prazo'],
      'recorrencia': t['recorrencia'],
      'critica': t['critica'] ?? false,
      'status': 'concluida',
    };
    await repo.save(entity: SyncEntity.tarefa, id: '${t['id']}', record: reg, payload: payload);
    if (mounted) mostrarSnack(context, msgSalvoNoAparelho('Tarefa concluída'));
  }

  Future<void> _excluir(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir tarefa?'),
        content: Text('"${t['titulo']}" será removida da equipe.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Manter')),
          FilledButton(
            key: const Key('tarefa_confirmar_exclusao'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(syncedRecordsProvider).delete(SyncEntity.tarefa, '${t['id']}');
  }

  @override
  Widget build(BuildContext context) {
    final papel = ref.watch(papelNaGranjaProvider(widget.granjaId)).valueOrNull;
    final gerir = podeGerirTarefas(papel);
    final eu = ref.watch(currentUserIdProvider);
    final todas = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.tarefa, parentId: widget.granjaId, campoData: 'prazo')))
            .valueOrNull ??
        const <Map<String, dynamic>>[];
    final agora = DateTime.now();
    final lista = todas.where((t) => !_minhas || t['responsavel_id'] == eu).where((t) => t['status'] != 'cancelada').toList()
      ..sort((a, b) {
        final aa = tarefaAtrasada(a, agora), ab = tarefaAtrasada(b, agora);
        if (aa != ab) return aa ? -1 : 1;
        final pa = a['status'] == 'pendente', pb = b['status'] == 'pendente';
        if (pa != pb) return pa ? -1 : 1;
        return '${a['prazo'] ?? '9999'}'.compareTo('${b['prazo'] ?? '9999'}');
      });

    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: SegmentedButton<bool>(
              key: const Key('tarefas_escopo'),
              segments: const [
                ButtonSegment(value: true, label: Text('Minhas'), icon: Icon(Icons.person_outline)),
                ButtonSegment(value: false, label: Text('Equipe'), icon: Icon(Icons.groups_outlined)),
              ],
              selected: {_minhas},
              onSelectionChanged: (s) => setState(() => _minhas = s.first),
            ),
          ),
          if (gerir) ...[
            const SizedBox(width: 8),
            OpBotao(key: const Key('tarefa_nova'), rotulo: 'Nova', icone: Icons.add, onPressed: _nova),
          ],
        ]),
      ),
      if (!gerir)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Align(alignment: Alignment.centerLeft, child: Text('Seu papel permite concluir tarefas.')),
        ),
      Expanded(
        child: lista.isEmpty
            ? const EmptyState(icon: Icons.task_alt_outlined, titulo: 'Nenhuma tarefa', descricao: 'Não há tarefas para mostrar aqui.')
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: lista.length,
                itemBuilder: (_, i) {
                  final t = lista[i];
                  final atrasada = tarefaAtrasada(t, agora);
                  final concluida = t['status'] == 'concluida';
                  return Card(
                    key: Key('tarefa_${t['id']}'),
                    color: atrasada ? AppColors.dangerLight : null,
                    child: ListTile(
                      minTileHeight: 56,
                      leading: Icon(
                        concluida ? Icons.check_circle : (t['critica'] == true ? Icons.priority_high : Icons.radio_button_unchecked),
                        color: concluida ? AppColors.success : (atrasada ? AppColors.danger : null),
                      ),
                      title: Text('${t['titulo']}', style: TextStyle(decoration: concluida ? TextDecoration.lineThrough : null)),
                      subtitle: Text([
                        if (t['prazo'] != null) 'Prazo ${fmtDataHora(t['prazo'])}',
                        if (atrasada) 'ATRASADA',
                        if (t['critica'] == true) 'crítica',
                        if (t['recorrencia'] != null) 'recorrente',
                      ].join(' - ')),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        SyncBadge(status: t['sync_status'] as String?),
                        if (!concluida)
                          IconButton(
                            key: Key('tarefa_concluir_${t['id']}'),
                            tooltip: 'Concluir tarefa',
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: const Icon(Icons.check),
                            onPressed: () => _concluir(t),
                          ),
                        if (gerir)
                          IconButton(
                            key: Key('tarefa_excluir_${t['id']}'),
                            tooltip: 'Excluir tarefa',
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => _excluir(t),
                          ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

class _TarefaForm extends ConsumerStatefulWidget {
  const _TarefaForm({required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<_TarefaForm> createState() => _TarefaFormState();
}

class _TarefaFormState extends ConsumerState<_TarefaForm> {
  final _titulo = TextEditingController();
  final _desc = TextEditingController();
  DateTime? _prazo;
  String _rec = '';
  bool _critica = false;
  bool _paraMim = true;
  String? _galpao;
  String? _erro;

  @override
  void dispose() {
    _titulo.dispose();
    _desc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final galpoes = (ref.watch(galpoesLocaisProvider).valueOrNull ?? const <Map<String, dynamic>>[])
        .where((g) => g['granja_id'] == widget.granjaId);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Nova tarefa', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          FormFieldWidget(key: const Key('tarefa_titulo'), label: 'Título', controller: _titulo, required: true, error: _erro),
          const SizedBox(height: 12),
          FormFieldWidget(key: const Key('tarefa_descricao'), label: 'Descrição', controller: _desc, multiline: true, numberOfLines: 2),
          const SizedBox(height: 12),
          DropdownField(
            key: const Key('tarefa_galpao'),
            label: 'Galpão (opcional)',
            value: _galpao,
            options: [for (final g in galpoes) DropdownOption(value: '${g['id']}', label: '${g['nome']}')],
            onSelect: (o) => setState(() => _galpao = o.value),
          ),
          const SizedBox(height: 12),
          DatePickerField(key: const Key('tarefa_prazo'), label: 'Prazo', value: _prazo, minimumDate: DateTime.now(), onChange: (d) => setState(() => _prazo = d)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const Key('tarefa_recorrencia'),
            initialValue: _rec,
            decoration: const InputDecoration(labelText: 'Repetição'),
            items: const [
              DropdownMenuItem(value: '', child: Text('Não repete')),
              DropdownMenuItem(value: 'FREQ=DAILY', child: Text('Todo dia')),
              DropdownMenuItem(value: 'FREQ=WEEKLY', child: Text('Toda semana')),
              DropdownMenuItem(value: 'FREQ=MONTHLY', child: Text('Todo mês')),
            ],
            onChanged: (v) => setState(() => _rec = v ?? ''),
          ),
          SwitchListTile(
            key: const Key('tarefa_critica'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Tarefa crítica'),
            subtitle: const Text('Se vencer, o técnico é avisado.'),
            value: _critica,
            onChanged: (v) => setState(() => _critica = v),
          ),
          SwitchListTile(
            key: const Key('tarefa_para_mim'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Eu sou o responsável'),
            value: _paraMim,
            onChanged: (v) => setState(() => _paraMim = v),
          ),
          const SizedBox(height: 8),
          OpBotao(
            key: const Key('tarefa_salvar'),
            rotulo: 'Salvar tarefa',
            icone: Icons.save_outlined,
            onPressed: () {
              if (_titulo.text.trim().isEmpty) return setState(() => _erro = 'Informe o título');
              if (_rec.isNotEmpty && _prazo == null) return setState(() => _erro = 'Tarefa que se repete precisa de prazo');
              final prazo = _prazo == null ? null : DateTime(_prazo!.year, _prazo!.month, _prazo!.day, 23, 59).toUtc().toIso8601String();
              Navigator.pop(context, {
                'titulo': _titulo.text.trim(),
                'descricao': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
                'galpao_id': _galpao,
                'prazo': prazo,
                'recorrencia': _rec.isEmpty ? null : _rec,
                'critica': _critica,
                'responsavel_id': _paraMim ? ref.read(currentUserIdProvider) : null,
              });
            },
          ),
        ]),
      ),
    );
  }
}
