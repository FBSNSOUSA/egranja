import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';

import '../widgets/convite_dialog.dart';

/// Área do técnico: cooperados (produtores que ele cadastrou) e convites.
class CooperadosScreen extends ConsumerWidget {
  const CooperadosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(cooperadosProvider);
    final novo = FilledButton.icon(
      key: const Key('cooperados_novo'),
      onPressed: () => context.push('/tecnico/cooperados/novo'),
      icon: const Icon(Icons.person_add_alt_1_outlined),
      label: const Text('Novo cooperado'),
    );
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(cooperadosProvider)),
      data: (lista) {
        final ativos = lista.where((c) => !c.convidado).length;
        final pendentes = lista.length - ativos;
        return GxPagina(
          onRefresh: () async => ref.invalidate(cooperadosProvider),
          children: [
            GxCabecalho(
              titulo: 'Cooperados',
              descricao: 'Cadastre produtores, granjas e galpões e convide cada produtor a ativar a conta.',
              acao: novo,
            ),
            if (lista.isNotEmpty)
              // Grade regular: 2 colunas no celular, 4 a partir de 600 px.
              LayoutBuilder(builder: (context, c) {
                final colunas = c.maxWidth >= 600 ? 4 : 2;
                const espaco = 12.0;
                final largura = (c.maxWidth - espaco * (colunas - 1)) / colunas;
                final itens = [
                  _Indicador(valor: '${lista.length}', rotulo: 'cooperados', icone: Icons.groups_outlined),
                  _Indicador(
                      valor: '$ativos', rotulo: ativos == 1 ? 'conta ativa' : 'contas ativas', icone: Icons.verified_user_outlined),
                  _Indicador(
                    valor: '$pendentes',
                    rotulo: pendentes == 1 ? 'convite pendente' : 'convites pendentes',
                    icone: Icons.mark_email_unread_outlined,
                    destaque: pendentes > 0,
                  ),
                  _Indicador(
                    valor: '${lista.fold<int>(0, (s, c) => s + c.galpoesTotal)}',
                    rotulo: 'galpões acompanhados',
                    icone: Icons.warehouse_outlined,
                  ),
                ];
                return Wrap(
                  spacing: espaco,
                  runSpacing: espaco,
                  children: [for (final i in itens) SizedBox(width: largura, child: i)],
                );
              }),
            if (lista.isEmpty)
              GxSecao(
                titulo: 'Seus cooperados',
                child: GxVazio(
                  icone: Icons.groups_outlined,
                  titulo: 'Nenhum cooperado ainda',
                  texto:
                      'Cadastre o produtor com a granja e os galpões. Ele recebe um convite por e-mail e WhatsApp para ativar a conta.',
                  acao: novo,
                ),
              )
            else
              for (final c in lista) CooperadoCard(cooperado: c),
          ],
        );
      },
    );
  }
}

class _Indicador extends StatelessWidget {
  const _Indicador({required this.valor, required this.rotulo, required this.icone, this.destaque = false});

