import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/widgets/acoes_diarias.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/cores_indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/estado_indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/permissao_lote.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/widgets/outros_registros.dart';

String _dataBr(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Legenda dos indicadores: GPD, desvio, CA e IEP são da data da última
/// pesagem (D21), não de hoje.
String legendaPesagem(Indicadores i) {
  final idade = i.idadePesagem;
  if (idade == null) return '';
  final buf = StringBuffer('Indicadores da pesagem aos $idade ${idade == 1 ? 'dia' : 'dias'}');
  if (i.dataPesagem != null) buf.write(' (${_dataBr(i.dataPesagem!)})');
  final dias = i.diasDesdePesagem;
  if (dias != null && dias > 0) {
    buf.write(dias == 1 ? ', há 1 dia' : ', há $dias dias');
  }
  // curvaStatus ("a validar") é controle interno e não vai para a tela.
  if (i.curvaReferencia != null) {
    buf.write(' · ${i.curvaReferencia}');
  }
  return buf.toString();
}

/// Cartão compacto de indicador: valor grande + unidade, comparação com o
/// padrão/meta e estado (ícone + texto). Sem altura fixa: na grade, a linha
/// toma a altura do cartão mais alto e nada é cortado.
class IndicadorResumoCard extends StatelessWidget {
  const IndicadorResumoCard({
    super.key,
    required this.rotulo,
    required this.valor,
    this.unidade,
    this.comparacao,
    this.estado,
    this.icone,
  });

  final String rotulo;
  final String valor;
  final String? unidade;

  /// Referência ("Padrão 1.080 g · −2,8%", "ref. até 2,50%").
  final String? comparacao;

  /// Julgamento do valor; `null` quando não há referência.
  final GranjexEstado? estado;
  final IconData? icone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alerta = estado == GranjexEstado.atencao || estado == GranjexEstado.critico;
    final semantica = [rotulo, unidade == null ? valor : '$valor $unidade', ?comparacao, ?estado?.rotulo].join(', ');

    return Semantics(
      container: true,
      label: semantica,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          GranjexEspaco.md + 2,
          GranjexEspaco.md,
          GranjexEspaco.md + 2,
          GranjexEspaco.md,
        ),
        decoration: BoxDecoration(
          color: GranjexCores.branco,
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          border: Border.all(color: alerta ? estado!.cor : GranjexCores.linha, width: alerta ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (icone != null) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(icone, size: 18, color: GranjexCores.cinzaTexto),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        rotulo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: GranjexCores.cinzaTexto,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: valor,
                          style: const TextStyle(
                            fontFamily: GranjexFontes.titulo,
                            fontFamilyFallback: GranjexFontes.fallback,
                            fontSize: 30,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                            color: GranjexCores.tinta,
                          ),
                        ),
                        if (unidade != null)
                          TextSpan(
                            text: ' $unidade',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: GranjexCores.cinzaTexto,
                            ),
                          ),
                      ],
                    ),
                    maxLines: 1,
                  ),
                ),
                if (comparacao != null) ...[
                  const SizedBox(height: 2),
                  Text(comparacao!, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
            if (estado != null)
              Padding(
                padding: const EdgeInsets.only(top: GranjexEspaco.sm),
                child: EstadoSelo(estado: estado!, compacto: true),
              ),
          ],
        ),
      ),
    );
  }
}

/// Faixa de uma linha com a situação geral do lote, para quem chega na
/// granja e precisa saber em 3 segundos se algo saiu do esperado.
class SituacaoLoteFaixa extends StatelessWidget {
  const SituacaoLoteFaixa({super.key, required this.estado, required this.texto});

