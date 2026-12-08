import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';

/// Admin da plataforma: planos por faixa de galpões (preço, faixa, trial).
class AdminPlanosScreen extends ConsumerWidget {
  const AdminPlanosScreen({super.key});

  Future<void> _editar(BuildContext context, WidgetRef ref, [Plano? plano]) async {
    final r = await showDialog<Plano>(context: context, builder: (_) => PlanoFormDialog(plano: plano));
    if (r == null) return;
    try {
      final api = ref.read(contaApiProvider);
      if (plano == null) {
        await api.adminCriarPlano(r);
      } else {
        await api.adminAtualizarPlano(plano.id, r.toJson());
      }
      ref.invalidate(adminPlanosProvider);
      if (context.mounted) mostrarMensagem(context, plano == null ? 'Plano criado.' : 'Plano atualizado.');
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(adminPlanosProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(adminPlanosProvider)),
      data: (planos) => GxPagina(
        onRefresh: () async => ref.invalidate(adminPlanosProvider),
        children: [
          GxCabecalho(
            titulo: 'Planos',
            descricao: 'Faixas de galpões, preço mensal e dias de teste. Mudanças de preço valem a partir da próxima fatura.',
            acao: FilledButton.icon(
              key: const Key('admin_novo_plano'),
              onPressed: () => _editar(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Novo plano'),
            ),
          ),
          GxSecao(
            titulo: 'Planos cadastrados',
            subtitulo: plural(planos.length, 'plano', 'planos'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: planos.isEmpty
                ? const GxVazio(icone: Icons.sell_outlined, titulo: 'Nenhum plano', texto: 'Crie o primeiro plano.')
                : Column(
                    children: [
                      for (var i = 0; i < planos.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: GranjexCores.linha),
                        _PlanoLinha(plano: planos[i], onEditar: () => _editar(context, ref, planos[i])),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _PlanoLinha extends StatelessWidget {
  const _PlanoLinha({required this.plano, required this.onEditar});

  final Plano plano;
  final VoidCallback onEditar;

  @override
  Widget build(BuildContext context) {
    final p = plano;
    return InkWell(
      key: Key('admin_plano_${p.codigo}'),
      onTap: onEditar,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: p.ativo ? GranjexCores.verdeBroto : GranjexCores.papel, borderRadius: BorderRadius.circular(10)),
              child: Text(p.maxGalpoes == null ? '∞' : '${p.maxGalpoes}',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: p.ativo ? GranjexCores.verdeMata : GranjexCores.cinzaTexto)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(p.nome, style: const TextStyle(fontWeight: FontWeight.w700, color: GranjexCores.tinta)),
                    if (!p.ativo) const GxSelo('Inativo', tom: GxTom.neutro, icone: Icons.visibility_off_outlined),
                  ]),
                  Text(
                    [
                      if (faixaGalpoes(p.maxGalpoes).trim().toLowerCase() != p.nome.trim().toLowerCase())
                        faixaGalpoes(p.maxGalpoes),
                      '${p.trialDias} dias de teste',
                    ].join(' · '),
                    style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13),
                  ),
                ],
              ),
            ),
            Text(formatarCentavos(p.precoCentavos),
                style: const TextStyle(fontWeight: FontWeight.w800, color: GranjexCores.verdeMata, fontSize: 16)),
            const SizedBox(width: 4),
            const Icon(Icons.edit_outlined, size: 18, color: GranjexCores.cinzaBorda),
          ],
        ),
      ),
    );
  }
}

/// Formulário de plano (criar/editar).
class PlanoFormDialog extends StatefulWidget {
  const PlanoFormDialog({super.key, this.plano});

  final Plano? plano;

  @override
  State<PlanoFormDialog> createState() => _PlanoFormDialogState();
}

