import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

import '../../domain/conta_models.dart';
import '../providers/conta_providers.dart';
import '../widgets/cobranca_ui.dart';
import '../widgets/fatura_widgets.dart';
import '../widgets/plano_widgets.dart';

/// "Meu plano e faturas" (/conta/plano).
///
/// Produtor: situação, uso de galpões, planos (assinar/trocar), faturas e
/// técnicos com acesso. Técnico e gestor pagador: faturas e atalho para os
/// patrocínios.
class MeuPlanoScreen extends ConsumerWidget {
  const MeuPlanoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tipo = ref.watch(authNotifierProvider.select((s) => s.user?.tipo)) ?? 'produtor';
    if (tipo != 'produtor') return const _FaturasPagador();
    final async = ref.watch(estadoContaProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(estadoContaProvider)),
      data: (estado) => _PlanoProdutor(estado: estado),
    );
  }
}

class _PlanoProdutor extends ConsumerWidget {
  const _PlanoProdutor({required this.estado});

  final EstadoConta estado;

  Future<void> _escolher(BuildContext context, WidgetRef ref, Plano plano) async {
    final api = ref.read(contaApiProvider);
    try {
      if (estado.assinaturaAtiva) {
        final maior = (plano.maxGalpoes ?? 1 << 30) > (estado.plano?.maxGalpoes ?? 1 << 30);
        final ok = await confirmar(
          context,
          titulo: 'Trocar para ${plano.nome}?',
          texto: maior
              ? 'O novo limite de galpões vale na hora. A mensalidade de ${formatarCentavos(plano.precoCentavos)} passa a valer na próxima fatura.'
              : 'A mensalidade de ${formatarCentavos(plano.precoCentavos)} passa a valer na próxima fatura.',
          confirmarLabel: 'Trocar plano',
        );
        if (!ok) return;
        await api.trocarPlano(plano.id);
        if (context.mounted) mostrarMensagem(context, 'Plano alterado para ${plano.nome}.');
      } else {
        final r = await mostrarAssinarDialog(context, plano);
        if (r == null) return;
        await api.assinar(planoId: plano.id, formaPagamento: r.forma, cpfCnpj: r.documento);
        // Assinatura regularizada: tenta de novo o que ficou guardado no aparelho.
        ref.read(syncProvider.notifier).liberarBloqueadas();
        if (context.mounted) {
          mostrarMensagem(context, 'Assinatura do plano ${plano.nome} criada. A fatura já está disponível abaixo.');
        }
      }
      atualizarConta(ref);
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  Future<void> _cancelar(BuildContext context, WidgetRef ref) async {
    final ok = await confirmar(
      context,
      titulo: 'Cancelar a assinatura?',
      texto:
          'Você continua registrando até o fim do período já pago (${formatarData(estado.assinatura?.periodoFim)}). Depois disso, seus dados continuam disponíveis para consulta e exportação, mas novos registros ficam bloqueados.',
      confirmarLabel: 'Cancelar assinatura',
      destrutivo: true,
    );
    if (!ok) return;
    try {
      await ref.read(contaApiProvider).cancelar();
      atualizarConta(ref);
      if (context.mounted) mostrarMensagem(context, 'Assinatura cancelada.');
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faturas = ref.watch(minhasFaturasProvider);
    final planos = estado.planosDisponiveis.where((p) => p.ativo).toList();
    final recomendado = planos.where((p) => p.comporta(estado.galpoesEmUso)).firstOrNull;
    final cancelada = estado.assinatura?.canceladaEm != null;
    return GxPagina(
      onRefresh: () async {
        atualizarConta(ref);
        await ref.read(estadoContaProvider.future);
      },
      children: [
        const GxCabecalho(
          titulo: 'Meu plano e faturas',
          descricao: 'Sua assinatura do Granjex, o uso de galpões e os pagamentos.',
        ),
        SituacaoCard(
          estado: estado,
          onPagar: estado.faturaEmAberto == null
              ? null
              : () => context.push('/conta/faturas/${estado.faturaEmAberto!.id}'),
        ),
        if (estado.assinaPorContaPropria && planos.isNotEmpty)
          GxSecao(
            titulo: estado.assinaturaAtiva ? 'Trocar de plano' : 'Escolha seu plano',
            subtitulo: 'Planos por faixa de galpões. Sem fidelidade: troque ou cancele quando quiser.',
            child: GradePlanos(children: [
              for (final p in planos)
                PlanoCard(
                  plano: p,
                  atual: estado.plano?.id == p.id && estado.assinaturaAtiva && !cancelada,
                  galpoesEmUso: estado.galpoesEmUso,
                  recomendado: !estado.assinaturaAtiva && recomendado?.id == p.id,
                  rotuloAcao: estado.assinaturaAtiva ? 'Trocar para este' : 'Assinar',
                  onEscolher: () => _escolher(context, ref, p),
                ),
            ]),
          ),
        faturas.when(
          loading: () => const GxSecao(
              titulo: 'Faturas', child: Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))),
          error: (e, _) => GxSecao(
            titulo: 'Faturas',
            child: GxFaixa(
              tom: GxTom.erro,
              titulo: 'Não foi possível carregar as faturas',
              texto: mensagemConta(e),
              acao: 'Tentar de novo',
              onAcao: () => ref.invalidate(minhasFaturasProvider),
            ),
          ),
          data: (l) => ListaFaturas(faturas: l),
        ),
        const TecnicosAcessoSecao(),
        if (estado.assinaturaAtiva && !cancelada)
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              key: const Key('plano_cancelar'),
              style: TextButton.styleFrom(foregroundColor: GranjexCores.erro),
              onPressed: () => _cancelar(context, ref),
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancelar assinatura'),
            ),
          ),
      ],
    );
  }
}

