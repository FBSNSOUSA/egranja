import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/lote_detail/data/ficha_api.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/racao.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_mortalidade.dart';

/// Peças da aba "Ficha" (página 2 da ficha da integradora, Onda B1).

String _ddmm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// "2026-12-06" → "06/12/2026".
String dataIsoParaBr(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  if (d == null) return iso ?? '—';
  return '${_ddmm(d)}/${d.year}';
}

String _kg(double v) => '${NumberUtils.formatDecimal(v, v == v.roundToDouble() ? 0 : 1)} kg';

/// Card padrão da ficha: ícone, título, ação opcional e conteúdo.
class FichaCard extends StatelessWidget {
  const FichaCard({super.key, required this.titulo, required this.icone, required this.children, this.acao});

  final String titulo;
  final IconData icone;
  final List<Widget> children;
  final Widget? acao;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: GranjexEspaco.lg),
        child: Padding(
          padding: const EdgeInsets.all(GranjexEspaco.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // No celular a ação desce para baixo do título (o título não quebra
            // em três linhas ao lado de "Registrar visita").
            LayoutBuilder(builder: (context, c) {
              final naLinha = c.maxWidth >= 400 || acao is IconButton;
              final titulo = Row(children: [
                Icon(icone, size: 20, color: GranjexCores.cinzaTexto),
                const SizedBox(width: 8),
                Expanded(child: Text(this.titulo, style: Theme.of(context).textTheme.titleMedium)),
                if (naLinha) ?acao,
              ]);
              if (acao == null || naLinha) return titulo;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                titulo,
                Padding(padding: const EdgeInsets.only(left: 20), child: acao),
              ]);
            }),
            const SizedBox(height: GranjexEspaco.md),
            ...children,
          ]),
        ),
      );
}

// ── Grade semanal de mortalidade (D111) ──────────────────────────────────

/// Um bloco da ficha: 4 tipos de morte × 7 dias, com total do dia, total da
/// semana, acumulado e % (igual ao papel).
class SemanaGradeTable extends StatelessWidget {
  const SemanaGradeTable({super.key, required this.semana, required this.diasSemana, this.hoje});

  final SemanaGrade semana;
  final List<String> diasSemana;
  final DateTime? hoje;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cab = theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, color: GranjexCores.cinzaTexto);
    final corpo = theme.textTheme.bodyMedium;
    final negrito = corpo?.copyWith(fontWeight: FontWeight.w700);

    Widget cel(String t, {TextStyle? estilo, Alignment al = Alignment.center, Color? fundo}) => Container(
          color: fundo,
          alignment: al,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          // Cabeçalho "Ter\n02/02": a data não pode quebrar no meio.
          child: Text(t, style: estilo ?? corpo, softWrap: al == Alignment.centerLeft),
        );
    String n(int v) => v == 0 ? '–' : NumberUtils.formatInt(v);
    bool ehHoje(DateTime d) => hoje != null && d.year == hoje!.year && d.month == hoje!.month && d.day == hoje!.day;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        key: Key('grade_semana_${semana.semana}'),
        defaultColumnWidth: const FixedColumnWidth(56),
        columnWidths: const {0: FixedColumnWidth(190)},
        border: TableBorder.all(color: GranjexCores.linha),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: const BoxDecoration(color: GranjexCores.papel),
            children: [
              cel('Tipo de morte', estilo: cab, al: Alignment.centerLeft),
              for (var d = 0; d < 7; d++)
                cel('${diasSemana[d]}\n${_ddmm(semana.datas[d])}',
                    estilo: cab, fundo: ehHoje(semana.datas[d]) ? GranjexCores.ambarClaro : null),
              cel('Total', estilo: cab),
            ],
          ),
          for (final l in semana.linhas)
            TableRow(children: [
              cel(l.rotulo, al: Alignment.centerLeft),
              for (var d = 0; d < 7; d++) cel(n(l.dias[d])),
              cel(n(l.total), estilo: negrito),
            ]),
          TableRow(
            decoration: const BoxDecoration(color: GranjexCores.verdeBroto),
            children: [
              cel('Total do dia', estilo: negrito, al: Alignment.centerLeft),
              for (var d = 0; d < 7; d++) cel(n(semana.totalDia(d)), estilo: negrito),
              cel(n(semana.totalSemana), estilo: negrito),
            ],
          ),
        ],
      ),
    );
  }
}

