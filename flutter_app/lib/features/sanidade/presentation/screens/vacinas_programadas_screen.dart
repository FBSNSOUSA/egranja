import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';

import '../../domain/entities/sanidade_models.dart';
import '../providers/sanidade_p2e_provider.dart';
import '../widgets/seletores.dart';

String _erro(Object e) {
  if (e is ServerException) return e.message;
  if (e is NetworkException) return e.message;
  return 'Erro inesperado. Tente novamente.';
}

/// Calendario de vacinas do lote, com lembretes enviados pelo servidor.
class VacinasProgramadasScreen extends StatelessWidget {
  const VacinasProgramadasScreen({super.key, this.loteId});

  final String? loteId;

  @override
  Widget build(BuildContext context) {
    return ComLoteSelecionado(
      loteId: loteId,
      builder: (context, id) =>
          VacinasProgramadasConteudo(key: ValueKey(id), loteId: id),
    );
  }
}

/// Conteudo da tela para um lote ja escolhido.
class VacinasProgramadasConteudo extends ConsumerWidget {
  const VacinasProgramadasConteudo({super.key, required this.loteId});

  final String loteId;

  void _snack(BuildContext c, String m) => ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _programar(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ProgramarDialog(loteId: loteId),
    );
    if (ok == true) ref.invalidate(vacinasProgramadasProvider(loteId));
  }

  Future<void> _cancelar(BuildContext context, WidgetRef ref, VacinaProgramada v) async {
    try {
      await ref.read(sanidadeP2eApiProvider).cancelar(loteId, v.id);
      ref.invalidate(vacinasProgramadasProvider(loteId));
    } catch (e) {
      if (context.mounted) _snack(context, _erro(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(vacinasProgramadasProvider(loteId));
    return lista.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => AppErrorWidget(
        message: _erro(e),
        onRetry: () => ref.invalidate(vacinasProgramadasProvider(loteId)),
      ),
      data: (itens) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(
            button: true,
            label: 'Programar vacina',
            child: FilledButton.icon(
              key: const Key('vacina_programar'),
              onPressed: () => _programar(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Programar vacina'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Você recebe um lembrete na véspera e no dia de cada vacina pendente.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          if (itens.isEmpty)
            const Text('Nenhuma vacina programada.', key: Key('vacinas_vazio'))
          else
            for (final v in itens)
              Card(
                child: ListTile(
                  key: Key('vacina_${v.id}'),
                  leading: const Icon(Icons.vaccines_outlined),
                  title: Text(v.vacina),
                  subtitle: Text(DateFormat('dd/MM/yyyy').format(v.dataPrevista)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    _Status(v),
                    if (v.pendente)
                      IconButton(
                        key: Key('vacina_cancelar_${v.id}'),
                        tooltip: 'Cancelar vacina',
                        icon: const Icon(Icons.close),
                        onPressed: () => _cancelar(context, ref, v),
                      ),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.v);

  final VacinaProgramada v;

  @override
  Widget build(BuildContext context) {
    final (texto, cor, fundo) = v.atrasada
        ? ('Atrasada', AppColors.danger, AppColors.dangerLight)
        : switch (v.status) {
            'aplicada' => ('Aplicada', AppColors.success, AppColors.successLight),
            'cancelada' => ('Cancelada', AppColors.gray700, AppColors.gray200),
            _ => ('Pendente', AppColors.warning, AppColors.warningLight),
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(12)),
      child: Text(texto,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cor)),
    );
  }
}

class _ProgramarDialog extends ConsumerStatefulWidget {
  const _ProgramarDialog({required this.loteId});

  final String loteId;

  @override
  ConsumerState<_ProgramarDialog> createState() => _ProgramarDialogState();
}

class _ProgramarDialogState extends ConsumerState<_ProgramarDialog> {
  final _vacina = TextEditingController();
  DateTime _data = DateTime.now();
  bool _enviando = false;
  String? _erroMsg;

  @override
  void dispose() {
    _vacina.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 120)),
    );
    if (d != null) setState(() => _data = d);
  }

  Future<void> _salvar() async {
    setState(() {
      _enviando = true;
      _erroMsg = null;
    });
    try {
      await ref.read(sanidadeP2eApiProvider).programar(
            widget.loteId,
            _vacina.text.trim(),
            DateFormat('yyyy-MM-dd').format(_data),
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _erroMsg = _erro(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Programar vacina'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('vacina_nome'),
            controller: _vacina,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Vacina', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('vacina_data'),
            onPressed: _escolherData,
            icon: const Icon(Icons.event),
            label: Text('Data: ${DateFormat('dd/MM/yyyy').format(_data)}'),
          ),
          if (_erroMsg != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_erroMsg!, style: TextStyle(color: AppColors.danger)),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _enviando ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('vacina_salvar'),
          onPressed: _enviando || _vacina.text.trim().isEmpty ? null : _salvar,
          child: const Text('Programar'),
        ),
      ],
    );
  }
}