/// Resultado do diálogo de assinatura.
typedef EscolhaAssinatura = ({String forma, String? documento});

/// Diálogo: forma de pagamento e CPF/CNPJ.
Future<EscolhaAssinatura?> mostrarAssinarDialog(BuildContext context, Plano plano) {
  return showDialog<EscolhaAssinatura>(context: context, builder: (_) => _AssinarDialog(plano: plano));
}

class _AssinarDialog extends StatefulWidget {
  const _AssinarDialog({required this.plano});

  final Plano plano;

  @override
  State<_AssinarDialog> createState() => _AssinarDialogState();
}

class _AssinarDialogState extends State<_AssinarDialog> {
  String _forma = 'pix';
  final _doc = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _doc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.plano;
    return AlertDialog(
      title: Text('Assinar ${p.nome}'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: GranjexCores.verdeBroto, borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(faixaGalpoes(p.maxGalpoes),
                            style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.verdeMata)),
                      ),
                      Text('${formatarCentavos(p.precoCentavos)}/mês',
                          style: const TextStyle(fontWeight: FontWeight.w800, color: GranjexCores.verdeMata)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Forma de pagamento', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                // Diálogo estreito (celular): só o texto, para não quebrar a palavra.
                LayoutBuilder(builder: (context, c) {
                  final icones = c.maxWidth >= 340;
                  return SegmentedButton<String>(
                    key: const Key('assinar_forma'),
                    segments: [
                      ButtonSegment(value: 'pix', label: const Text('PIX'), icon: icones ? const Icon(Icons.pix) : null),
                      ButtonSegment(
                          value: 'boleto', label: const Text('Boleto'), icon: icones ? const Icon(Icons.receipt_outlined) : null),
                      ButtonSegment(
                          value: 'cartao', label: const Text('Cartão'), icon: icones ? const Icon(Icons.credit_card) : null),
                    ],
                    selected: {_forma},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setState(() => _forma = s.first),
                  );
                }),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('assinar_documento'),
                  controller: _doc,
                  keyboardType: TextInputType.number,
                  inputFormatters: [DocumentoInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'CPF ou CNPJ do pagador',
                    helperText: 'Usado no boleto e na nota fiscal de serviço.',
                    helperMaxLines: 2,
                    helperStyle: TextStyle(fontSize: 12.5, color: GranjexCores.cinzaTexto),
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    return documentoValido(v) ? null : 'CPF ou CNPJ inválido';
                  },
                ),
                const SizedBox(height: 12),
                const Text(
                  'A cobrança é mensal e renovada automaticamente. Você pode trocar de plano ou cancelar quando quiser.',
                  style: TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Voltar')),
        FilledButton(
          key: const Key('assinar_confirmar'),
          onPressed: () {
            if (!(_form.currentState?.validate() ?? false)) return;
            final d = soDigitos(_doc.text);
            Navigator.of(context).pop((forma: _forma, documento: d.isEmpty ? null : d));
          },
          child: const Text('Assinar'),
        ),
      ],
    );
  }
}

/// Seção "Técnicos com acesso" (produtor revoga ou ajusta o acesso).
class TecnicosAcessoSecao extends ConsumerWidget {
  const TecnicosAcessoSecao({super.key});

