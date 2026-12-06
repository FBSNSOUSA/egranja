import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';
import 'package:egranja_flutter/features/organizacao/presentation/screens/organizacao_screen.dart' show rotuloTipoOrg;

/// Admin: organizações (integradoras, cooperativas, consultorias).
class AdminOrganizacoesScreen extends ConsumerWidget {
  const AdminOrganizacoesScreen({super.key});

  Future<void> _editar(BuildContext context, WidgetRef ref, [OrganizacaoAdmin? org]) async {
    final dados = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _OrgDialog(org: org));
    if (dados == null) return;
    try {
      final api = ref.read(contaApiProvider);
      if (org == null) {
        await api.adminCriarOrganizacao(dados);
      } else {
        await api.adminAtualizarOrganizacao(org.id, dados);
      }
      ref.invalidate(adminOrganizacoesProvider);
      if (context.mounted) mostrarMensagem(context, org == null ? 'Organização criada.' : 'Organização atualizada.');
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(adminOrganizacoesProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(adminOrganizacoesProvider)),
      data: (l) => GxPagina(
        onRefresh: () async => ref.invalidate(adminOrganizacoesProvider),
        children: [
          GxCabecalho(
            titulo: 'Organizações',
            descricao: 'Integradoras, cooperativas e consultorias, com seus gestores. Os gestores adicionam técnicos e produtores.',
            acao: FilledButton.icon(
              key: const Key('admin_nova_org'),
              onPressed: () => _editar(context, ref),
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('Nova organização'),
            ),
          ),
          GxSecao(
            titulo: 'Organizações cadastradas',
            subtitulo: plural(l.length, 'organização', 'organizações'),
            child: l.isEmpty
                ? const GxVazio(icone: Icons.apartment_outlined, titulo: 'Nenhuma organização', texto: 'Cadastre a primeira.')
                : Column(children: [
                    for (var i = 0; i < l.length; i++) ...[
                      if (i > 0) const Divider(height: 1, color: GranjexCores.linha),
                      InkWell(
                        key: Key('admin_org_${l[i].id}'),
                        onTap: () => _editar(context, ref, l[i]),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(color: GranjexCores.verdeBroto, borderRadius: BorderRadius.circular(10)),
                              child: const Icon(Icons.apartment_outlined, color: GranjexCores.verdeCampo),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                                  Text(l[i].nome, style: const TextStyle(fontWeight: FontWeight.w700, color: GranjexCores.tinta)),
                                  GxSelo(rotuloTipoOrg(l[i].tipo), tom: GxTom.info, icone: Icons.apartment_outlined),
                                  if (!l[i].ativo) const GxSelo('Inativa', tom: GxTom.erro),
                                ]),
                                Text(
                                  [
                                    plural(l[i].membros, 'membro', 'membros'),
                                    if (l[i].gestores.isNotEmpty) 'gestão: ${l[i].gestores.join(', ')}',
                                  ].join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13),
                                ),
                              ]),
                            ),
                            const Icon(Icons.edit_outlined, size: 18, color: GranjexCores.cinzaBorda),
                          ]),
                        ),
                      ),
                    ],
                  ]),
          ),
        ],
      ),
    );
  }
}

class _OrgDialog extends StatefulWidget {
  const _OrgDialog({this.org});

  final OrganizacaoAdmin? org;

  @override
  State<_OrgDialog> createState() => _OrgDialogState();
}

class _OrgDialogState extends State<_OrgDialog> {
  final _form = GlobalKey<FormState>();
  late final _nome = TextEditingController(text: widget.org?.nome ?? '');
  late final _doc = TextEditingController(text: widget.org?.cpfCnpj ?? '');
  late final _email = TextEditingController(text: widget.org?.emailCobranca ?? '');
  final _gestor = TextEditingController();
  late String _tipo = (widget.org?.tipo.isNotEmpty ?? false) ? widget.org!.tipo : 'cooperativa';
  late bool _ativo = widget.org?.ativo ?? true;

  @override
  void dispose() {
    for (final c in [_nome, _doc, _email, _gestor]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nova = widget.org == null;
    final emailOk = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$');
    return AlertDialog(
      title: Text(nova ? 'Nova organização' : 'Editar organização'),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                key: const Key('org_nome'),
                controller: _nome,
                decoration: const InputDecoration(labelText: 'Nome'),
                validator: (v) => (v == null || v.trim().length < 2) ? 'Informe o nome' : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('org_tipo'),
                initialValue: _tipo,
                decoration: const InputDecoration(labelText: 'Tipo'),
                items: const [
                  DropdownMenuItem(value: 'integradora', child: Text('Integradora')),
                  DropdownMenuItem(value: 'cooperativa', child: Text('Cooperativa')),
                  DropdownMenuItem(value: 'consultoria', child: Text('Consultoria')),
                  DropdownMenuItem(value: 'outra', child: Text('Outra')),
                ],
                onChanged: (v) => setState(() => _tipo = v ?? 'cooperativa'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _doc,
                keyboardType: TextInputType.number,
                inputFormatters: [DocumentoInputFormatter()],
                decoration: const InputDecoration(labelText: 'CNPJ (opcional)'),
                validator: (v) => (v == null || v.trim().isEmpty || documentoValido(v)) ? null : 'CNPJ inválido',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail de cobrança (opcional)'),
                validator: (v) => (v == null || v.trim().isEmpty || emailOk.hasMatch(v.trim())) ? null : 'E-mail inválido',
              ),
              if (nova) ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('org_gestor'),
                  controller: _gestor,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'E-mail do gestor',
                    helperText: 'A pessoa precisa ter conta no Granjex.',
                    helperMaxLines: 2,
                    helperStyle: TextStyle(fontSize: 12.5, color: GranjexCores.cinzaTexto),
                  ),
                  validator: (v) => (v != null && emailOk.hasMatch(v.trim())) ? null : 'Informe o e-mail do gestor',
                ),
              ] else
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _ativo,
                  onChanged: (v) => setState(() => _ativo = v),
                  title: const Text('Organização ativa'),
                ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('org_salvar'),
          onPressed: () {
            if (!(_form.currentState?.validate() ?? false)) return;
            final doc = soDigitos(_doc.text);
            Navigator.of(context).pop({
              'nome': _nome.text.trim(),
              'tipo': _tipo,
              'cpf_cnpj': doc,
              'email_cobranca': _email.text.trim(),
              if (nova) 'gestor_email': _gestor.text.trim().toLowerCase() else 'ativo': _ativo,
            });
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
