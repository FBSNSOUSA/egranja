import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/fatura_widgets.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/patrocinios_view.dart';

String rotuloTipoOrg(String tipo) {
  switch (tipo) {
    case 'integradora':
      return 'Integradora';
    case 'cooperativa':
      return 'Cooperativa';
    case 'consultoria':
      return 'Consultoria';
    default:
      return 'Organização';
  }
}

String rotuloPapel(String papel) {
  switch (papel) {
    case 'gestor':
      return 'Gestor';
    case 'tecnico':
      return 'Técnico';
    case 'produtor':
      return 'Produtor';
    default:
      return papel;
  }
}

/// Área da organização (integradora/cooperativa): membros, patrocínios e
/// faturas. Só o gestor altera; os demais membros consultam.
class OrganizacaoScreen extends ConsumerWidget {
  const OrganizacaoScreen({super.key, required this.organizacaoId});

  final String organizacaoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(organizacaoProvider(organizacaoId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(organizacaoProvider(organizacaoId))),
      data: (org) => DefaultTabController(
        length: 3,
        child: Column(
          children: [
            Material(
              color: Colors.white,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 980),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(color: GranjexCores.verdeBroto, borderRadius: BorderRadius.circular(12)),
                              child: const Icon(Icons.apartment_outlined, color: GranjexCores.verdeCampo),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(org.nome,
                                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                          fontWeight: FontWeight.w800, color: GranjexCores.verdeMata)),
                                  const SizedBox(height: 4),
                                  Wrap(spacing: 6, runSpacing: 4, children: [
                                    GxSelo(rotuloTipoOrg(org.tipo), tom: GxTom.info, icone: Icons.apartment_outlined),
                                    GxSelo('Você: ${org.papel == 'gestor' ? 'Gestão' : rotuloPapel(org.papel)}',
                                        tom: org.gestor ? GxTom.sucesso : GxTom.neutro, icone: Icons.person_outline),
                                    if (!org.ativo) const GxSelo('Inativa', tom: GxTom.erro),
                                  ]),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const TabBar(
                    // O tema global pinta abas em branco (para AppBar verde); aqui o fundo é claro.
                    labelColor: GranjexCores.verdeCampo,
                    unselectedLabelColor: GranjexCores.cinzaTexto,
                    indicatorColor: GranjexCores.verdeCampo,
                    indicatorSize: TabBarIndicatorSize.tab,
                    dividerColor: GranjexCores.linha,
                    dividerHeight: 1,
                    isScrollable: false,
                    tabs: [
                      Tab(icon: Icon(Icons.groups_outlined), text: 'Membros'),
                      Tab(icon: Icon(Icons.handshake_outlined), text: 'Patrocínios'),
                      Tab(icon: Icon(Icons.receipt_long_outlined), text: 'Faturas'),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: GranjexCores.linha),
            Expanded(
              child: TabBarView(
                children: [
                  _MembrosTab(org: org),
                  PatrociniosView(
                    base: '/organizacoes/${org.id}/patrocinios',
                    podeEditar: org.gestor,
                    cabecalho: false,
                  ),
                  _FaturasTab(orgId: org.id),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MembrosTab extends ConsumerWidget {
  const _MembrosTab({required this.org});

  final OrganizacaoDetalhe org;

  Future<void> _adicionar(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<({String email, String papel})>(context: context, builder: (_) => const _AdicionarMembroDialog());
    if (r == null) return;
    try {
      await ref.read(contaApiProvider).adicionarMembro(org.id, email: r.email, papel: r.papel);
      ref.invalidate(membrosProvider(org.id));
      ref.invalidate(patrociniosProvider('/organizacoes/${org.id}/patrocinios'));
      if (context.mounted) mostrarMensagem(context, 'Membro adicionado.');
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  Future<void> _papel(BuildContext context, WidgetRef ref, MembroOrganizacao m, String papel) async {
    try {
      await ref.read(contaApiProvider).alterarPapel(org.id, m.usuarioId, papel);
      ref.invalidate(membrosProvider(org.id));
      if (context.mounted) mostrarMensagem(context, '${m.nome} agora é ${rotuloPapel(papel).toLowerCase()}.');
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  Future<void> _remover(BuildContext context, WidgetRef ref, MembroOrganizacao m) async {
    final ok = await confirmar(
      context,
      titulo: 'Remover ${m.nome}?',
      texto: 'A pessoa deixa de fazer parte da organização. Patrocínios ativos dela são encerrados com carência.',
      confirmarLabel: 'Remover',
      destrutivo: true,
    );
    if (!ok) return;
    try {
      await ref.read(contaApiProvider).removerMembro(org.id, m.usuarioId);
      ref.invalidate(membrosProvider(org.id));
      if (context.mounted) mostrarMensagem(context, '${m.nome} removido da organização.');
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(membrosProvider(org.id));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(membrosProvider(org.id))),
      data: (membros) {
        final grupos = <String, List<MembroOrganizacao>>{};
        for (final m in membros) {
          grupos.putIfAbsent(m.papel, () => []).add(m);
        }
        const ordem = ['gestor', 'tecnico', 'produtor'];
        return GxPagina(
          onRefresh: () async => ref.invalidate(membrosProvider(org.id)),
          children: [
            GxCabecalho(
              titulo: 'Membros',
              descricao: org.gestor
                  ? 'Gestores administram a organização; técnicos e produtores participam dos patrocínios.'
                  : 'Somente gestores alteram os membros.',
              acao: org.gestor
                  ? FilledButton.icon(
                      key: const Key('org_add_membro'),
                      onPressed: () => _adicionar(context, ref),
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      label: const Text('Adicionar membro'),
                    )
                  : null,
            ),
            if (membros.isEmpty)
              const GxSecao(
                titulo: 'Ninguém por aqui',
                child: GxVazio(icone: Icons.groups_outlined, titulo: 'Nenhum membro', texto: 'Adicione técnicos e produtores pelo e-mail.'),
              ),
            for (final p in ordem)
              if (grupos[p]?.isNotEmpty ?? false)
                GxSecao(
                  titulo: p == 'gestor' ? 'Gestores' : (p == 'tecnico' ? 'Técnicos' : 'Produtores'),
                  subtitulo: plural(grupos[p]!.length, 'pessoa', 'pessoas'),
                  child: Column(
                    children: [
                      for (var i = 0; i < grupos[p]!.length; i++) ...[
                        if (i > 0) const Divider(height: 1, color: GranjexCores.linha),
                        _MembroTile(
                          m: grupos[p]![i],
                          podeEditar: org.gestor,
                          onPapel: (novo) => _papel(context, ref, grupos[p]![i], novo),
                          onRemover: () => _remover(context, ref, grupos[p]![i]),
                        ),
                      ],
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _MembroTile extends StatelessWidget {
  const _MembroTile({required this.m, required this.podeEditar, required this.onPapel, required this.onRemover});

  final MembroOrganizacao m;
  final bool podeEditar;
  final ValueChanged<String> onPapel;
  final VoidCallback onRemover;

  @override
  Widget build(BuildContext context) {
    final detalhes = [
      if (m.email.isNotEmpty) m.email,
      if (m.papel == 'produtor') plural(m.galpoes, 'galpão', 'galpões'),
      if (m.desde != null) 'desde ${formatarData(m.desde)}',
    ].join(' · ');
    return Padding(
      key: Key('membro_${m.usuarioId}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: GranjexCores.verdeBroto,
            foregroundColor: GranjexCores.verdeMata,
            child: Text(m.nome.isEmpty ? '?' : m.nome[0].toUpperCase()),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.nome, style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.tinta)),
                if (detalhes.isNotEmpty)
                  Text(detalhes,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
              ],
            ),
          ),
          if (podeEditar)
            PopupMenuButton<String>(
              tooltip: 'Opções do membro',
              onSelected: (v) => v == 'remover' ? onRemover() : onPapel(v),
              itemBuilder: (_) => [
                for (final p in ['gestor', 'tecnico', 'produtor'])
                  if (p != m.papel) PopupMenuItem(value: p, child: Text('Tornar ${rotuloPapel(p).toLowerCase()}')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'remover', child: Text('Remover da organização')),
              ],
            ),
        ],
      ),
    );
  }
}

class _AdicionarMembroDialog extends StatefulWidget {
  const _AdicionarMembroDialog();

  @override
  State<_AdicionarMembroDialog> createState() => _AdicionarMembroDialogState();
}

class _AdicionarMembroDialogState extends State<_AdicionarMembroDialog> {
  final _email = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _papel = 'produtor';

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Adicionar membro'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('A pessoa precisa ter uma conta no Granjex.', style: TextStyle(color: GranjexCores.cinzaTexto)),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('membro_email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline)),
                validator: (v) => (v != null && RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(v.trim()))
                    ? null
                    : 'Informe um e-mail válido',
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                key: const Key('membro_papel'),
                segments: const [
                  ButtonSegment(value: 'produtor', label: Text('Produtor')),
                  ButtonSegment(value: 'tecnico', label: Text('Técnico')),
                  ButtonSegment(value: 'gestor', label: Text('Gestor')),
                ],
                selected: {_papel},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _papel = s.first),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Voltar')),
        FilledButton(
          key: const Key('membro_confirmar'),
          onPressed: () {
            if (_form.currentState?.validate() ?? false) {
              Navigator.of(context).pop((email: _email.text.trim().toLowerCase(), papel: _papel));
            }
          },
          child: const Text('Adicionar'),
        ),
      ],
    );
  }
}

class _FaturasTab extends ConsumerWidget {
  const _FaturasTab({required this.orgId});

  final String orgId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(faturasOrganizacaoProvider(orgId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(faturasOrganizacaoProvider(orgId))),
      data: (l) => GxPagina(
        onRefresh: () async => ref.invalidate(faturasOrganizacaoProvider(orgId)),
        children: [ListaFaturas(faturas: l, titulo: 'Faturas da organização')],
      ),
    );
  }
}