/// Semanas da grade que aparecem na tela: até a semana de [ate] (hoje ou o
/// fim do lote) e nunca antes da última semana com baixa (nada é cortado).
/// Sem [ate], todas (01 a 09 ou mais, como na ficha impressa e no CSV).
List<SemanaGrade> semanasVisiveis(GradeMortalidade grade, DateTime? ate) {
  if (ate == null || grade.semanas.isEmpty) return grade.semanas;
  final base = grade.alojamento;
  final dia = DateTime.utc(ate.year, ate.month, ate.day).difference(DateTime.utc(base.year, base.month, base.day)).inDays;
  var ultima = dia < 1 ? 1 : (dia - 1) ~/ 7 + 1;
  for (final s in grade.semanas) {
    if (s.totalSemana > 0 && s.semana > ultima) ultima = s.semana;
  }
  return grade.semanas.where((s) => s.semana <= ultima).toList();
}

/// Grade semanal: semanas 01 até a atual (ou até o fim do lote).
class GradeMortalidadeView extends StatelessWidget {
  const GradeMortalidadeView({super.key, required this.grade, this.hoje, this.ate});

  final GradeMortalidade grade;
  final DateTime? hoje;

  /// Último dia mostrado: a data de finalização do lote fechado; padrão,
  /// [hoje]. As semanas futuras, ainda vazias, não aparecem.
  final DateTime? ate;

  @override
  Widget build(BuildContext context) {
    final semanas = semanasVisiveis(grade, ate ?? hoje);
    final theme = Theme.of(context);
    final pequeno = theme.textTheme.bodySmall?.copyWith(color: GranjexCores.cinzaTexto);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        'Total: ${NumberUtils.formatInt(grade.total)} '
        '${NumberUtils.pluralizar(grade.total, 'ave', 'aves')} '
        '(${NumberUtils.formatPercentage(grade.pctTotal, decimals: 2)} das '
        '${NumberUtils.formatInt(grade.avesAlojadas)} alojadas)',
        key: const Key('grade_total'),
        style: theme.textTheme.titleSmall,
      ),
      const SizedBox(height: 4),
      Text('A % semanal é sobre as aves alojadas.', style: pequeno),
      for (final s in semanas) ...[
        const SizedBox(height: GranjexEspaco.lg),
        Text(
          'Semana ${s.semana.toString().padLeft(2, '0')} · ${_ddmm(s.datas.first)} a ${_ddmm(s.datas.last)}',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: GranjexEspaco.xs),
        SemanaGradeTable(semana: s, diasSemana: grade.diasSemana, hoje: hoje),
        const SizedBox(height: GranjexEspaco.xs),
        Wrap(spacing: GranjexEspaco.lg, runSpacing: 4, children: [
          Text('Total semana: ${NumberUtils.formatInt(s.totalSemana)}', key: Key('semana_${s.semana}_total')),
          Text('Acumulado: ${NumberUtils.formatInt(s.acumulado)}'),
          Text('% semanal: ${NumberUtils.formatPercentage(s.pctSemanal, decimals: 2)}',
              key: Key('semana_${s.semana}_pct')),
          Text('% acumulada: ${NumberUtils.formatPercentage(s.pctAcumulado, decimals: 2)}'),
        ]),
      ],
    ]);
  }
}

// ── Balanço de ração (D112) ──────────────────────────────────────────────

/// Card "Balanço de ração" no formato da ficha.
class BalancoRacaoCard extends StatelessWidget {
  const BalancoRacaoCard({super.key, required this.balanco, this.onEditarRacaoFinal});

