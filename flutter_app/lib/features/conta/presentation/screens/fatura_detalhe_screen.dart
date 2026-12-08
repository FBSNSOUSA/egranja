import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';

import '../../domain/conta_models.dart';
import '../providers/conta_providers.dart';
import '../widgets/cobranca_ui.dart';
import '../widgets/fatura_widgets.dart';

/// Detalhe da fatura: valor, itens, PIX copia-e-cola, boleto, link de
/// pagamento, PDF e segunda via.
class FaturaDetalheScreen extends ConsumerStatefulWidget {
  const FaturaDetalheScreen({super.key, required this.faturaId});

  final String faturaId;

  @override
  ConsumerState<FaturaDetalheScreen> createState() => _FaturaDetalheScreenState();
}

class _FaturaDetalheScreenState extends ConsumerState<FaturaDetalheScreen> {
  Fatura? _atualizada;
  bool _gerando = false;
  bool _baixando = false;
  bool _simulando = false;

  Future<void> _segundaVia() async {
    setState(() => _gerando = true);
    try {
      final f = await ref.read(contaApiProvider).segundaVia(widget.faturaId);
      if (!mounted) return;
      setState(() => _atualizada = f);
      ref.invalidate(minhasFaturasProvider);
      mostrarMensagem(context, 'Segunda via gerada. Use o PIX ou o boleto atualizados.');
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    } finally {
      if (mounted) setState(() => _gerando = false);
    }
  }

  Future<void> _simularPagamento(Fatura f) async {
    setState(() => _simulando = true);
    try {
      await ref.read(contaApiProvider).devPagarFatura(f.id);
      if (!mounted) return;
      setState(() => _atualizada = null);
      ref.invalidate(faturaProvider(widget.faturaId));
      ref.invalidate(minhasFaturasProvider);
      ref.invalidate(estadoContaProvider);
      ref.invalidate(estadoContaBannerProvider);
      mostrarMensagem(context, 'Pagamento simulado. A fatura foi marcada como paga.');
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    } finally {
      if (mounted) setState(() => _simulando = false);
    }
  }

  Future<void> _baixarPdf(Fatura f) async {
    setState(() => _baixando = true);
    try {
      final bytes = await ref.read(contaApiProvider).faturaPdf(f.id);
      final arq = ArquivoRelatorio(
        bytes: Uint8List.fromList(bytes),
        nome: 'fatura-granjex-${f.id.substring(0, f.id.length.clamp(0, 8))}.pdf',
        mimeType: 'application/pdf',
      );
      if (!arq.pareceSerPdf) throw const FormatException('O arquivo recebido não é um PDF.');
      await ref.read(compartilharFaturaProvider)(arq, texto: '${tituloFatura(f)} - Granjex');
    } catch (e) {
      if (mounted) {
        mostrarMensagem(context, e is FormatException ? e.message : mensagemConta(e), erro: true);
      }
    } finally {
      if (mounted) setState(() => _baixando = false);
    }
  }

  Future<void> _copiar(String texto, String oque) async {
    await Clipboard.setData(ClipboardData(text: texto));
    if (mounted) mostrarMensagem(context, '$oque copiado.');
  }

