import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/home/domain/alojamento.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';

/// Cards "Formação do lote" e "Recebimento" do resumo (D109). Lêem do
/// aparelho (vêm do sync) e calculam no app o tempo de transporte, a queda
/// de temperatura e os alertas. Sem origens nem recebimento, não aparecem.
class AlojamentoCards extends ConsumerWidget {
  const AlojamentoCards({super.key, required this.loteId});
  final String loteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final origens = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.loteOrigem, parentId: loteId, campoData: 'created_at')))
            .value ??
        const [];
    final recs = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.loteRecebimento, parentId: loteId, campoData: 'chegada_em')))
            .value ??
        const [];
    if (origens.isEmpty && recs.isEmpty) return const SizedBox.shrink();
    final rec = recs.isEmpty ? null : recs.first;
    final lista = origens.map(OrigemLote.fromJson).toList();
    final mortos = (rec?['mortos_chegada'] as num?)?.toInt() ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (lista.isNotEmpty) FormacaoLoteCard(origens: lista, mortosChegada: mortos),
      if (rec != null) RecebimentoCard(recebimento: rec, recebidos: calcularFormacao(lista).alojada),
    ]);
  }
}

class _CardBase extends StatelessWidget {
  const _CardBase({super.key, required this.titulo, required this.icone, required this.children});
  final String titulo;
  final IconData icone;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: GranjexEspaco.lg),
        child: Padding(
          padding: const EdgeInsets.all(GranjexEspaco.lg),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icone, size: 20, color: GranjexCores.cinzaTexto),
              const SizedBox(width: 8),
              Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
            ]),
            const SizedBox(height: GranjexEspaco.md),
            ...children,
          ]),
        ),
      );
}

/// Origens dos pintos e o total derivado (D103).
class FormacaoLoteCard extends StatelessWidget {
  const FormacaoLoteCard({super.key, required this.origens, this.mortosChegada = 0});
  final List<OrigemLote> origens;
  final int mortosChegada;

  @override
  Widget build(BuildContext context) {
    final f = calcularFormacao(origens, mortosChegada: mortosChegada);
    final pequeno = Theme.of(context).textTheme.bodySmall;
    return _CardBase(
      key: const Key('card_formacao_lote'),
      titulo: 'Formação do lote',
      icone: Icons.egg_outlined,
      children: [
        for (final o in origens)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(o.incubatorio, style: const TextStyle(fontWeight: FontWeight.w600))),
                Text('${NumberUtils.formatInt(o.quantidadeAlojada)} pintos'),
              ]),
              Text(
                [
                  kSexos[o.sexo] ?? o.sexo,
                  if (o.linhagemCodigo != null) o.linhagemCodigo!,
                  if (o.idadeMatrizSemanas != null) 'matriz ${o.idadeMatrizSemanas} sem.',
                  if (o.loteProducao != null) 'lote ${o.loteProducao}${o.producaoGlobalGap ? ' (Global G.A.P.)' : ''}',
                ].join(' · '),
                style: pequeno,
              ),
            ]),
          ),
        const Divider(),
        Text('Total: ${NumberUtils.formatInt(f.alojada)} pintos · ${kSexos[f.tipo] ?? f.tipo}'
            '${f.linhagem != null ? ' · ${f.linhagem}' : ''}', key: const Key('formacao_total')),
        if (f.programada > 0) Text('Programado: ${NumberUtils.formatInt(f.programada)}', style: pequeno),
        if (mortosChegada > 0)
          Text('Alojadas após mortos na chegada: ${NumberUtils.formatInt(f.avesAlojadas)}', style: pequeno),
      ],
    );
  }
}

/// Dados do recebimento dos pintos com os calculados e alertas (D104, D108).
class RecebimentoCard extends StatelessWidget {
  const RecebimentoCard({super.key, required this.recebimento, this.recebidos = 0});
  final Map<String, dynamic> recebimento;

  /// Soma das origens (base do % de mortos na chegada).
  final int recebidos;

  double? _d(String k) => (recebimento[k] as num?)?.toDouble();

  @override
  Widget build(BuildContext context) {
    final r = recebimento;
    final carreg = lerHora(r['carregamento_em']);
    final chegada = lerHora(r['chegada_em']);
    final mortos = (r['mortos_chegada'] as num?)?.toInt() ?? 0;
    final a = analisarRecebimento(
      carregamento: carreg,
      chegada: chegada,
      tempCarregamento: _d('temp_pinteira_carregamento'),
      tempChegada: _d('temp_pinteira_chegada'),
      tempAviario: _d('temp_aviario'),
      mortosChegada: mortos,
      recebidos: recebidos,
    );
    final fmt = DateFormat('dd/MM HH:mm');
    String num1(double v) => NumberUtils.formatDecimal(v, 1);
    final linhas = <(String, String)>[
      if (carreg != null) ('Carregamento', fmt.format(carreg)),
      if (chegada != null) ('Chegada', fmt.format(chegada)),
      if (a.tempoTransporteTexto != null) ('Tempo de transporte', a.tempoTransporteTexto!),
      if (_d('temp_pinteira_carregamento') != null && _d('temp_pinteira_chegada') != null)
        ('Pinteira', '${num1(_d('temp_pinteira_carregamento')!)} → ${num1(_d('temp_pinteira_chegada')!)} °C'),
      if (_d('temp_aviario') != null) ('Aviário', '${num1(_d('temp_aviario')!)} °C'),
      if (_d('peso_medio_pinto_g') != null) ('Peso médio do pinto', '${num1(_d('peso_medio_pinto_g')!)} g'),
      ('Mortos na chegada', NumberUtils.formatInt(mortos)),
      if (r['uniformidade'] != null) ('Uniformidade', kConceitos[r['uniformidade']] ?? '${r['uniformidade']}'),
      if (r['aspecto'] != null) ('Aspecto', kConceitos[r['aspecto']] ?? '${r['aspecto']}'),
      if (r['placa'] != null) ('Placa', '${r['placa']}'),
    ];
    return _CardBase(
      key: const Key('card_recebimento'),
      titulo: 'Recebimento',
      icone: Icons.local_shipping_outlined,
      children: [
        for (final (k, v) in linhas)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              Expanded(child: Text(k, style: Theme.of(context).textTheme.bodySmall)),
              Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
        for (final al in a.alertas)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 18),
              const SizedBox(width: 6),
              Expanded(child: Text(kAlertasRecebimento[al] ?? al, key: Key('recebimento_alerta_$al'))),
            ]),
          ),
        const SizedBox(height: 6),
        Text('Mortos na chegada não entram na mortalidade do lote.', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
