import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../data/operacional_api.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Tipos da linha do tempo, na ordem do filtro.
const Map<String, (String, IconData)> kTiposLinhaDoTempo = {
  'alojamento': ('Alojamento', Icons.home_work_outlined),
  'vacina': ('Vacinas', Icons.vaccines_outlined),
  'medicacao': ('Medicação', Icons.medication_outlined),
  'tarefa': ('Tarefas', Icons.task_alt_outlined),
  'visita': ('Visitas', Icons.engineering_outlined),
  'alerta': ('Alertas', Icons.notifications_active_outlined),
  'pesagem': ('Pesagens', Icons.monitor_weight_outlined),
};

/// Linha do tempo do lote como tela com seletor de lote.
class LinhaDoTempoScreen extends StatelessWidget {
  const LinhaDoTempoScreen({super.key, this.loteId});

  final String? loteId;

  @override
  Widget build(BuildContext context) {
    return ComLoteSelecionado(
      loteId: loteId,
      icone: Icons.timeline,
      builder: (context, id) => LinhaDoTempoConteudo(key: ValueKey(id), loteId: id),
    );
  }
}

/// Conteúdo reaproveitado como aba do detalhe do lote.
class LinhaDoTempoConteudo extends ConsumerStatefulWidget {
  const LinhaDoTempoConteudo({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<LinhaDoTempoConteudo> createState() => _LinhaDoTempoState();
}

class _LinhaDoTempoState extends ConsumerState<LinhaDoTempoConteudo> {
  String? _tipo;

  @override
  Widget build(BuildContext context) {
    final q = (loteId: widget.loteId, tipo: _tipo);
    final eventos = ref.watch(linhaDoTempoProvider(q));
    return Column(children: [
      SizedBox(
        height: 56,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: const Key('timeline_filtro_todos'),
                label: const Text('Tudo'),
                selected: _tipo == null,
                onSelected: (_) => setState(() => _tipo = null),
              ),
            ),
            for (final e in kTiposLinhaDoTempo.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: Key('timeline_filtro_${e.key}'),
                  label: Text(e.value.$1),
                  selected: _tipo == e.key,
                  onSelected: (_) => setState(() => _tipo = e.key),
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: eventos.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => AppErrorWidget(message: mensagemErro(e), onRetry: () => ref.invalidate(linhaDoTempoProvider(q))),
          data: (lista) => lista.isEmpty
              ? const EmptyState(icon: Icons.timeline, titulo: 'Nada por aqui', descricao: 'O lote ainda não tem eventos neste filtro.')
              : RefreshIndicator(
                  onRefresh: () async => ref.invalidate(linhaDoTempoProvider(q)),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, GranjexEspaco.rodapeFab),
                    itemCount: lista.length,
                    itemBuilder: (_, i) {
                      final ev = lista[i];
                      final tipo = kTiposLinhaDoTempo['${ev['tipo']}'];
                      return Semantics(
                        label: '${tipo?.$1 ?? ev['tipo']}: ${ev['titulo']}, ${fmtDataEvento(ev['ocorrido_em'])}',
                        child: Card(
                          key: Key('evento_${ev['ref_id']}'),
                          child: ListTile(
                            minTileHeight: 56,
                            leading: CircleAvatar(
                              backgroundColor: AppColors.primary.withAlpha(30),
                              child: Icon(tipo?.$2 ?? Icons.circle, color: AppColors.primaryDark),
                            ),
                            title: Text('${ev['titulo']}'),
                            subtitle: Text([
                              fmtDataEvento(ev['ocorrido_em']),
                              if (ev['detalhe'] != null && '${ev['detalhe']}'.isNotEmpty) '${ev['detalhe']}',
                            ].join('\n')),
                            isThreeLine: ev['detalhe'] != null && '${ev['detalhe']}'.isNotEmpty,
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ),
    ]);
  }
}
