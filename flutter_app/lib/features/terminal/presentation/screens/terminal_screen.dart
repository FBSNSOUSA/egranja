import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/op_widgets.dart';

import '../../data/terminal_api.dart';
import '../providers/terminal_provider.dart';
import '../widgets/teclado_numerico.dart';

/// Entrada do modo terminal (L7): o tablet fica no galpão, o operador toca no
/// próprio nome e digita o PIN. O PIN é conferido no servidor (precisa de
/// rede); o registro do dia, depois, funciona offline.
class TerminalScreen extends ConsumerStatefulWidget {
  const TerminalScreen({super.key});

  @override
  ConsumerState<TerminalScreen> createState() => _TerminalState();
}

class _TerminalState extends ConsumerState<TerminalScreen> {
  final _chave = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _chave.dispose();
    super.dispose();
  }

  Future<void> _guardarChave() async {
    final c = _chave.text.trim();
    if (c.length < 16) {
      setState(() => _erro = 'Cole a chave completa que o proprietário gerou para este tablet.');
      return;
    }
    await ref.read(secureStorageProvider).saveTerminalKey(c);
    _chave.clear();
    setState(() => _erro = null);
    ref.invalidate(terminalChaveProvider);
  }

  Future<void> _esquecer() async {
    await ref.read(secureStorageProvider).clearTerminalKey();
    ref.invalidate(terminalChaveProvider);
  }

  Future<void> _entrar(String chave, OperadorTerminal op) async {
    final pin = await showDialog<String>(context: context, builder: (_) => _PinDialog(nome: op.nome));
    if (pin == null || !mounted) return;
    try {
      final r = await ref.read(terminalApiProvider).login(chave, op.usuarioId, pin);
      ref.read(authNotifierProvider.notifier).entrarComoTerminal(r.usuario);
      ref.invalidate(terminalContextoProvider);
      if (mounted) context.go('/terminal/registro');
    } on ServerException catch (e) {
      if (mounted) mostrarSnack(context, e.message, erro: true);
    } on AuthException catch (e) {
      if (mounted) mostrarSnack(context, e.message, erro: true);
    } on NetworkException catch (e) {
      if (mounted) mostrarSnack(context, 'Sem conexão: ${e.message} O PIN só é conferido com internet.', erro: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chave = ref.watch(terminalChaveProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Modo terminal'),
        leading: IconButton(
          key: const Key('terminal_voltar_login'),
          tooltip: 'Voltar ao login',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/login'),
        ),
        actions: [
          if (chave.valueOrNull != null)
            IconButton(key: const Key('terminal_esquecer'), tooltip: 'Descadastrar este tablet', icon: const Icon(Icons.link_off), onPressed: _esquecer),
        ],
      ),
      body: chave.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(mensagemDoErro(e))),
        data: (c) => c == null ? _Configurar(controller: _chave, erro: _erro, onSalvar: _guardarChave) : _Operadores(chave: c, onEscolher: (op) => _entrar(c, op)),
      ),
    );
  }
}

class _Configurar extends StatelessWidget {
  const _Configurar({required this.controller, required this.erro, required this.onSalvar});

  final TextEditingController controller;
  final String? erro;
  final VoidCallback onSalvar;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
          Text('Cadastrar este tablet', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('O proprietário gera a chave em Equipe > Terminais do galpão. Cole a chave aqui, uma única vez.'),
          const SizedBox(height: 16),
          FormFieldWidget(key: const Key('terminal_chave'), label: 'Chave do dispositivo', controller: controller, error: erro),
          const SizedBox(height: 16),
          OpBotao(key: const Key('terminal_salvar_chave'), rotulo: 'Cadastrar tablet', icone: Icons.tablet_android, altura: 56, onPressed: onSalvar),
        ]),
      ),
    );
  }
}

class _Operadores extends ConsumerWidget {
  const _Operadores({required this.chave, required this.onEscolher});

  final String chave;
  final ValueChanged<OperadorTerminal> onEscolher;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ops = ref.watch(terminalOperadoresProvider(chave));
    return ops.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(e is ServerException ? e.message : (e is NetworkException ? 'Sem conexão. Conecte o tablet para entrar.' : 'Não foi possível carregar os operadores.'),
                textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OpBotao(key: const Key('terminal_tentar_de_novo'), rotulo: 'Tentar de novo', icone: Icons.refresh, onPressed: () => ref.invalidate(terminalOperadoresProvider(chave))),
          ]),
        ),
      ),
      data: (lista) => lista.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Nenhum operador tem PIN neste galpão. O proprietário define o PIN em Equipe.')))
          : ListView(padding: const EdgeInsets.all(24), children: [
              Text('Quem está registrando?', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              Wrap(spacing: 16, runSpacing: 16, children: [
                for (final o in lista)
                  Semantics(
                    button: true,
                    label: 'Entrar como ${o.nome}',
                    child: SizedBox(
                      width: 200,
                      height: 96,
                      child: FilledButton.tonalIcon(
                        key: Key('terminal_operador_${o.usuarioId}'),
                        onPressed: () => onEscolher(o),
                        icon: const Icon(Icons.person, size: 32),
                        label: Text(o.nome, style: const TextStyle(fontSize: 20), textAlign: TextAlign.center),
                      ),
                    ),
                  ),
              ]),
            ]),
    );
  }
}

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.nome});

  final String nome;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  String _pin = '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('PIN de ${widget.nome}'),
      content: SingleChildScrollView(child: TecladoNumerico(valor: _pin, mascarar: true, maxDigitos: 8, onChanged: (v) => setState(() => _pin = v))),
      actions: [
        TextButton(key: const Key('pin_cancelar'), onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('pin_entrar'),
          style: FilledButton.styleFrom(minimumSize: const Size(96, 56), backgroundColor: AppColors.primary),
          onPressed: _pin.length >= 4 ? () => Navigator.pop(context, _pin) : null,
          child: const Text('Entrar'),
        ),
      ],
    );
  }
}
