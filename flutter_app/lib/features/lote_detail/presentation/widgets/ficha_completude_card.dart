import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/lote_detail/data/ficha_api.dart';
import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';
import 'ficha_widgets.dart';
import 'registro_form_layout.dart';

/// Botão "Ficha para a integradora" (D139): baixa o PDF de 4 páginas, espelho
/// da ficha do lote (D134), e abre o compartilhamento do aparelho. Precisa de
/// conexão (o PDF é gerado no servidor).
class BotaoFichaIntegradora extends ConsumerStatefulWidget {
  const BotaoFichaIntegradora({super.key, required this.loteId, this.preenchido = true});

  final String loteId;

  /// Botão cheio (destaque) ou contornado.
  final bool preenchido;

  @override
  ConsumerState<BotaoFichaIntegradora> createState() => _BotaoFichaIntegradoraState();
}

class _BotaoFichaIntegradoraState extends ConsumerState<BotaoFichaIntegradora> {
  bool _baixando = false;

  Future<void> _compartilhar() async {
    setState(() => _baixando = true);
    try {
      final svc = ref.read(relatorioArquivoServiceProvider);
      final pdf = await svc.baixarFichaPdf(widget.loteId);
      await svc.compartilhar(pdf, texto: 'Ficha do lote para a integradora');
    } catch (_) {
      if (mounted) {
        mostrarErroRegistro(context, 'Não foi possível gerar a ficha. Ela é montada no servidor: confira a conexão.');
      }
    } finally {
      if (mounted) setState(() => _baixando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final icone = _baixando
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(Icons.picture_as_pdf_outlined);
    const rotulo = Text('Ficha para a integradora');
    final acao = _baixando ? null : _compartilhar;
    return Semantics(
      label: 'Gerar o PDF da ficha do lote e compartilhar',
      button: true,
      child: widget.preenchido
          ? FilledButton.icon(
              key: const Key('ficha_integradora_pdf'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: acao,
              icon: icone,
              label: rotulo,
            )
          : OutlinedButton.icon(
              key: const Key('ficha_integradora_pdf'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: acao,
              icon: icone,
              label: rotulo,
            ),
    );
  }
}

/// Ícone e cor de cada situação da completude (D136).
(IconData, Color, String) situacaoItemFicha(String situacao) => switch (situacao) {
      'ok' => (Icons.check_circle, AppColors.success, 'Lançado'),
      'parcial' => (Icons.timelapse, AppColors.warning, 'Em parte'),
      'falta' => (Icons.error_outline, AppColors.danger, 'Falta'),
      'depois' => (Icons.schedule, AppColors.textSecondary, 'No fechamento'),
      _ => (Icons.remove_circle_outline, AppColors.textSecondary, 'Só se houver'),
    };

/// Indicador de completude da ficha por página (D136) e o botão do PDF.
class CompletudeFichaCard extends ConsumerWidget {
  const CompletudeFichaCard({super.key, required this.loteId});

  final String loteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const titulo = 'Ficha para a integradora';
    const icone = Icons.fact_check_outlined;
    final theme = Theme.of(context);
    final botao = Padding(
      padding: const EdgeInsets.only(top: GranjexEspaco.sm),
      child: Align(alignment: Alignment.centerLeft, child: BotaoFichaIntegradora(loteId: loteId)),
    );
    return ref.watch(completudeFichaProvider(loteId)).when(
          loading: () => FichaCard(titulo: titulo, icone: icone, children: [const LinearProgressIndicator(), botao]),
          error: (_, _) => FichaCard(
            key: const Key('card_completude_ficha'),
            titulo: titulo,
            icone: icone,
            children: [
              Row(children: [
                Expanded(
                  child: Text('A conferência do que falta vem do servidor. Sem conexão agora.',
                      style: theme.textTheme.bodySmall),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(completudeFichaProvider(loteId)),
                  child: const Text('Tentar de novo'),
                ),
              ]),
              botao,
            ],
          ),
          data: (c) => FichaCard(
            key: const Key('card_completude_ficha'),
            titulo: titulo,
            icone: icone,
            children: [
              Text(
                c.completa
                    ? 'Tudo o que já é devido está lançado.'
                    : '${NumberUtils.formatInt(c.pendentes)} '
                        '${NumberUtils.pluralizar(c.pendentes, 'pendência', 'pendências')} · '
                        '${NumberUtils.formatInt(c.lancados)} de ${NumberUtils.formatInt(c.devidos)} blocos lançados',
                key: const Key('completude_resumo'),
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: GranjexEspaco.xs),
              Semantics(
                label: 'Ficha ${c.percentual.round()}% lançada',
                child: LinearProgressIndicator(
                  value: (c.percentual / 100).clamp(0, 1).toDouble(),
                  minHeight: 6,
                  color: c.completa ? AppColors.success : AppColors.warning,
                ),
              ),
              if (!c.completa && c.diasParaAbate <= 7)
                Padding(
                  padding: const EdgeInsets.only(top: GranjexEspaco.sm),
                  child: AvisoRegistro(
                    key: const Key('completude_aviso_abate'),
                    estado: GranjexEstado.atencao,
                    texto: c.diasParaAbate > 0
                        ? 'Faltam ${c.diasParaAbate} ${NumberUtils.pluralizar(c.diasParaAbate, 'dia', 'dias')} '
                            'para o abate previsto. A ficha volta para a integradora no 1º caminhão.'
                        : 'Abate previsto chegando. A ficha volta para a integradora no 1º caminhão.',
                  ),
                ),
              const SizedBox(height: GranjexEspaco.sm),
              for (final p in c.paginas) _PaginaCompletude(pagina: p),
              botao,
            ],
          ),
        );
  }
}

class _PaginaCompletude extends StatelessWidget {
  const _PaginaCompletude({required this.pagina});

  final PaginaCompletudeFicha pagina;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = pagina.pendentes == 0;
    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: Key('completude_pagina_${pagina.pagina}'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(left: GranjexEspaco.sm, bottom: GranjexEspaco.sm),
        initiallyExpanded: !ok,
        leading: Icon(ok ? Icons.check_circle : Icons.error_outline, color: ok ? AppColors.success : AppColors.warning),
        title: Text('Página ${pagina.pagina} · ${pagina.titulo}', style: theme.textTheme.bodyMedium),
        subtitle: Text(
          ok
              ? 'Em dia (${pagina.lancados} de ${pagina.devidos})'
              : 'Falta ${pagina.pendentes} de ${pagina.devidos}',
          style: theme.textTheme.bodySmall,
        ),
        children: [
          for (final it in pagina.itens)
            Builder(builder: (context) {
              final (ic, cor, rot) = situacaoItemFicha(it.situacao);
              // Sem repetir: o detalhe do servidor às vezes já traz a situação
              // ("no fechamento") ou a contagem ("3 de 3 pesagens devidas").
              final detalhe = (it.detalhe ?? '').trim();
              final repeteSituacao = detalhe.toLowerCase() == rot.toLowerCase();
              final temContagem = it.feitos != null && it.esperados != null;
              final repeteContagem = temContagem && detalhe.startsWith('${it.feitos} de ${it.esperados}');
              final contagem = temContagem && !repeteContagem ? ' (${it.feitos} de ${it.esperados})' : '';
              final extra = detalhe.isEmpty || repeteSituacao ? '' : ' · $detalhe';
              return Padding(
                key: Key('completude_item_${it.chave}'),
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(ic, size: 18, color: cor),
                  const SizedBox(width: GranjexEspaco.sm),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: it.rotulo),
                      TextSpan(
                        text: ' · $rot$contagem$extra',
                        style: theme.textTheme.bodySmall,
                      ),
                    ])),
                  ),
                ]),
              );
            }),
        ],
      ),
    );
  }
}