  final BalancoRacao balanco;
  final VoidCallback? onEditarRacaoFinal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pequeno = theme.textTheme.bodySmall?.copyWith(color: GranjexCores.cinzaTexto);
    final b = balanco;

    Widget linha(String rotulo, String valor, {Key? key, bool destaque = false, String? nota}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(rotulo, style: destaque ? const TextStyle(fontWeight: FontWeight.w700) : null)),
              Text(valor, key: key, style: TextStyle(fontWeight: destaque ? FontWeight.w700 : FontWeight.w600)),
            ]),
            if (nota != null) Text(nota, style: pequeno),
          ]),
        );

    final racaoFinal = b.dataInicioRacaoFinal == null
        ? 'Não informada'
        : '${dataIsoParaBr(b.dataInicioRacaoFinal)}${b.dataInicioRacaoFinalFonte == 'derivada' ? ' (1º recebimento)' : ''}';

    return FichaCard(
      key: const Key('card_balanco_racao'),
      titulo: 'Balanço de ração',
      icone: Icons.balance_outlined,
      children: [
        linha('Frangos para consumo próprio', NumberUtils.formatInt(b.frangosConsumoProprio),
            key: const Key('balanco_consumo_proprio')),
        linha('Sobra do lote anterior', _kg(b.sobraLoteAnteriorKg)),
        linha('Total recebido', _kg(b.totalRecebidoKg),
            key: const Key('balanco_total_recebido'),
            nota: b.recebidoCriadoresKg > 0
                ? 'Fábrica ${_kg(b.recebidoFabricaKg)} + outros criadores ${_kg(b.recebidoCriadoresKg)}'
                : null),
        if (b.transferidoCriadoresKg > 0)
          linha('Transferido a outros criadores', '− ${_kg(b.transferidoCriadoresKg)}'),
        linha('Total consumido', _kg(b.totalConsumidoKg),
            key: const Key('balanco_total_consumido'),
            destaque: true,
            nota: b.consumoFonte == 'estoque'
                ? 'Pelo estoque: entradas menos a sobra.'
                : 'Pelos registros diários de consumo.'),
        linha('Sobra deste lote', b.sobraDesteLoteKg == null ? 'Lote em andamento' : _kg(b.sobraDesteLoteKg!)),
        if (b.sobraDesteLoteKg == null) linha('Saldo atual', _kg(b.saldoAtualKg)),
        const Divider(),
        Row(children: [
          Expanded(child: linha('Início da ração final', racaoFinal, key: const Key('balanco_racao_final'))),
          if (onEditarRacaoFinal != null)
            IconButton(
              key: const Key('balanco_editar_racao_final'),
              tooltip: 'Informar a data de início da ração final',
              onPressed: onEditarRacaoFinal,
              icon: const Icon(Icons.edit_calendar_outlined),
            ),
        ]),
        if (b.recebimentos.isNotEmpty) ...[
          const SizedBox(height: GranjexEspaco.md),
          Text('Ração recebida', style: theme.textTheme.titleSmall),
          for (final m in b.recebimentos)
            _linhaMov(context, '${dataIsoParaBr(m.data)} · NF ${m.nfNumero ?? '—'} · ${m.tipoRacao == null ? 'tipo não informado' : nomeTipoRacao(m.tipoRacao!)}', m.pesoKg),
        ],
        if (b.recebidosCriadores.isNotEmpty) ...[
          const SizedBox(height: GranjexEspaco.md),
          Text('Recebida entre criadores', style: theme.textTheme.titleSmall),
          for (final m in b.recebidosCriadores)
            _linhaMov(context, '${dataIsoParaBr(m.data)} · ${m.parceiro ?? '—'}', m.pesoKg),
        ],
        if (b.transferidosCriadores.isNotEmpty) ...[
          const SizedBox(height: GranjexEspaco.md),
          Text('Transferida entre criadores', style: theme.textTheme.titleSmall),
          for (final m in b.transferidosCriadores)
            _linhaMov(context, '${dataIsoParaBr(m.data)} · ${m.parceiro ?? '—'}', m.pesoKg),
        ],
      ],
    );
  }

  Widget _linhaMov(BuildContext context, String texto, double kg) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Expanded(child: Text(texto, style: Theme.of(context).textTheme.bodySmall)),
          Text(_kg(kg), style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
}

