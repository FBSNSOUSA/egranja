import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';

String _dataBr(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

DateTime? _data(String? iso) => iso == null || iso.isEmpty ? null : DateTime.tryParse(iso);

/// Sexo do lote no jeito que se fala no galpão.
String sexoDoLote(String tipo) => switch (tipo.toLowerCase()) {
  'femea' || 'fêmea' => 'Fêmea',
  'macho' => 'Macho',
  'misto' => 'Misto',
  _ => tipo,
};

/// "em 12 dias", "hoje", "amanhã", "atrasada 2 dias".
String prazoApanha(DateTime prevista, DateTime hoje) {
  final d = DateTime(
    prevista.year,
    prevista.month,
    prevista.day,
  ).difference(DateTime(hoje.year, hoje.month, hoje.day)).inDays;
  if (d == 0) return 'hoje';
  if (d == 1) return 'amanhã';
  if (d > 1) return 'em $d dias';
  return d == -1 ? 'atrasada 1 dia' : 'atrasada ${-d} dias';
}

/// Cabeçalho do detalhe do lote: galpão, linhagem e sexo, idade, aves vivas,
/// alojamento e previsão de apanha. Usa o que houver: com os indicadores do
/// servidor ou só com o lote salvo no aparelho (sem sinal).
class LoteDetalheCabecalho extends StatelessWidget {
  const LoteDetalheCabecalho({
    super.key,
    this.lote,
    this.indicadores,
    this.hoje,
    this.compacto = false,
    this.simples = false,
  });

  final Lote? lote;
  final Indicadores? indicadores;

  /// Barra de uma linha (nome do galpão, dia e aves vivas): o celular usa
  /// ao rolar o conteúdo da aba, para devolver a altura da tela à lista.
  final bool compacto;

  /// Produtor no celular: nome e situação numa linha e os 3 números curtos
  /// ("20 dias", "19.770 aves", "apanha 24/01") noutra; linhagem, sexo,
  /// alojadas e prazo da apanha ficam para o técnico e o computador.
  final bool simples;

  /// Data de referência (testes); padrão: agora.
  final DateTime? hoje;

  @override
  Widget build(BuildContext context) {
    final l = lote;
    final i = indicadores;
    if (l == null && i == null) return const SizedBox.shrink();
    final agora = hoje ?? DateTime.now();
    final theme = Theme.of(context);

    final alojamento = _data(l?.dataAlojamento);
    final idade = i?.diasDeVida ?? l?.diasDeVida ?? (alojamento != null ? agora.difference(alojamento).inDays : null);
    final alojadas = i?.avesAlojadas ?? l?.quantidade;
    final vivas = i?.avesVivas ?? l?.avesVivas ?? (l != null ? l.quantidade - (l.mortalidadeTotal ?? 0) : null);
    final apanha = _data(l?.dataPrevistaAbate);
    final finalizado = l?.status == 'finalizado';

    final detalhes = [
      if (l?.linhagem != null && l!.linhagem!.isNotEmpty) l.linhagem!,
      if (l != null && l.tipo.isNotEmpty) sexoDoLote(l.tipo),
      if (alojamento != null) 'alojado em ${_dataBr(alojamento)}',
    ].join(' · ');

    // Lote fechado: idade e aves do abate (os mesmos números do fechamento oficial).
    final fe = i?.fechamento;
    final fatos = <Widget>[
      if (fe != null) ...[
        _Fato(valor: '${fe.idadeDias}', rotulo: 'dias no abate'),
        _Fato(
          valor: NumberUtils.formatInt(fe.avesEntregues),
          rotulo: 'aves entregues',
          dica: alojadas != null ? 'de ${NumberUtils.formatInt(alojadas)} alojadas' : null,
        ),
      ] else ...[
        if (idade != null) _Fato(valor: '$idade', rotulo: idade == 1 ? 'dia de vida' : 'dias de vida'),
        if (vivas != null)
          _Fato(
            valor: NumberUtils.formatInt(vivas),
            rotulo: 'aves vivas',
            dica: alojadas != null ? 'de ${NumberUtils.formatInt(alojadas)} alojadas' : null,
          ),
      ],
      if (apanha != null && !finalizado)
        _Fato(
          valor: '${apanha.day.toString().padLeft(2, '0')}/${apanha.month.toString().padLeft(2, '0')}',
          rotulo: 'apanha prevista',
          dica: prazoApanha(apanha, agora),
        ),
    ];

    if (compacto) {
      final resumo = [
        if (fe != null) 'Abate no dia ${fe.idadeDias}' else if (idade != null) 'Dia $idade',
        if (fe != null)
          '${NumberUtils.formatInt(fe.avesEntregues)} aves'
        else if (vivas != null)
          '${NumberUtils.formatInt(vivas)} aves',
      ].join(' · ');
      return Container(
        key: const Key('lote_detalhe_cabecalho_compacto'),
        width: double.infinity,
        color: GranjexCores.verdeCampo,
        padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.xs, GranjexEspaco.lg, GranjexEspaco.xs),
        child: LarguraConteudo(
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    l?.galpaoNome ?? 'Lote',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: GranjexCores.branco,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (resumo.isNotEmpty) ...[
                const SizedBox(width: GranjexEspaco.sm),
                // Fonte grande: reticências em vez de vazar a linha.
                Flexible(
                  child: Text(
                    resumo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: GranjexCores.branco,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (simples) {
      final numero = theme.textTheme.titleMedium?.copyWith(color: GranjexCores.branco, fontWeight: FontWeight.w700);
      final rotulo = theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.branco);
      Widget item(String valor, String texto, String chave) => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: valor, style: numero),
            TextSpan(text: ' $texto', style: rotulo),
          ],
        ),
        key: Key(chave),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      final itens = <Widget>[
        if (fe != null) ...[
          item('${fe.idadeDias}', 'dias no abate', 'cabecalho_idade'),
          item(NumberUtils.formatInt(fe.avesEntregues), 'aves', 'cabecalho_aves'),
        ] else ...[
          if (idade != null) item('$idade', idade == 1 ? 'dia' : 'dias', 'cabecalho_idade'),
          if (vivas != null) item(NumberUtils.formatInt(vivas), 'aves', 'cabecalho_aves'),
        ],
        if (apanha != null && !finalizado)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: 'apanha ', style: rotulo),
                TextSpan(
                  text: '${apanha.day.toString().padLeft(2, '0')}/${apanha.month.toString().padLeft(2, '0')}',
                  style: numero,
                ),
              ],
            ),
            key: const Key('cabecalho_apanha'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ];
      return Container(
        key: const Key('lote_detalhe_cabecalho_simples'),
        width: double.infinity,
        color: GranjexCores.verdeCampo,
        padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.xs, GranjexEspaco.lg, GranjexEspaco.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      l?.galpaoNome ?? 'Lote',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: GranjexCores.branco,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (l != null) ...[const SizedBox(width: GranjexEspaco.sm), _StatusLote(finalizado: finalizado)],
              ],
            ),
            if (itens.isNotEmpty) ...[
              const SizedBox(height: 2),
              // Fonte grande: os números quebram para a linha de baixo, nunca
              // empilham o rótulo.
              Wrap(spacing: GranjexEspaco.lg, runSpacing: 0, children: itens),
            ],
          ],
        ),
      );
    }

    final titulo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(
              child: Semantics(
                header: true,
                child: Text(
                  l?.galpaoNome ?? 'Lote',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(color: GranjexCores.branco),
                ),
              ),
            ),
            const SizedBox(width: GranjexEspaco.sm),
            if (l != null) _StatusLote(finalizado: finalizado),
          ],
        ),
        if (detalhes.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(detalhes, style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.branco)),
        ],
      ],
    );

    return Container(
      key: const Key('lote_detalhe_cabecalho'),
      width: double.infinity,
      color: GranjexCores.verdeCampo,
      padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.sm, GranjexEspaco.lg, GranjexEspaco.md),
      child: LarguraConteudo(
        child: LayoutBuilder(
          builder: (context, c) {
            final largo = c.maxWidth >= 760;
            final linhaFatos = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              // Respiro entre os fatos: com fonte grande os números encolhem
              // até a borda e, colados, viravam um só ("19.77024/01").
              children: [
                for (final (i, f) in fatos.indexed)
                  largo
                      ? SizedBox(width: 170, child: f)
                      : Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: i == fatos.length - 1 ? 0 : GranjexEspaco.md),
                            child: f,
                          ),
                        ),
              ],
            );
            if (largo) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: titulo),
                  linhaFatos,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                titulo,
                if (fatos.isNotEmpty) ...[const SizedBox(height: GranjexEspaco.md), linhaFatos],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Fato extends StatelessWidget {
  const _Fato({required this.valor, required this.rotulo, this.dica});

  final String valor;
  final String rotulo;
  final String? dica;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final legenda = theme.textTheme.bodySmall?.copyWith(color: GranjexCores.branco);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valor,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: GranjexFontes.titulo,
                fontFamilyFallback: GranjexFontes.fallback,
                fontSize: 28,
                height: 1.1,
                fontWeight: FontWeight.w700,
                color: GranjexCores.branco,
              ),
            ),
          ),
          Text(rotulo, style: legenda?.copyWith(fontWeight: FontWeight.w600)),
          if (dica != null) Text(dica!, style: legenda),
        ],
      ),
    );
  }
}

class _StatusLote extends StatelessWidget {
  const _StatusLote({required this.finalizado});

  final bool finalizado;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.sm, vertical: 2),
      decoration: BoxDecoration(
        color: finalizado ? GranjexCores.verdeMata : GranjexCores.verdeBroto,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            finalizado ? Icons.flag_outlined : Icons.circle,
            size: finalizado ? 16 : 10,
            color: finalizado ? GranjexCores.branco : GranjexCores.verdeCampo,
          ),
          const SizedBox(width: GranjexEspaco.xs),
          Text(
            finalizado ? 'Finalizado' : 'Ativo',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: finalizado ? GranjexCores.branco : GranjexCores.verdeMata,
            ),
          ),
        ],
      ),
    );
  }
}