class _PlanoFormDialogState extends State<PlanoFormDialog> {
  final _form = GlobalKey<FormState>();
  late final _codigo = TextEditingController(text: widget.plano?.codigo ?? '');
  late final _nome = TextEditingController(text: widget.plano?.nome ?? '');
  late final _descricao = TextEditingController(text: widget.plano?.descricao ?? '');
  late final _max = TextEditingController(text: widget.plano?.maxGalpoes?.toString() ?? '');
  late final _preco = TextEditingController(
      text: widget.plano == null ? '' : (widget.plano!.precoCentavos / 100).toStringAsFixed(2).replaceAll('.', ','));
  late final _trial = TextEditingController(text: '${widget.plano?.trialDias ?? 14}');
  late final _ordem = TextEditingController(text: '${widget.plano?.ordem ?? 0}');
  late bool _ilimitado = widget.plano != null && widget.plano!.maxGalpoes == null;
  late bool _ativo = widget.plano?.ativo ?? true;

  @override
  void dispose() {
    for (final c in [_codigo, _nome, _descricao, _max, _preco, _trial, _ordem]) {
      c.dispose();
    }
    super.dispose();
  }

  static int? centavos(String s) {
    final limpo = s.trim().replaceAll('R\$', '').replaceAll(' ', '').replaceAll('.', '').replaceAll(',', '.');
    final v = double.tryParse(limpo);
    return v == null ? null : (v * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final digitos = [FilteringTextInputFormatter.digitsOnly];
    return AlertDialog(
      title: Text(widget.plano == null ? 'Novo plano' : 'Editar plano'),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('plano_codigo'),
                      controller: _codigo,
                      decoration: const InputDecoration(labelText: 'Código', hintText: 'ate-5'),
                      validator: (v) => (v == null || !RegExp(r'^[a-z0-9-]{2,40}$').hasMatch(v.trim()))
                          ? 'Use letras minúsculas, números e hífen'
                          : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('plano_nome'),
                      controller: _nome,
                      decoration: const InputDecoration(labelText: 'Nome', hintText: 'Até 5 galpões'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o nome' : null,
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descricao,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Descrição (aparece para o cliente)'),
                ),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('plano_max'),
                      controller: _max,
                      enabled: !_ilimitado,
                      keyboardType: TextInputType.number,
                      inputFormatters: digitos,
                      decoration: const InputDecoration(labelText: 'Máx. de galpões'),
                      validator: (v) {
                        if (_ilimitado) return null;
                        final n = int.tryParse(v ?? '');
                        return (n == null || n < 1) ? 'Mínimo 1' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CheckboxListTile(
                      key: const Key('plano_ilimitado'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _ilimitado,
                      onChanged: (v) => setState(() => _ilimitado = v ?? false),
                      title: const Text('Ilimitado'),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('plano_preco'),
                      controller: _preco,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Preço mensal', prefixText: 'R\$ '),
                      validator: (v) {
                        final c = centavos(v ?? '');
                        return (c == null || c < 0) ? 'Valor inválido' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('plano_trial'),
                      controller: _trial,
                      keyboardType: TextInputType.number,
                      inputFormatters: digitos,
                      decoration: const InputDecoration(labelText: 'Teste (dias)'),
                      validator: (v) => int.tryParse(v ?? '') == null ? 'Informe os dias' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _ordem,
                      keyboardType: TextInputType.number,
                      inputFormatters: digitos,
                      decoration: const InputDecoration(labelText: 'Ordem'),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _ativo,
                  onChanged: (v) => setState(() => _ativo = v),
                  title: const Text('Disponível para novas assinaturas'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('plano_salvar'),
          onPressed: () {
            if (!(_form.currentState?.validate() ?? false)) return;
            Navigator.of(context).pop(Plano(
              id: widget.plano?.id ?? '',
              codigo: _codigo.text.trim(),
              nome: _nome.text.trim(),
              descricao: _descricao.text.trim(),
              maxGalpoes: _ilimitado ? null : int.parse(_max.text),
              precoCentavos: centavos(_preco.text)!,
              trialDias: int.parse(_trial.text),
              ativo: _ativo,
              ordem: int.tryParse(_ordem.text) ?? 0,
            ));
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