// ── Pesagem programada × realizada (D115, D116) ──────────────────────────

String rotuloSituacao(String s) => switch (s) {
      'realizada' => 'Realizada',
      'hoje' => 'Hoje',
      'atrasada' => 'Atrasada',
      _ => 'Pendente',
    };

/// Tabela planejado × realizado da ficha: idade programada, data prevista,
/// idade real, nº de aves, peso médio e conversão alimentar.
class PlanoPesagemTable extends StatelessWidget {
  const PlanoPesagemTable({super.key, required this.plano});

  final PlanoPesagem plano;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cab = theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, color: GranjexCores.cinzaTexto);
    final pequeno = theme.textTheme.bodySmall?.copyWith(color: GranjexCores.cinzaTexto);
    final estimada = plano.linhas.any((l) => l.caFonte == 'estoque');

    Widget cel(String t, {TextStyle? estilo, Alignment al = Alignment.center}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Align(alignment: al, child: Text(t, style: estilo)),
        );

    Widget situacao(String s) {
      final estado = switch (s) {
        'realizada' => GranjexEstado.ok,
        'atrasada' => GranjexEstado.critico,
        'hoje' => GranjexEstado.atencao,
        _ => GranjexEstado.info,
      };
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(estado.icone, size: 16, color: estado.cor),
          const SizedBox(width: 4),
          Text(rotuloSituacao(s), style: theme.textTheme.bodySmall),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          key: const Key('tabela_plano_pesagem'),
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.symmetric(inside: const BorderSide(color: GranjexCores.linha)),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              decoration: const BoxDecoration(color: GranjexCores.papel),
              children: [
                cel('Idade\nprogramada', estilo: cab),
                cel('Data\nprevista', estilo: cab),
                cel('Situação', estilo: cab),
                cel('Idade\nreal', estilo: cab),
                cel('Nº de\naves', estilo: cab),
                cel('Peso\nmédio (g)', estilo: cab),
                cel('Padrão\n(g)', estilo: cab),
                cel('Conversão\nalimentar', estilo: cab),
              ],
            ),
            for (final l in plano.linhas)
              TableRow(
                key: ValueKey('plano_${l.idadeProgramada}'),
                children: [
                  cel('${l.idadeProgramada} dias', estilo: const TextStyle(fontWeight: FontWeight.w600)),
                  cel(dataIsoParaBr(l.dataPrevista)),
                  situacao(l.situacao),
                  cel(l.idadeReal == null ? '—' : '${l.idadeReal}${l.vinculo == 'sugerida' ? '*' : ''}'),
                  cel(l.aves == null ? '—' : NumberUtils.formatInt(l.aves!)),
                  cel(l.pesoMedioG == null ? '—' : NumberUtils.formatInt(l.pesoMedioG!)),
                  cel(l.pesoPadraoG == null ? '—' : NumberUtils.formatInt(l.pesoPadraoG!)),
                  cel(l.ca == null ? '—' : '${NumberUtils.formatDecimal(l.ca!, 2)}${l.caFonte == 'estoque' ? '†' : ''}'),
                ],
              ),
          ],
        ),
      ),
      if (plano.linhas.any((l) => l.vinculo == 'sugerida'))
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('* Pesagem sem idade programada ligada pela data (até 3 dias).', style: pequeno),
        ),
      if (estimada)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('† CA estimada pelo estoque de ração (sem consumo diário registrado): tende a ficar alta.',
              style: pequeno),
        ),
      if (plano.extras.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
              'Fora do plano: ${plano.extras.map((e) => '${e.idadeReal ?? '?'} dias').join(', ')}.',
              style: pequeno),
        ),
    ]);
  }
}