  Future<void> _alternar(BuildContext context, WidgetRef ref, TecnicoAcesso t) async {
    final novo = t.acesso == 'gestao' ? 'leitura' : 'gestao';
    try {
      await ref.read(contaApiProvider).definirAcessoTecnico(t.tecnicoId, novo);
      ref.invalidate(tecnicosAcessoProvider);
      if (context.mounted) {
        mostrarMensagem(context, novo == 'gestao' ? '${t.nome} agora pode registrar e gerir.' : '${t.nome} agora só consulta.');
      }
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  Future<void> _revogar(BuildContext context, WidgetRef ref, TecnicoAcesso t) async {
    final ok = await confirmar(
      context,
      titulo: 'Remover o acesso de ${t.nome}?',
      texto: 'O técnico deixa de ver e registrar dados das suas granjas. Você pode convidá-lo de novo depois.',
      confirmarLabel: 'Remover acesso',
      destrutivo: true,
    );
    if (!ok) return;
    try {
      await ref.read(contaApiProvider).revogarTecnico(t.tecnicoId);
      ref.invalidate(tecnicosAcessoProvider);
      if (context.mounted) mostrarMensagem(context, 'Acesso de ${t.nome} removido.');
    } catch (e) {
      if (context.mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(tecnicosAcessoProvider);
    return GxSecao(
      titulo: 'Técnicos com acesso',
      subtitulo: 'Quem acompanha suas granjas. Você decide se o técnico só consulta ou também registra.',
      child: async.when(
        loading: () => const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
        error: (e, _) => GxFaixa(tom: GxTom.erro, titulo: 'Não foi possível carregar', texto: mensagemConta(e)),
        data: (l) => l.isEmpty
            ? const GxVazio(
                icone: Icons.engineering_outlined,
                titulo: 'Nenhum técnico com acesso',
                texto: 'Quando um técnico acompanhar suas granjas, ele aparece aqui.',
              )
            : Column(
                children: [
                  for (var i = 0; i < l.length; i++) ...[
                    if (i > 0) const Divider(height: 1, color: GranjexCores.linha),
                    _TecnicoTile(
                      t: l[i],
                      onAlternar: () => _alternar(context, ref, l[i]),
                      onRevogar: () => _revogar(context, ref, l[i]),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _TecnicoTile extends StatelessWidget {
  const _TecnicoTile({required this.t, required this.onAlternar, required this.onRevogar});

  final TecnicoAcesso t;
  final VoidCallback onAlternar;
  final VoidCallback onRevogar;

  @override
  Widget build(BuildContext context) {
    final gestao = t.acesso == 'gestao';
    return Padding(
      key: Key('tecnico_${t.tecnicoId}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: GranjexCores.verdeBroto,
            foregroundColor: GranjexCores.verdeMata,
            child: Text(t.nome.isEmpty ? '?' : t.nome[0].toUpperCase()),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.nome, style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.tinta)),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    GxSelo(gestao ? 'Registra e gere' : 'Só consulta',
                        tom: gestao ? GxTom.sucesso : GxTom.neutro,
                        icone: gestao ? Icons.edit_outlined : Icons.visibility_outlined),
                    if (t.email.isNotEmpty)
                      Text(t.email, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Opções do acesso',
            onSelected: (v) => v == 'alternar' ? onAlternar() : onRevogar(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'alternar',
                child: Text(gestao ? 'Permitir só consulta' : 'Permitir registrar e gerir'),
              ),
              const PopupMenuItem(value: 'revogar', child: Text('Remover acesso')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Visão de quem paga por outros (técnico/gestor): faturas e atalho.
class _FaturasPagador extends ConsumerWidget {
  const _FaturasPagador();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tipo = ref.watch(authNotifierProvider.select((s) => s.user?.tipo));
    final async = ref.watch(minhasFaturasProvider);
    final gestoras = [
      for (final o in ref.watch(perfilContaProvider).valueOrNull?.organizacoes ?? const <OrganizacaoResumo>[])
        if (o.papel == 'gestor') o,
    ];
    return GxPagina(
      onRefresh: () async => ref.invalidate(minhasFaturasProvider),
      children: [
        const GxCabecalho(
          titulo: 'Faturas',
          descricao: 'Cobranças consolidadas dos planos que você patrocina.',
        ),
        if (tipo == 'tecnico')
          GxFaixa(
            tom: GxTom.info,
            icone: Icons.handshake_outlined,
            titulo: 'Patrocine o plano dos seus cooperados',
            texto: 'A faixa do plano é calculada pelo total de galpões patrocinados, numa fatura única.',
            acao: 'Patrocínios',
            onAcao: () => context.go('/tecnico/patrocinios'),
          ),
        async.when(
          loading: () => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
          error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(minhasFaturasProvider)),
          data: (l) => ListaFaturas(faturas: l),
        ),
        // Gestor de organização: as faturas da organização ficam aqui também,
        // não só na tela da organização ("Nenhuma fatura" com uma em aberto).
        for (final org in gestoras) _FaturasDaOrganizacao(org: org),
      ],
    );
  }
}

class _FaturasDaOrganizacao extends ConsumerWidget {
  const _FaturasDaOrganizacao({required this.org});

  final OrganizacaoResumo org;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(faturasOrganizacaoProvider(org.id));
    return async.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(faturasOrganizacaoProvider(org.id))),
      data: (l) => ListaFaturas(faturas: l, titulo: 'Faturas de ${org.nome}', mostrarPagador: true),
    );
  }
}
