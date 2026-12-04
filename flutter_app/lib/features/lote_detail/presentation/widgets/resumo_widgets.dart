import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/cores_indicadores.dart';

String _dataBr(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Legenda dos indicadores: GPD, desvio, CA e IEP sao da data da ultima
/// pesagem (D21), nao de hoje.
String legendaPesagem(Indicadores i) {
  final idade = i.idadePesagem;
  if (idade == null) return '';
  final buf = StringBuffer('Indicadores da pesagem do dia $idade');
  if (i.dataPesagem != null) buf.write(' (${_dataBr(i.dataPesagem!)})');
  final dias = i.diasDesdePesagem;
  if (dias != null && dias > 0) {
    buf.write(dias == 1 ? ', há 1 dia' : ', há $dias dias');
  }
  if (i.curvaReferencia != null) {
    buf.write(' · ${i.curvaReferencia}');
    if (i.curvaStatus != null) buf.write(' (${i.curvaStatus})');
  }
  return buf.toString();
}

/// Card da projecao de peso ate o abate (REQ-003).
class ProjecaoPesoCard extends StatelessWidget {
  const ProjecaoPesoCard({super.key, required this.projecao});

  final ProjecaoPeso projecao;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desvio = projecao.desvioPadraoAbatePct;
    return Semantics(
      container: true,
      label: 'Projeção de peso: ${projecao.mensagem}',
      child: Card(
        key: const Key('card_projecao_peso'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.timeline, color: AppColors.secondary),
                const SizedBox(width: 8),
                Text('Projeção até o abate',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 8),
              Text(projecao.mensagem, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 8),
              Wrap(spacing: 16, runSpacing: 4, children: [
                if (projecao.pesoHojeG != null)
                  Text('Estimado hoje: ${NumberUtils.formatWeight(projecao.pesoHojeG!)}',
                      style: theme.textTheme.bodySmall),
                if (projecao.pesoPadraoAbateG != null)
                  Text(
                    'Padrão no abate: ${NumberUtils.formatWeight(projecao.pesoPadraoAbateG!)}'
                    '${desvio != null ? ' (${desvio >= 0 ? '+' : ''}${NumberUtils.formatDecimal(desvio, 1)}%)' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(color: CoresIndicadores.desvioPeso(desvio)),
                  ),
              ]),
              if (projecao.baseCalculo == 'ritmo_entre_pesagens')
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Ritmo calculado entre as duas últimas pesagens.',
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Indicadores oficiais do abate (D22).
class FechamentoOficialCard extends StatelessWidget {
  const FechamentoOficialCard({super.key, required this.fechamento});

  final FechamentoOficial fechamento;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = fechamento;
    Widget linha(String rotulo, String valor, {Color? cor}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(rotulo, style: theme.textTheme.bodySmall)),
            Text(valor, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: cor)),
          ]),
        );
    return Card(
      key: const Key('card_fechamento_oficial'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fechamento oficial (${_dataBr(f.dataFechamento)}, ${f.idadeDias} dias)',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            linha('Aves entregues', NumberUtils.formatInt(f.avesEntregues)),
            linha('Peso médio entregue', NumberUtils.formatWeight(f.pesoMedioEntregueG)),
            linha('Viabilidade', NumberUtils.formatPercentage(f.viabilidadePct, decimals: 2)),
            linha('Consumo líquido', '${NumberUtils.formatDecimal(f.consumoLiquidoKg, 0)} kg'),
            if (f.sobraRacaoKg > 0) linha('Sobra de ração', '${NumberUtils.formatDecimal(f.sobraRacaoKg, 0)} kg'),
            if (f.gpdG != null) linha('GPD', '${NumberUtils.formatDecimal(f.gpdG!, 1)} g/dia'),
            if (f.ca != null) linha('CA', NumberUtils.formatDecimal(f.ca!, 3)),
            if (f.iep != null)
              linha('IEP', '${NumberUtils.formatDecimal(f.iep!, 1)}${f.classificacaoIep != null ? ' (${f.classificacaoIep})' : ''}',
                  cor: CoresIndicadores.iep(f.classificacaoIep)),
            if (f.carenciaJustificativa != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Abate em carência: ${f.carenciaJustificativa}',
                    style: theme.textTheme.bodySmall?.copyWith(color: AppColors.warning)),
              ),
          ],
        ),
      ),
    );
  }
}