  Future<void> _abrir(String url) async {
    final ok = await ref.read(abrirLinkProvider)(url);
    if (!ok && mounted) mostrarMensagem(context, 'Não foi possível abrir o link.', erro: true);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(faturaProvider(widget.faturaId));
    // O título ("Fatura") vem da AppBar do shell.
    return Scaffold(
      backgroundColor: GranjexCores.papel,
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => GxErro(
          mensagem: mensagemConta(e),
          onRetry: () => ref.invalidate(faturaProvider(widget.faturaId)),
        ),
        data: (f0) => _conteudo(_atualizada ?? f0),
      ),
    );
  }

  Widget _conteudo(Fatura f) {
    final aberta = f.emAberto;
    return GxPagina(
      maxWidth: 760,
      children: [
        // Gateway simulado: boleto e Pix abaixo não são cobranças reais.
        if (f.ambienteTeste)
          const GxFaixa(
            key: Key('fatura_ambiente_teste'),
            tom: GxTom.info,
            titulo: 'Ambiente de teste',
            texto: 'Esta fatura não é uma cobrança real: o boleto e o Pix são de exemplo e nenhum valor será debitado.',
          ),
        _Resumo(fatura: f),
        if (aberta && f.vencida)
          const GxFaixa(
            tom: GxTom.erro,
            titulo: 'Fatura vencida',
            texto: 'Pague para evitar o bloqueio de novos registros. Seus dados continuam disponíveis para consulta e exportação.',
          ),
        if (aberta) _pagamento(f),
        if (f.itens.isNotEmpty) _itens(f),
        GxSecao(
          titulo: 'Documentos',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _linhaInfo(Icons.description_outlined, 'Nota fiscal de serviço', _textoNfse(f)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('fatura_pdf'),
                    onPressed: _baixando ? null : () => _baixarPdf(f),
                    icon: _baixando
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Baixar PDF'),
                  ),
                  if (f.nfseUrl != null)
                    OutlinedButton.icon(
                      onPressed: () => _abrir(f.nfseUrl!),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Ver nota fiscal'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _textoNfse(Fatura f) {
    switch (f.nfseStatus) {
      case 'emitida':
        return 'Emitida';
      case 'agendada':
        return 'Será emitida após a confirmação do pagamento';
      case 'erro':
        return 'Houve um problema na emissão; nossa equipe foi avisada';
      default:
        return f.status == 'paga' ? 'Em processamento' : 'Emitida após o pagamento';
    }
  }

  Widget _pagamento(Fatura f) {
    final temPix = f.pixCopiaCola != null;
    final temBoleto = f.linhaDigitavel != null || f.boletoUrl != null;
    return GxSecao(
      titulo: 'Como pagar',
      subtitulo: 'Forma escolhida: ${rotuloForma(f.formaPagamento)}',
      acao: TextButton.icon(
        key: const Key('fatura_segunda_via'),
        onPressed: _gerando ? null : _segundaVia,
        icon: _gerando
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.autorenew),
        label: const Text('Gerar segunda via'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (temPix) ...[
            _blocoCopiavel(
              icone: Icons.pix,
              titulo: 'PIX copia e cola',
              valor: f.pixCopiaCola!,
              botao: 'Copiar código PIX',
              chave: const Key('fatura_copiar_pix'),
              qr: f.pixQrcodeBase64,
            ),
            const SizedBox(height: 12),
          ],
          if (temBoleto) ...[
            if (f.linhaDigitavel != null)
              _blocoCopiavel(
                icone: Icons.receipt_outlined,
                titulo: 'Linha digitável do boleto',
                valor: f.linhaDigitavel!,
                botao: 'Copiar linha digitável',
                chave: const Key('fatura_copiar_boleto'),
              ),
            if (f.boletoUrl != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _abrir(f.boletoUrl!),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Abrir boleto'),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (f.linkPagamento != null)
            FilledButton.icon(
              key: const Key('fatura_link_pagamento'),
              onPressed: () => _abrir(f.linkPagamento!),
              icon: const Icon(Icons.payments_outlined),
              label: Text(f.formaPagamento == 'cartao' ? 'Pagar com cartão' : 'Abrir página de pagamento'),
            ),
          if (!temPix && !temBoleto && f.linkPagamento == null)
            const GxFaixa(
              tom: GxTom.info,
              titulo: 'Dados de pagamento indisponíveis',
              texto: 'Toque em "Gerar segunda via" para receber um PIX e um boleto atualizados.',
            ),
          // Só em desenvolvimento (gateway fake): o servidor marca a fatura
          // como simulável e o pagamento é confirmado como se o webhook chegasse.
          if (f.simulavel) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('fatura_simular_pagamento'),
              onPressed: _simulando ? null : () => _simularPagamento(f),
              icon: _simulando
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.science_outlined),
              label: const Text('Simular pagamento (desenvolvimento)'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _blocoCopiavel({
    required IconData icone,
    required String titulo,
    required String valor,
    required String botao,
    required Key chave,
    String? qr,
  }) {
    Widget? imagem;
    if (qr != null) {
      try {
        imagem = Image.memory(base64Decode(qr), width: 148, height: 148, gaplessPlayback: true);
      } catch (_) {
        imagem = null;
      }
    }
    final texto = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(icone, size: 18, color: GranjexCores.verdeCampo),
          const SizedBox(width: 6),
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700, color: GranjexCores.tinta)),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: GranjexCores.papel,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: GranjexCores.linha),
          ),
          child: SelectableText(
            valor,
            maxLines: 3,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13, color: GranjexCores.tinta),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: chave,
            onPressed: () => _copiar(valor, titulo.startsWith('PIX') ? 'Código PIX' : 'Linha digitável'),
            icon: const Icon(Icons.copy, size: 18),
            label: Text(botao),
          ),
        ),
      ],
    );
    if (imagem == null) return texto;
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 480) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Center(child: imagem), const SizedBox(height: 8), texto]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [imagem!, const SizedBox(width: 16), Expanded(child: texto)]);
    });
  }

  Widget _itens(Fatura f) {
    return GxSecao(
      titulo: 'O que está sendo cobrado',
      child: Column(
        children: [
          for (final it in f.itens)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(it.produtorNome ?? it.descricao,
                            style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.tinta)),
                        if (it.produtorNome != null || it.galpoes != null)
                          Text(
                            [
                              if (it.produtorNome != null) it.descricao,
                              if (it.galpoes != null) plural(it.galpoes!, 'galpão', 'galpões'),
                            ].where((e) => e.isNotEmpty).join(' · '),
                            style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13),
                          ),
                      ],
                    ),
                  ),
                  if (it.valorCentavos != null)
                    Text(formatarCentavos(it.valorCentavos!), style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          const Divider(color: GranjexCores.linha),
          Row(
            children: [
              const Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.w700))),
              Text(formatarCentavos(f.valorCentavos), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _linhaInfo(IconData icone, String rotulo, String valor) => Row(
        children: [
          Icon(icone, size: 20, color: GranjexCores.cinzaTexto),
          const SizedBox(width: 8),
          Expanded(child: Text(rotulo, style: const TextStyle(color: GranjexCores.cinzaTexto))),
          Flexible(
            child: Text(valor,
                textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.tinta)),
          ),
        ],
      );
}

