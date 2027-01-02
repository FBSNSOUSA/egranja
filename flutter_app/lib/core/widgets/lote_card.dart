import 'package:flutter/material.dart';

import '../theme/granjex_tokens.dart';
import '../utils/number_utils.dart';
import 'grade_responsiva.dart';

/// Dados necessários para renderizar um [LoteCard].
///
/// Campos opcionais correspondem a dados que o backend pode ou não
/// retornar no endpoint de listagem de lotes.
class LoteCardData {
  const LoteCardData({
    required this.id,
    required this.galpaoNome,
    required this.dataAlojamento,
    required this.tipo,
    required this.linhagem,
    required this.quantidadeOriginal,
    this.mortalidadeAcumulada = 0,
    this.diasDeVida,
    this.avesVivas,
    this.ultimoPesoMedio,
    this.pesoPadraoG,
    this.status = 'ativo',
  });

  final String id;
  final String galpaoNome;
  final DateTime dataAlojamento;

  /// Sexo do lote ('Femea', 'Macho', 'Misto').
  final String tipo;
  final String linhagem;
  final int quantidadeOriginal;
  final int mortalidadeAcumulada;

  /// Status do lote: 'ativo' ou 'finalizado'.
  final String status;

  /// Dias de vida retornados pelo backend (campo `dias_de_vida`).
  /// Quando nulo, calcula a partir da data de alojamento.
  final int? diasDeVida;

  /// Aves vivas retornadas pelo backend (campo `aves_vivas`).
  /// Quando nulo, calcula a partir de quantidadeOriginal - mortalidadeAcumulada.
  final int? avesVivas;

  /// Último peso médio registrado em gramas (campo `ultimo_peso_medio`).
  final double? ultimoPesoMedio;

  /// Peso padrão da linhagem na idade da pesagem, quando o servidor envia.
  final double? pesoPadraoG;

  /// Dias de vida efetivo: usa o valor do backend ou calcula localmente.
  int get diasDeVidaEfetivo => diasDeVida ?? DateTime.now().difference(dataAlojamento).inDays;

  /// Aves vivas efetivo: usa o valor do backend ou calcula localmente.
  int get avesVivasEfetivo => avesVivas ?? (quantidadeOriginal - mortalidadeAcumulada);

  /// Mortalidade percentual acumulada.
  double get mortalidadePct {
    if (quantidadeOriginal <= 0) return 0;
    return (mortalidadeAcumulada / quantidadeOriginal) * 100;
  }

  /// Se o lote está ativo.
  bool get isAtivo => status == 'ativo';

  /// Mortalidade em nível crítico (>3% acumulada ou média diária >0,1%).
  bool get mortalidadeCritica {
    final pct = mortalidadePct;
    if (pct > 3.0) return true;
    final dias = diasDeVidaEfetivo;
    if (dias > 0 && (pct / dias) > 0.1) return true;
    return false;
  }

  /// Desvio do peso em relação ao padrão (%), quando há os dois.
  double? get desvioPesoPct {
    final p = pesoPadraoG;
    final real = ultimoPesoMedio;
    if (p == null || p <= 0 || real == null) return null;
    return (real / p - 1) * 100;
  }

  /// Estado do lote na lista: mortalidade acumulada acima de 5% é crítica,
  /// acima de 3% pede atenção; peso mais de 10% abaixo do padrão é crítico,
  /// de 5% a 10% pede atenção. Finalizado: sem julgamento (`null`).
  GranjexEstado? get estado {
    if (!isAtivo) return null;
    final m = mortalidadePct;
    final d = desvioPesoPct;
    if (m > 5 || (d != null && d < -10)) return GranjexEstado.critico;
    if (m > 3 || (d != null && d < -5)) return GranjexEstado.atencao;
    return GranjexEstado.ok;
  }
}

String _sexo(String tipo) => switch (tipo.toLowerCase()) {
  'femea' || 'fêmea' => 'Fêmea',
  'macho' => 'Macho',
  'misto' => 'Misto',
  _ => tipo,
};

/// Texto curto do selo no cartão (cabe numa linha ao lado do galpão).
String seloCurto(GranjexEstado e) => switch (e) {
  GranjexEstado.ok => 'No esperado',
  _ => e.rotulo,
};

