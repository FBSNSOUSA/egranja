import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';

import '../../data/operacional_api.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

final operadoresPinProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, granjaId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).operadoresComPin(granjaId);
});

final terminaisProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, galpaoId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).terminais(galpaoId);
});

/// PIN válido: 4 a 8 dígitos.
bool pinValido(String pin) => RegExp(r'^[0-9]{4,8}$').hasMatch(pin);

/// Administração do modo terminal: tablets do galpão (chave mostrada uma vez)
/// e PIN de cada operador. Só dono e editor chegam aqui (o servidor confere).
class TerminaisAdminScreen extends StatelessWidget {
  const TerminaisAdminScreen({super.key, this.galpaoId});

  final String? galpaoId;

  @override
  Widget build(BuildContext context) {
    return ComGalpaoSelecionado(
      galpaoId: galpaoId,
      icone: Icons.tablet_android,
      nivel: NivelEscrita.escrita,
      builder: (context, id, granjaId) => TerminaisAdminConteudo(key: ValueKey(id), galpaoId: id, granjaId: granjaId),
    );
  }
}

class TerminaisAdminConteudo extends ConsumerStatefulWidget {
  const TerminaisAdminConteudo({super.key, required this.galpaoId, required this.granjaId});

  final String galpaoId;
  final String granjaId;

  @override
  ConsumerState<TerminaisAdminConteudo> createState() => _AdminState();
}

class _AdminState extends ConsumerState<TerminaisAdminConteudo> {
  final _nome = TextEditingController();

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  Future<void> _criar() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      mostrarSnack(context, 'Dê um nome ao tablet (ex.: Tablet do galpão 1).', erro: true);
      return;
    }
    try {
      final r = await ref.read(operacionalApiProvider).criarTerminal(widget.galpaoId, nome);
      _nome.clear();
      ref.invalidate(terminaisProvider(widget.galpaoId));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Chave do tablet'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Guarde agora: a chave não será mostrada de novo.'),
            const SizedBox(height: 12),
            SelectableText('${r['chave']}', key: const Key('terminal_chave_gerada')),
          ]),
          actions: [
            TextButton(
              key: const Key('terminal_copiar_chave'),
              onPressed: () => Clipboard.setData(ClipboardData(text: '${r['chave']}')),
              child: const Text('Copiar'),
            ),
            FilledButton(key: const Key('terminal_chave_ok'), onPressed: () => Navigator.pop(ctx), child: const Text('Já guardei')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  Future<void> _revogar(Map<String, dynamic> t) async {
    try {
      await ref.read(operacionalApiProvider).revogarTerminal('${t['id']}');
      ref.invalidate(terminaisProvider(widget.galpaoId));
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  Future<void> _definirPin(Map<String, dynamic> o) async {
    final pin = await showDialog<String>(context: context, builder: (_) => _PinAdminDialog(nome: '${o['nome']}'));
    if (pin == null) return;
    try {
      await ref.read(operacionalApiProvider).definirPin(widget.granjaId, '${o['usuario_id']}', pin);
      ref.invalidate(operadoresPinProvider(widget.granjaId));
      if (mounted) mostrarSnack(context, 'PIN definido.');
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  Future<void> _removerPin(Map<String, dynamic> o) async {
    try {
      await ref.read(operacionalApiProvider).removerPin(widget.granjaId, '${o['usuario_id']}');
      ref.invalidate(operadoresPinProvider(widget.granjaId));
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final terminais = ref.watch(terminaisProvider(widget.galpaoId));
    final operadores = ref.watch(operadoresPinProvider(widget.granjaId));
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecaoCard(
        titulo: 'Tablets deste galpão',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FormFieldWidget(key: const Key('terminal_nome'), label: 'Nome do tablet', controller: _nome),
          const SizedBox(height: 12),
          OpBotao(key: const Key('terminal_criar'), rotulo: 'Cadastrar tablet', icone: Icons.add, onPressed: _criar),
          const SizedBox(height: 12),
          terminais.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => AppErrorWidget(message: mensagemErro(e), onRetry: () => ref.invalidate(terminaisProvider(widget.galpaoId))),
            data: (lista) => lista.isEmpty
                ? const Text('Nenhum tablet cadastrado.')
                : Column(children: [
                    for (final t in lista)
                      ListTile(
                        key: Key('terminal_${t['id']}'),
                        contentPadding: EdgeInsets.zero,
                        minTileHeight: 56,
                        leading: const Icon(Icons.tablet_android),
                        title: Text('${t['nome']}'),
                        subtitle: Text(t['revogado_em'] != null ? 'Revogado' : (t['ultimo_uso'] != null ? 'Último uso ${fmtDataHora(t['ultimo_uso'])}' : 'Nunca usado')),
                        trailing: t['revogado_em'] != null
                            ? null
                            : IconButton(
                                key: Key('terminal_revogar_${t['id']}'),
                                tooltip: 'Revogar tablet',
                                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                                icon: const Icon(Icons.block),
                                onPressed: () => _revogar(t),
                              ),
                      ),
                  ]),
          ),
        ]),
      ),
      SecaoCard(
        titulo: 'PIN dos operadores',
        child: operadores.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => AppErrorWidget(message: mensagemErro(e), onRetry: () => ref.invalidate(operadoresPinProvider(widget.granjaId))),
          data: (lista) => lista.isEmpty
              ? const Text('Nenhum colaborador na equipe. Adicione um operador em Equipe.')
              : Column(children: [
                  for (final o in lista)
                    ListTile(
                      key: Key('operador_${o['usuario_id']}'),
                      contentPadding: EdgeInsets.zero,
                      minTileHeight: 56,
                      title: Text('${o['nome']}'),
                      subtitle: Text('${const {'operador': 'Operador', 'editor': 'Editor', 'proprietario': 'Proprietário'}[o['permissao']] ?? o['permissao']} · ${o['tem_pin'] == true ? 'com PIN' : 'sem PIN'}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          key: Key('operador_pin_${o['usuario_id']}'),
                          tooltip: 'Definir PIN',
                          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                          icon: const Icon(Icons.pin_outlined),
                          onPressed: () => _definirPin(o),
                        ),
                        if (o['tem_pin'] == true)
                          IconButton(
                            key: Key('operador_sem_pin_${o['usuario_id']}'),
                            tooltip: 'Remover PIN',
                            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                            icon: const Icon(Icons.lock_reset),
                            onPressed: () => _removerPin(o),
                          ),
                      ]),
                    ),
                ]),
        ),
      ),
    ]);
  }
}

class _PinAdminDialog extends StatefulWidget {
  const _PinAdminDialog({required this.nome});

  final String nome;

  @override
  State<_PinAdminDialog> createState() => _PinAdminDialogState();
}

class _PinAdminDialogState extends State<_PinAdminDialog> {
  final _c = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('PIN de ${widget.nome}'),
      content: FormFieldWidget(
        key: const Key('pin_novo'),
        label: 'PIN (4 a 8 dígitos)',
        controller: _c,
        obscureText: true,
        keyboardType: NumericInput.integerKeyboard,
        inputFormatters: NumericInput.integer(),
        error: _erro,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('pin_novo_salvar'),
          onPressed: () {
            if (!pinValido(_c.text)) return setState(() => _erro = 'O PIN tem de 4 a 8 dígitos');
            Navigator.pop(context, _c.text);
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