class _Resumo extends StatelessWidget {
  const _Resumo({required this.fatura});

  final Fatura fatura;

  @override
  Widget build(BuildContext context) {
    final f = fatura;
    Widget dado(String rotulo, String valor) => Padding(
          padding: const EdgeInsets.only(right: 24, top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rotulo, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 12)),
              const SizedBox(height: 2),
              Text(valor, style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.tinta)),
            ],
          ),
        );
    return GxSecao(
      titulo: tituloFatura(f),
      subtitulo: f.pagadorNome.isNotEmpty ? 'Pagador: ${f.pagadorNome}' : null,
      acao: seloFatura(f),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(formatarCentavos(f.valorCentavos),
              key: const Key('fatura_valor'),
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: GranjexCores.verdeMata)),
          Wrap(
            children: [
              dado('Vencimento', formatarData(f.vencimento)),
              if (f.periodoInicio != null)
                dado('Período', '${formatarData(f.periodoInicio)} a ${formatarData(f.periodoFim)}'),
              dado('Forma de pagamento', rotuloForma(f.formaPagamento)),
              if (f.pagaEm != null) dado('Paga em', formatarData(f.pagaEm)),
            ],
          ),
          if (f.descricao.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(f.descricao, style: const TextStyle(color: GranjexCores.cinzaTexto)),
          ],
        ],
      ),
    );
  }
}
