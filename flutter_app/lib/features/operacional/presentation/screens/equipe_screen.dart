import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../data/operacional_api.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Papéis de colaborador (valor do servidor, rótulo e explicação pt-BR).
const Map<String, (String, String)> kPapeisColaborador = {
  'editor': ('Editor', 'Lê, escreve e conversa; vê o financeiro.'),
  'visualizador': ('Só consulta', 'Vê os dados, sem alterar nada.'),
  'operador': ('Operador', 'Registra o dia a dia e conclui tarefas; sem financeiro, IA ou configuração.'),
};

final _uuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

/// `true` se o texto é um UUID.
bool ehUuid(String s) => _uuid.hasMatch(s.trim());

/// Equipe da granja: colaboradores com o papel editor, visualizador ou
/// operador. Só o proprietário gerencia.
class EquipeScreen extends StatelessWidget {
  const EquipeScreen({super.key, this.granjaId});

  final String? granjaId;

  @override
  Widget build(BuildContext context) {
    return ComGranjaSelecionada(
      granjaId: granjaId,
      icone: Icons.groups_outlined,
      nivel: NivelEscrita.escrita,
      builder: (context, id) => EquipeConteudo(key: ValueKey(id), granjaId: id),
    );
  }
}

class EquipeConteudo extends ConsumerStatefulWidget {
  const EquipeConteudo({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<EquipeConteudo> createState() => _EquipeState();
}

class _EquipeState extends ConsumerState<EquipeConteudo> {
  final _usuario = TextEditingController();
  String _papel = 'operador';
  String? _erro;
  bool _salvando = false;

  @override
  void dispose() {
    _usuario.dispose();
    super.dispose();
  }

  Future<void> _adicionar() async {
    if (!ehUuid(_usuario.text)) {
      setState(() => _erro = 'Informe o código (UUID) do usuário.');
      return;
    }
    setState(() {
      _erro = null;
      _salvando = true;
    });
    try {
      await ref.read(operacionalApiProvider).adicionarColaborador(widget.granjaId, _usuario.text.trim(), _papel);
      _usuario.clear();
      ref.invalidate(colaboradoresProvider(widget.granjaId));
      if (mounted) mostrarSnack(context, 'Colaborador adicionado.');
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _remover(Map<String, dynamic> c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remover da equipe?'),
        content: Text('${c['usuario_nome']} perde o acesso à granja.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Manter')),
          FilledButton(key: const Key('equipe_confirmar_remocao'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Remover')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(operacionalApiProvider).removerColaborador(widget.granjaId, '${c['usuario_id']}');
      ref.invalidate(colaboradoresProvider(widget.granjaId));
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lista = ref.watch(colaboradoresProvider(widget.granjaId));
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecaoCard(
        titulo: 'Adicionar à equipe',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FormFieldWidget(key: const Key('equipe_usuario'), label: 'Código do usuário', controller: _usuario, error: _erro),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const Key('equipe_papel'),
            initialValue: _papel,
            decoration: const InputDecoration(labelText: 'Papel'),
            items: [for (final e in kPapeisColaborador.entries) DropdownMenuItem(value: e.key, child: Text(e.value.$1))],
            onChanged: (v) => setState(() => _papel = v ?? 'operador'),
          ),
          const SizedBox(height: 4),
          Text(kPapeisColaborador[_papel]!.$2, key: const Key('equipe_papel_descricao')),
          const SizedBox(height: 12),
          OpBotao(key: const Key('equipe_adicionar'), rotulo: 'Adicionar', icone: Icons.person_add_alt, carregando: _salvando, onPressed: _adicionar),
        ]),
      ),
      lista.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => AppErrorWidget(message: mensagemErro(e), onRetry: () => ref.invalidate(colaboradoresProvider(widget.granjaId))),
        data: (itens) => itens.isEmpty
            ? const EmptyState(icon: Icons.groups_outlined, titulo: 'Equipe vazia', descricao: 'Ninguém foi adicionado ainda.')
            : Column(children: [
                for (final c in itens)
                  Card(
                    key: Key('colab_${c['usuario_id']}'),
                    child: ListTile(
                      minTileHeight: 56,
                      leading: const Icon(Icons.person_outline),
                      title: Text('${c['usuario_nome']}'),
                      subtitle: Text(kPapeisColaborador['${c['permissao']}']?.$1 ?? '${c['permissao']}'),
                      trailing: IconButton(
                        key: Key('colab_remover_${c['usuario_id']}'),
                        tooltip: 'Remover colaborador',
                        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                        icon: const Icon(Icons.person_remove_outlined),
                        onPressed: () => _remover(c),
                      ),
                    ),
                  ),
              ]),
      ),
    ]);
  }
}