  final String valor;
  final String rotulo;
  final IconData icone;
  final bool destaque;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: destaque ? GranjexCores.ambarClaro : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: destaque ? GranjexCores.ambarCampanula : GranjexCores.linha),
      ),
      child: Row(
        children: [
          Icon(icone, color: destaque ? GranjexCores.ambarQueimado : GranjexCores.verdeCampo),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(valor, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: GranjexCores.tinta)),
                Text(rotulo, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cartão de um cooperado com status, granjas, patrocínio e ações.
class CooperadoCard extends ConsumerStatefulWidget {
  const CooperadoCard({super.key, required this.cooperado});

  final Cooperado cooperado;

  @override
  ConsumerState<CooperadoCard> createState() => _CooperadoCardState();
}

class _CooperadoCardState extends ConsumerState<CooperadoCard> {
  bool _ocupado = false;

  Future<void> _reenviar() async {
    setState(() => _ocupado = true);
    try {
      final link = await ref.read(contaApiProvider).reenviarConvite(widget.cooperado.produtorId);
      ref.invalidate(cooperadosProvider);
      if (mounted) {
        await mostrarConviteDialog(context,
            produtorNome: widget.cooperado.nome, convite: link, titulo: 'Novo convite gerado');
      }
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _revogar() async {
    final ok = await confirmar(
      context,
      titulo: 'Cancelar o convite?',
      texto: 'O link enviado para ${widget.cooperado.nome} deixa de funcionar. Você pode gerar um novo convite depois.',
      confirmarLabel: 'Cancelar convite',
      destrutivo: true,
    );
    if (!ok) return;
    setState(() => _ocupado = true);
    try {
      await ref.read(contaApiProvider).revogarConvite(widget.cooperado.produtorId);
      ref.invalidate(cooperadosProvider);
      if (mounted) mostrarMensagem(context, 'Convite cancelado.');
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cooperado;
    final GxSelo status;
    if (!c.convidado) {
      status = const GxSelo('Ativo', tom: GxTom.sucesso, icone: Icons.verified_user_outlined);
    } else if (c.conviteExpirado) {
      status = const GxSelo('Convite expirado', tom: GxTom.erro, icone: Icons.timer_off_outlined);
    } else {
      status = const GxSelo('Convite pendente', tom: GxTom.aviso, icone: Icons.mark_email_unread_outlined);
    }
    final p = c.patrocinio;
    return Container(
      key: Key('cooperado_${c.produtorId}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: GranjexCores.linha),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: c.convidado ? GranjexCores.ambarClaro : GranjexCores.verdeBroto,
                foregroundColor: c.convidado ? GranjexCores.ambarQueimado : GranjexCores.verdeMata,
                child: Text(c.nome.isEmpty ? '?' : c.nome[0].toUpperCase(),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.nome, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: GranjexCores.tinta)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        status,
                        if (p != null)
                          GxSelo(
                            p.meu ? 'Patrocinado por você' : 'Patrocinado por ${p.patrocinadorNome}',
                            tom: p.meu ? GxTom.destaque : GxTom.info,
                            icone: Icons.handshake_outlined,
                          ),
                        GxSelo(
                          c.acesso == 'leitura' ? 'Você só consulta' : 'Você gerencia',
                          tom: GxTom.neutro,
                          icone: c.acesso == 'leitura' ? Icons.visibility_outlined : Icons.edit_outlined,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (c.email.isNotEmpty || c.telefone.isNotEmpty)
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                if (c.email.isNotEmpty) _info(Icons.mail_outline, c.email),
                if (c.telefone.isNotEmpty) _info(Icons.phone_outlined, c.telefone),
              ],
            ),
          if (c.granjas.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final g in c.granjas)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    const Icon(Icons.agriculture_outlined, size: 18, color: GranjexCores.verdeCampo),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: g.nome, style: const TextStyle(fontWeight: FontWeight.w600)),
                          if (g.local.isNotEmpty)
                            TextSpan(text: ' · ${g.local}', style: const TextStyle(color: GranjexCores.cinzaTexto)),
                        ]),
                      ),
                    ),
                    Text(plural(g.galpoes, 'galpão', 'galpões'), style: const TextStyle(color: GranjexCores.cinzaTexto)),
                  ],
                ),
              ),
          ],
          if (c.convidado) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: GranjexCores.linha),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.conviteExpirado
                        ? 'O convite expirou. Gere um novo link para o produtor ativar a conta.'
                        : (c.convite?.expiraEm != null
                            ? 'Aguardando ativação. Link válido até ${formatarData(c.convite!.expiraEm)}.'
                            : 'Aguardando o produtor ativar a conta.'),
                    style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: Key('cooperado_reenviar_${c.produtorId}'),
                  onPressed: _ocupado ? null : _reenviar,
                  icon: const Icon(Icons.send_outlined, size: 18),
                  label: Text(c.conviteExpirado ? 'Gerar novo convite' : 'Reenviar convite'),
                ),
                if (!c.conviteExpirado && c.convite != null)
                  TextButton.icon(
                    key: Key('cooperado_revogar_${c.produtorId}'),
                    onPressed: _ocupado ? null : _revogar,
                    style: TextButton.styleFrom(foregroundColor: GranjexCores.erro),
                    icon: const Icon(Icons.link_off, size: 18),
                    label: const Text('Cancelar convite'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _info(IconData i, String t) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(i, size: 16, color: GranjexCores.cinzaTexto),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
        ],
      );
}