String _dataBr(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Cartão compacto de lote para a tela inicial: galpão e estado, linhagem,
/// sexo e alojamento, e os quatro números que o técnico olha primeiro
/// (idade, aves vivas, mortalidade acumulada e peso médio). Estado sempre
/// com ícone e texto.
class LoteCard extends StatelessWidget {
  const LoteCard({super.key, required this.data, this.onTap, this.onPesagem, this.onMortalidade});

  /// Dados do lote a exibir.
  final LoteCardData data;

  /// Toque no cartão (abre o detalhe).
  final VoidCallback? onTap;

  /// Atalho para registrar pesagem (nulo = sem botão).
  final VoidCallback? onPesagem;

  /// Atalho para registrar mortalidade (nulo = sem botão).
  final VoidCallback? onMortalidade;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final estado = data.estado;
    final alerta = estado == GranjexEstado.atencao || estado == GranjexEstado.critico;
    final detalhes = [
      if (data.linhagem.isNotEmpty && data.linhagem != 'N/A') data.linhagem,
      if (data.tipo.isNotEmpty) _sexo(data.tipo),
      'alojado em ${_dataBr(data.dataAlojamento)}',
    ].join(' · ');

    final peso = data.ultimoPesoMedio;
    final desvio = data.desvioPesoPct;

    return Semantics(
      label:
          'Lote ${data.galpaoNome}, ${data.diasDeVidaEfetivo} dias, '
          '${data.avesVivasEfetivo} aves vivas, '
          'mortalidade ${NumberUtils.formatDecimal(data.mortalidadePct, 1)} por cento'
          '${estado != null ? ', ${estado.rotulo}' : ', finalizado'}',
      button: true,
      child: Hero(
        tag: 'lote_${data.id}',
        child: Material(
          type: MaterialType.transparency,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
              side: BorderSide(color: alerta ? estado!.cor : GranjexCores.linha, width: alerta ? 1.5 : 1),
            ),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(GranjexEspaco.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Nome e selo na mesma linha quando cabem; com fonte grande
                    // (ou nome longo) o selo desce para a linha de baixo em vez
                    // de espremer o nome ou vazar o cartão.
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: GranjexEspaco.sm,
                      runSpacing: GranjexEspaco.xs,
                      children: [
                        Text(
                          data.galpaoNome,
                          style: theme.textTheme.titleLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (estado != null)
                          EstadoSelo(estado: estado, compacto: true, texto: seloCurto(estado))
                        else
                          const _SeloFinalizado(),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(detalhes, style: theme.textTheme.bodySmall),
                    const SizedBox(height: GranjexEspaco.md),
                    // Números em 2 x 2: rótulos inteiros mesmo no celular (390)
                    // e na coluna estreita da grade do desktop.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _Numero(valor: '${data.diasDeVidaEfetivo}', rotulo: 'dias de vida'),
                        ),
                        Expanded(
                          child: _Numero(valor: NumberUtils.formatInt(data.avesVivasEfetivo), rotulo: 'aves vivas'),
                        ),
                      ],
                    ),
                    const SizedBox(height: GranjexEspaco.sm),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _Numero(
                            valor: NumberUtils.formatPercentage(data.mortalidadePct, decimals: 2),
                            rotulo: 'mortalidade',
                            cor: data.mortalidadePct > 3 ? estado?.cor : null,
                          ),
                        ),
                        Expanded(
                          child: _Numero(
                            valor: peso != null ? NumberUtils.formatWeight(peso) : '–',
                            rotulo: 'peso médio',
                            dica: desvio != null
                                ? '${desvio >= 0 ? '+' : ''}${NumberUtils.formatDecimal(desvio, 1)}% do padrão'
                                : (peso == null ? 'sem pesagem' : null),
                          ),
                        ),
                      ],
                    ),
                    if (data.isAtivo && (onPesagem != null || onMortalidade != null)) ...[
                      const SizedBox(height: GranjexEspaco.md),
                      Row(
                        children: [
                          if (onPesagem != null)
                            Expanded(
                              child: _Atalho(
                                icone: Icons.monitor_weight_outlined,
                                rotulo: 'Pesagem',
                                semantica: 'Registrar pesagem',
                                onTap: onPesagem!,
                              ),
                            ),
                          if (onPesagem != null && onMortalidade != null) const SizedBox(width: GranjexEspaco.sm),
                          if (onMortalidade != null)
                            Expanded(
                              child: _Atalho(
                                icone: Icons.heart_broken_outlined,
                                rotulo: 'Mortalidade',
                                semantica: 'Registrar mortalidade',
                                onTap: onMortalidade!,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero({required this.valor, required this.rotulo, this.cor, this.dica});

  final String valor;
  final String rotulo;
  final Color? cor;
  final String? dica;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: GranjexEspaco.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valor,
              maxLines: 1,
              style: TextStyle(
                fontFamily: GranjexFontes.titulo,
                fontFamilyFallback: GranjexFontes.fallback,
                fontSize: 22,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: cor ?? GranjexCores.tinta,
              ),
            ),
          ),
          Text(rotulo, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (dica != null)
            Text(
              dica!,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}

class _Atalho extends StatelessWidget {
  const _Atalho({required this.icone, required this.rotulo, required this.semantica, required this.onTap});

  final IconData icone;
  final String rotulo;
  final String semantica;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semantica,
      excludeSemantics: true,
      child: Material(
        color: GranjexCores.verdeBroto,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        child: InkWell(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icone, size: 20, color: GranjexCores.verdeCampo),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    rotulo,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(color: GranjexCores.verdeMata),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeloFinalizado extends StatelessWidget {
  const _SeloFinalizado();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF1EC),
        borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.flag_outlined, size: 16, color: GranjexCores.cinzaTexto),
          const SizedBox(width: GranjexEspaco.xs),
          Flexible(
            child: Text('Finalizado', style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}