  final GranjexEstado estado;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: estado != GranjexEstado.ok,
      child: Container(
        key: const Key('resumo_situacao'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md, vertical: 10),
        decoration: BoxDecoration(
          color: estado.fundo,
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          border: Border(left: BorderSide(color: estado.cor, width: 4)),
        ),
        child: Row(
          children: [
            Icon(estado.icone, color: estado.cor, size: 24),
            const SizedBox(width: GranjexEspaco.sm + 2),
            Expanded(
              child: Text(
                texto,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: estado == GranjexEstado.ok ? GranjexCores.verdeMata : estado.cor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Botões grandes para o registro do dia (luva, sol forte): 2 por linha no
/// celular, 4 no desktop. Só aparece para quem pode registrar no lote.
class AcoesRegistroLote extends StatelessWidget {
  const AcoesRegistroLote({super.key, required this.loteId});

  final String loteId;

  static const acoes = [
    (chave: 'mortalidade', rotulo: 'Mortalidade', icone: Icons.heart_broken_outlined, rota: RouteNames.novaMortalidade),
    (chave: 'racao', rotulo: 'Ração', icone: Icons.grain, rota: RouteNames.novoConsumo),
    (chave: 'agua', rotulo: 'Água', icone: Icons.water_drop_outlined, rota: RouteNames.novoConsumoAgua),
    (chave: 'pesagem', rotulo: 'Pesagem', icone: Icons.monitor_weight_outlined, rota: RouteNames.novaPesagem),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const Key('acoes_registro'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TituloSecao('Registrar hoje'),
        GradeResponsiva(
          larguraMinima: 150,
          espaco: GranjexEspaco.sm,
          children: [
            for (final a in acoes)
              Semantics(
                button: true,
                label: 'Registrar ${a.rotulo.toLowerCase()}',
                excludeSemantics: true,
                child: Material(
                  color: GranjexCores.verdeBroto,
                  borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
                  child: InkWell(
                    key: Key('acao_registrar_${a.chave}'),
                    borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
                    onTap: () => context.pushNamed(a.rota, pathParameters: {'loteId': loteId}),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(a.icone, color: GranjexCores.verdeCampo, size: 24),
                            const SizedBox(width: GranjexEspaco.sm),
                            Flexible(
                              child: Text(
                                a.rotulo,
                                style: theme.textTheme.labelLarge?.copyWith(color: GranjexCores.verdeMata),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Visão simples do produtor: as três ações do dia em botões grandes
/// (receber ração, pesagem, mortalidade). Consumo, água, foto de anotação,
/// visita e WhatsApp ficam em "Outros registros" (o + some no Resumo).
class AcoesDiariasLote extends ConsumerWidget {
  const AcoesDiariasLote({super.key, required this.loteId});

  final String loteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      key: const Key('acoes_registro'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TituloSecao('Registrar hoje'),
        BotoesAcoesDiarias(
          prefixoChave: 'acao_registrar',
          onAcao: (a) => context.pushNamed(a.rota, pathParameters: {'loteId': loteId}),
        ),
        const SizedBox(height: GranjexEspaco.sm),
        // Consumo, água, foto, visita e WhatsApp: no lugar do + flutuante,
        // que no celular cobria os cartões do Resumo.
        OutlinedButton.icon(
          key: const Key('acao_outros_registros'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          onPressed: () => mostrarOutrosRegistros(
            context,
            loteId: loteId,
            podeVisita: podeGravarNoLote(ref, loteId, NivelEscrita.visita),
          ),
          icon: const Icon(Icons.add),
          label: const Text('Outros registros'),
        ),
      ],
    );
  }
}

/// Cartão da projeção de peso até o abate (REQ-003).
class ProjecaoPesoCard extends StatelessWidget {
  const ProjecaoPesoCard({super.key, required this.projecao});

  final ProjecaoPeso projecao;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desvio = projecao.desvioPadraoAbatePct;
    final estado = estadoDaCor(CoresIndicadores.desvioPeso(desvio));
    return Semantics(
      container: true,
      label: 'Projeção de peso: ${projecao.mensagem}',
      child: Card(
        key: const Key('card_projecao_peso'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(GranjexEspaco.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.timeline, color: GranjexCores.verdeCampo),
                  const SizedBox(width: GranjexEspaco.sm),
                  Expanded(child: Text('Projeção até o abate', style: theme.textTheme.titleLarge)),
                ],
              ),
              const SizedBox(height: GranjexEspaco.sm),
              Text(projecao.mensagem, style: theme.textTheme.bodyMedium),
              const SizedBox(height: GranjexEspaco.sm),
              Wrap(
                spacing: GranjexEspaco.lg,
                runSpacing: GranjexEspaco.xs,
                children: [
                  if (projecao.pesoHojeG != null)
                    Text(
                      'Estimado hoje: ${NumberUtils.formatWeight(projecao.pesoHojeG!)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  if (projecao.pesoPadraoAbateG != null)
                    Text(
                      'Padrão no abate: ${NumberUtils.formatWeight(projecao.pesoPadraoAbateG!)}'
                      '${desvio != null ? ' (${desvio >= 0 ? '+' : ''}${NumberUtils.formatDecimal(desvio, 1)}%)' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: estado?.cor ?? GranjexCores.cinzaTexto,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              if (estado != null && estado != GranjexEstado.ok) ...[
                const SizedBox(height: GranjexEspaco.sm),
                EstadoSelo(estado: estado, compacto: true),
              ],
              if (_notaBase(projecao.baseCalculo) case final nota?)
                Padding(
                  padding: const EdgeInsets.only(top: GranjexEspaco.xs),
                  child: Text(nota, style: theme.textTheme.bodySmall),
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
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(rotulo, style: theme.textTheme.bodySmall)),
          Text(
            valor,
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: cor),
          ),
        ],
      ),
    );
    final iep = estadoDaCor(CoresIndicadores.iep(f.classificacaoIep));
    return Card(
      key: const Key('card_fechamento_oficial'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(GranjexEspaco.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.verified_outlined, color: GranjexCores.verdeCampo),
                const SizedBox(width: GranjexEspaco.sm),
                Expanded(
                  child: Text(
                    'Fechamento oficial (${_dataBr(f.dataFechamento)}, ${f.idadeDias} dias)',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: GranjexEspaco.sm),
            linha('Aves entregues', NumberUtils.formatInt(f.avesEntregues)),
            linha('Peso médio entregue', NumberUtils.formatWeight(f.pesoMedioEntregueG)),
            linha('Viabilidade', NumberUtils.formatPercentage(f.viabilidadePct, decimals: 2)),
            linha('Consumo líquido', '${NumberUtils.formatDecimal(f.consumoLiquidoKg, 0)} kg'),
            if (f.sobraRacaoKg > 0) linha('Sobra de ração', '${NumberUtils.formatDecimal(f.sobraRacaoKg, 0)} kg'),
            if (f.gpdG != null) linha('GPD', '${NumberUtils.formatDecimal(f.gpdG!, 1)} g/dia'),
            if (f.ca != null) linha('CA', NumberUtils.formatDecimal(f.ca!, 3)),
            if (f.iep != null)
              linha(
                'IEP',
                '${NumberUtils.formatDecimal(f.iep!, 1)}${f.classificacaoIep != null ? ' (${f.classificacaoIep})' : ''}',
                cor: iep?.cor,
              ),
            if (f.carenciaJustificativa != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: EstadoSelo(
                  estado: GranjexEstado.atencao,
                  texto: 'Abate em carência: ${f.carenciaJustificativa}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Como a projeção foi calculada, em linguagem do produtor.
String? _notaBase(String? base) => switch (base) {
  'curva_padrao' => 'Segue a curva da linhagem, com o mesmo desempenho da última pesagem.',
  'ritmo_entre_pesagens' => 'Ritmo calculado entre as duas últimas pesagens.',
  _ => null,
};
