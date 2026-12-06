import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../domain/conta_models.dart';
import '../providers/conta_providers.dart';
import 'cobranca_ui.dart';

/// Patrocínios de técnico ou organização: plano calculado pela faixa do
/// total de galpões, valor mensal, patrocinados e elegíveis.
///
/// [base] é a rota (`/tecnico/patrocinios` ou `/organizacoes/<id>/patrocinios`).
class PatrociniosView extends ConsumerStatefulWidget {
  const PatrociniosView({super.key, required this.base, this.podeEditar = true, this.cabecalho = true});

  final String base;
  final bool podeEditar;
  final bool cabecalho;

  @override
  ConsumerState<PatrociniosView> createState() => _PatrociniosViewState();
}

class _PatrociniosViewState extends ConsumerState<PatrociniosView> {
  final Set<String> _selecionados = {};
  bool _salvando = false;

  Future<void> _patrocinar(ResumoPatrocinio r) async {
    String? documento;
    if (r.assinatura == null) {
      // Primeira vez: pede o CPF/CNPJ do pagador para a nota fiscal.
      final doc = await _pedirDocumento();
      if (doc == null) return;
      documento = doc.isEmpty ? null : doc;
    }
    setState(() => _salvando = true);
    try {
      await ref.read(contaApiProvider).patrocinar(widget.base, _selecionados.toList(), cpfCnpj: documento);
      _selecionados.clear();
      ref.invalidate(patrociniosProvider(widget.base));
      ref.invalidate(cooperadosProvider);
      if (mounted) mostrarMensagem(context, 'Patrocínio atualizado. A próxima fatura já considera os novos galpões.');
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _encerrar(Patrocinado p) async {
    final ok = await confirmar(
      context,
      titulo: 'Encerrar o patrocínio de ${p.nome}?',
      texto:
          'O produtor mantém todos os dados e ganha um prazo de carência para assinar por conta própria. Ele será avisado.',
      confirmarLabel: 'Encerrar patrocínio',
      destrutivo: true,
    );
    if (!ok) return;
    try {
      await ref.read(contaApiProvider).encerrarPatrocinio(widget.base, p.produtorId);
      ref.invalidate(patrociniosProvider(widget.base));
      ref.invalidate(cooperadosProvider);
      if (mounted) mostrarMensagem(context, 'Patrocínio de ${p.nome} encerrado.');
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    }
  }

  Future<String?> _pedirDocumento() {
    final ctrl = TextEditingController();
    final form = GlobalKey<FormState>();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dados do pagador'),
        content: SizedBox(
          width: 420,
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('A fatura consolidada sai no seu nome. Informe o CPF ou CNPJ para o boleto e a nota fiscal.'),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('patrocinio_documento'),
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [DocumentoInputFormatter()],
                  decoration: const InputDecoration(labelText: 'CPF ou CNPJ', prefixIcon: Icon(Icons.badge_outlined)),
                  validator: (v) => (v == null || v.trim().isEmpty || documentoValido(v)) ? null : 'CPF ou CNPJ inválido',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Voltar')),
          FilledButton(
            key: const Key('patrocinio_documento_ok'),
            onPressed: () {
              if (form.currentState?.validate() ?? false) Navigator.of(ctx).pop(soDigitos(ctrl.text));
            },
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(patrociniosProvider(widget.base));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(patrociniosProvider(widget.base))),
      data: (r) => _conteudo(r),
    );
  }

  Widget _conteudo(ResumoPatrocinio r) {
    final disponiveis = r.elegiveis.where((e) => !e.patrocinadoPorOutro).toList();
    final selGalpoes = disponiveis.where((e) => _selecionados.contains(e.produtorId)).fold<int>(0, (s, e) => s + e.galpoes);
    return GxPagina(
      onRefresh: () async => ref.invalidate(patrociniosProvider(widget.base)),
      children: [
        if (widget.cabecalho)
          const GxCabecalho(
            titulo: 'Patrocínios',
            descricao:
                'Pague o plano de cooperados escolhidos numa fatura única. A faixa é calculada pelo total de galpões patrocinados.',
          ),
        _Resumo(r: r),
        if (r.faturaEmAberto != null)
          GxFaixa(
            tom: r.faturaEmAberto!.vencida ? GxTom.erro : GxTom.aviso,
            titulo: r.faturaEmAberto!.vencida ? 'Fatura consolidada vencida' : 'Fatura consolidada em aberto',
            texto:
                '${formatarCentavos(r.faturaEmAberto!.valorCentavos)} com vencimento em ${formatarData(r.faturaEmAberto!.vencimento)}.',
            acao: 'Ver fatura',
            onAcao: () => context.push('/conta/faturas/${r.faturaEmAberto!.id}'),
          ),
        GxSecao(
          titulo: 'Patrocinados',
          subtitulo: r.patrocinados.isEmpty ? null : plural(r.patrocinados.length, 'produtor', 'produtores'),
          child: r.patrocinados.isEmpty
              ? const GxVazio(
                  icone: Icons.handshake_outlined,
                  titulo: 'Nenhum patrocínio ativo',
                  texto: 'Escolha abaixo os produtores cujo plano você quer pagar.',
                )
              : Column(
                  children: [
                    for (var i = 0; i < r.patrocinados.length; i++) ...[
                      if (i > 0) const Divider(height: 1, color: GranjexCores.linha),
                      _LinhaProdutor(
                        key: Key('patrocinado_${r.patrocinados[i].produtorId}'),
                        nome: r.patrocinados[i].nome,
                        detalhe:
                            '${plural(r.patrocinados[i].galpoes, 'galpão', 'galpões')} · desde ${formatarData(r.patrocinados[i].desde)}',
                        trailing: widget.podeEditar
                            ? TextButton(
                                style: TextButton.styleFrom(foregroundColor: GranjexCores.erro),
                                onPressed: () => _encerrar(r.patrocinados[i]),
                                child: const Text('Encerrar'),
                              )
                            : null,
                      ),
                    ],
                  ],
                ),
        ),
        if (widget.podeEditar)
          GxSecao(
            titulo: 'Adicionar ao patrocínio',
            subtitulo: 'Produtores que você acompanha e ainda pagam o próprio plano.',
            child: r.elegiveis.isEmpty
                ? const GxVazio(
                    icone: Icons.person_search_outlined,
                    titulo: 'Ninguém disponível',
                    texto: 'Todos os seus produtores já estão patrocinados.',
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final e in r.elegiveis)
                        CheckboxListTile(
                          key: Key('elegivel_${e.produtorId}'),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _selecionados.contains(e.produtorId),
                          onChanged: e.patrocinadoPorOutro
                              ? null
                              : (v) => setState(() {
                                    if (v == true) {
                                      _selecionados.add(e.produtorId);
                                    } else {
                                      _selecionados.remove(e.produtorId);
                                    }
                                  }),
                          title: Text(e.nome),
                          subtitle: Text(e.patrocinadoPorOutro
                              ? 'Já patrocinado por outro patrocinador'
                              : plural(e.galpoes, 'galpão', 'galpões')),
                        ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _selecionados.isEmpty
                                  ? 'Selecione um ou mais produtores.'
                                  : '${plural(_selecionados.length, 'produtor selecionado', 'produtores selecionados')} · +${plural(selGalpoes, 'galpão', 'galpões')}',
                              style: const TextStyle(color: GranjexCores.cinzaTexto),
                            ),
                          ),
                          FilledButton.icon(
                            key: const Key('patrocinar_selecionados'),
                            onPressed: _selecionados.isEmpty || _salvando ? null : () => _patrocinar(r),
                            icon: const Icon(Icons.handshake_outlined),
                            label: const Text('Patrocinar'),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo({required this.r});

  final ResumoPatrocinio r;

  @override
  Widget build(BuildContext context) {
    Widget bloco(String rotulo, String valor, {String? detalhe, Key? chave}) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: GranjexCores.linha),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rotulo, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
                const SizedBox(height: 4),
                Text(valor,
                    key: chave,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: GranjexCores.verdeMata)),
                if (detalhe != null)
                  Text(detalhe, maxLines: 2, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 12)),
              ],
            ),
          ),
        );
    final blocos = [
      bloco('Galpões patrocinados', '${r.galpoesPatrocinados}',
          detalhe: plural(r.patrocinados.length, 'produtor', 'produtores')),
      bloco('Plano calculado', r.plano?.nome ?? '—',
          detalhe: r.plano == null ? 'Sem patrocínio ativo' : faixaGalpoes(r.plano!.maxGalpoes)),
      bloco('Valor mensal', formatarCentavos(r.valorMensalCentavos),
          chave: const Key('patrocinio_valor'),
          detalhe: r.assinatura?.periodoFim != null ? 'Renova em ${formatarData(r.assinatura!.periodoFim)}' : 'Fatura única'),
    ];
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 560) {
        return Column(children: [
          for (var i = 0; i < blocos.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(children: [blocos[i]]),
          ],
        ]);
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [blocos[0], const SizedBox(width: 12), blocos[1], const SizedBox(width: 12), blocos[2]],
        ),
      );
    });
  }
}

class _LinhaProdutor extends StatelessWidget {
  const _LinhaProdutor({super.key, required this.nome, required this.detalhe, this.trailing});

  final String nome;
  final String detalhe;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: GranjexCores.ambarClaro,
            foregroundColor: GranjexCores.ambarQueimado,
            child: Text(nome.isEmpty ? '?' : nome[0].toUpperCase()),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nome, style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.tinta)),
                Text(detalhe, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
