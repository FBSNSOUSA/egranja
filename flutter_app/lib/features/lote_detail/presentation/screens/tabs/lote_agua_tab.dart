import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/lote_detail/presentation/utils/permissao_lote.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/agua.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';
import '../../providers/agua_provider.dart';
import '../../providers/ficha_b2_provider.dart';
import '../../widgets/lote_contexto_header.dart' show loteParaContexto;
import '../../widgets/registro_form_layout.dart' show mostrarErroRegistro, mostrarSucessoRegistro;

/// Aba de consumo de agua do lote.
///
/// Exibe lista de registros de consumo de agua com paginacao
/// e FAB para novo registro.
class LoteAguaTab extends ConsumerStatefulWidget {
  const LoteAguaTab({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<LoteAguaTab> createState() => _LoteAguaTabState();
}

class _LoteAguaTabState extends ConsumerState<LoteAguaTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(aguaProvider(widget.loteId).notifier).fetch();
    });
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(aguaProvider(widget.loteId).notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = ref.watch(aguaProvider(widget.loteId));
    final theme = Theme.of(context);

    return _buildBody(state, theme);
  }

  Widget _buildBody(AguaState state, ThemeData theme) {
    if (state.isLoading && state.consumos.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: SkeletonList(itemCount: 3),
      );
    }

    if (state.errorMessage != null && state.consumos.isEmpty) {
      return AppErrorWidget(
        message: state.errorMessage!,
        onRetry: () =>
            ref.read(aguaProvider(widget.loteId).notifier).fetch(),
      );
    }

    if (state.consumos.isEmpty) {
      // Somente leitura (técnico, visualizador): sem botão que o servidor recusaria.
      final pode = podeGravarNoLote(ref, widget.loteId, NivelEscrita.registro);
      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: _LembreteLeitura(loteId: widget.loteId),
        ),
        Expanded(child: EmptyState(
        icon: Icons.water_drop_outlined,
        titulo: 'Nenhum consumo de água registrado',
        descricao: 'Registre o consumo diário de água do lote.',
        actionLabel: pode ? 'Novo consumo' : null,
        actionIcon: pode ? Icons.add : null,
        onAction: !pode
            ? null
            : () {
          context.pushNamed(
            RouteNames.novoConsumoAgua,
            pathParameters: {'loteId': widget.loteId},
          );
        },
        )),
      ]);
    }

    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(aguaProvider(widget.loteId).notifier).fetch();
      },
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, GranjexEspaco.rodapeFab),
        itemCount: state.consumos.length + 1 + (state.isLoading ? 1 : 0),
        itemBuilder: (context, i) {
          if (i == 0) return _LembreteLeitura(loteId: widget.loteId);
          final index = i - 1;
          if (index >= state.consumos.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return _ConsumoAguaCard(consumo: state.consumos[index]);
        },
      ),
    );
  }
}

class _ConsumoAguaCard extends StatelessWidget {
  const _ConsumoAguaCard({required this.consumo});

  final ConsumoAgua consumo;

  String _formatDate(String isoDate) {
    try {
      final date = DateTime.parse(isoDate);
      final dia = date.day.toString().padLeft(2, '0');
      final mes = date.month.toString().padLeft(2, '0');
      final ano = date.year;
      return '$dia/$mes/$ano';
    } catch (_) {
      return isoDate;
    }
  }

  String? _subtitulo() {
    if (!consumo.ehLeitura) return null;
    final hora = DateTime.tryParse(consumo.lidoEm ?? '')?.toLocal();
    final h = hora == null
        ? ''
        : ' às ${hora.hour.toString().padLeft(2, '0')}:${hora.minute.toString().padLeft(2, '0')}';
    return 'Hidrômetro: ${NumberUtils.formatDecimal(consumo.leituraHidrometroM3!, 3)} m³$h'
        '${consumo.trocaHidrometro ? ' (troca)' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sub = _subtitulo();
    final q = consumo.quantidadeLitros;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_formatDate(consumo.data), style: theme.textTheme.titleSmall),
                if (sub != null) Text(sub, style: theme.textTheme.bodySmall),
              ]),
            ),
            Text(
              q == null ? (consumo.trocaHidrometro ? 'Nova contagem' : 'Primeira leitura') : '${NumberUtils.formatDecimal(q, 0)} L',
              style: q == null
                  ? theme.textTheme.bodySmall
                  : theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aviso da leitura do hidrômetro (D119): horário fixo do galpão e
/// "Leitura de hoje pendente" depois do horário sem leitura no dia.
class _LembreteLeitura extends ConsumerWidget {
  const _LembreteLeitura({required this.loteId});

  final String loteId;

  Future<void> _definirHora(BuildContext context, WidgetRef ref, String galpaoId, String? atual) async {
    final min = minutosDaHora(atual);
    final h = await showTimePicker(
      context: context,
      initialTime: min == null ? const TimeOfDay(hour: 7, minute: 0) : TimeOfDay(hour: min ~/ 60, minute: min % 60),
      helpText: 'Horário fixo da leitura do hidrômetro',
    );
    if (h == null) return;
    final hora = '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';
    try {
      await ref.read(fichaB2ApiProvider).salvarHoraLeitura(galpaoId, hora);
      if (context.mounted) mostrarSucessoRegistro(context, 'Horário da leitura: $hora. Chega aos aparelhos no próximo sync.');
    } catch (_) {
      if (context.mounted) mostrarErroRegistro(context, 'Não foi possível salvar o horário. Confira a conexão.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lote = loteParaContexto(ref, loteId);
    if (lote == null) return const SizedBox.shrink();
    final hora = ref.watch(horaLeituraGalpaoProvider(lote.galpaoId)).valueOrNull;
    final registros = ref.watch(registrosAguaProvider(loteId)).valueOrNull ?? const <Map<String, dynamic>>[];
    final podeGerir = podeGravarNoLote(ref, loteId, NivelEscrita.escrita);
    final pendente = lote.status == 'ativo' && leituraPendenteHoje(hora, DateTime.now(), registros);
    if (hora == null && !podeGerir) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final texto = hora == null
        ? 'Defina o horário fixo da leitura do hidrômetro para receber o aviso diário.'
        : pendente
            ? 'Leitura de hoje pendente (horário: ${hora.substring(0, 5)}).'
            : 'Leitura do hidrômetro todo dia às ${hora.substring(0, 5)}.';
    return Card(
      key: const Key('agua_lembrete'),
      color: pendente ? AppColors.warningLight : null,
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(pendente ? Icons.notifications_active_outlined : Icons.schedule,
            color: pendente ? AppColors.warning : null),
        title: Text(texto, style: theme.textTheme.bodyMedium),
        trailing: podeGerir
            ? TextButton(
                key: const Key('agua_definir_hora'),
                onPressed: () => _definirHora(context, ref, lote.galpaoId, hora),
                child: Text(hora == null ? 'Definir' : 'Alterar'),
              )
            : null,
      ),
    );
  }
}
