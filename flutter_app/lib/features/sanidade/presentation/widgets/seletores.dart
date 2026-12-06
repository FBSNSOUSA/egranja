import 'package:egranja_flutter/features/operacional/presentation/screens/tarefas_screen.dart' show papelNaGranjaProvider;
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';

import '../providers/visitantes_provider.dart';

/// Mostra um seletor de lote ativo e, abaixo, o conteudo do lote escolhido.
/// Quando [loteId] vem da rota, ele ja entra selecionado.
class ComLoteSelecionado extends ConsumerStatefulWidget {
  const ComLoteSelecionado({
    super.key,
    required this.builder,
    this.loteId,
    this.icone = Icons.vaccines_outlined,
    this.nivel,
  });

  final String? loteId;
  final IconData icone;

  /// Nível de gravação da tela: quem não pode gravar vê os botões desabilitados.
  final NivelEscrita? nivel;
  final Widget Function(BuildContext context, String loteId) builder;

  @override
  ConsumerState<ComLoteSelecionado> createState() => _ComLoteSelecionadoState();
}

class _ComLoteSelecionadoState extends ConsumerState<ComLoteSelecionado> {
  String _selecionado = '';

  @override
  void initState() {
    super.initState();
    _selecionado = widget.loteId ?? '';
    Future.microtask(() => ref.read(homeProvider.notifier).fetchLotes());
  }

  @override
  Widget build(BuildContext context) {
    final lotes = ref.watch(homeProvider).lotesAtivos;
    if (_selecionado.isEmpty && lotes.isNotEmpty) {
      Future.microtask(() {
        if (mounted && _selecionado.isEmpty) {
          setState(() => _selecionado = lotes.first.id);
        }
      });
    }
    final opcoes = lotes
        .map((l) => DropdownOption(
              value: l.id,
              label: '${l.galpaoNome} - Dia ${l.diasDeVida ?? 0}',
              subtitle: 'Alojado: ${l.dataAlojamento}',
            ))
        .toList();
    return Column(
      children: [
        _Barra(
          child: DropdownField(
            label: 'Lote',
            value: _selecionado.isNotEmpty ? _selecionado : null,
            options: opcoes,
            placeholder: 'Selecione um lote...',
            onSelect: (o) => setState(() => _selecionado = o.value),
          ),
        ),
        Expanded(
          child: _selecionado.isEmpty
              ? EmptyState(
                  icon: widget.icone,
                  titulo: 'Selecione um lote',
                  descricao: 'Escolha um lote ativo para continuar.',
                )
              : comModoLeitura(
                  papel: widget.nivel == null ? null : ref.watch(papelNoLoteProvider(_selecionado)).valueOrNull,
                  nivel: widget.nivel,
                  child: widget.builder(context, _selecionado),
                ),
        ),
      ],
    );
  }
}

/// Seletor de granja com o conteudo da granja escolhida.
class ComGranjaSelecionada extends ConsumerStatefulWidget {
  const ComGranjaSelecionada({
    super.key,
    required this.builder,
    this.granjaId,
    this.icone = Icons.fact_check_outlined,
    this.nivel,
  });

  final String? granjaId;
  final IconData icone;

  /// Nível de gravação da tela: quem não pode gravar vê os botões desabilitados.
  final NivelEscrita? nivel;
  final Widget Function(BuildContext context, String granjaId) builder;

  @override
  ConsumerState<ComGranjaSelecionada> createState() =>
      _ComGranjaSelecionadaState();
}

class _ComGranjaSelecionadaState extends ConsumerState<ComGranjaSelecionada> {
  String _selecionada = '';

  @override
  void initState() {
    super.initState();
    _selecionada = widget.granjaId ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final granjas = ref.watch(granjasProvider);
    granjas.whenData((lista) {
      if (_selecionada.isEmpty && lista.isNotEmpty) {
        Future.microtask(() {
          if (mounted && _selecionada.isEmpty) {
            setState(() => _selecionada = lista.first.id);
          }
        });
      }
    });
    final opcoes = granjas.maybeWhen(
      data: (l) => l.map((g) => DropdownOption(value: g.id, label: g.nome)).toList(),
      orElse: () => <DropdownOption>[],
    );
    return Column(
      children: [
        _Barra(
          child: DropdownField(
            label: 'Granja',
            value: _selecionada.isNotEmpty ? _selecionada : null,
            options: opcoes,
            placeholder: granjas.isLoading
                ? 'Carregando granjas...'
                : 'Selecione uma granja...',
            onSelect: (o) => setState(() => _selecionada = o.value),
          ),
        ),
        Expanded(
          child: _selecionada.isEmpty
              ? EmptyState(
                  icon: widget.icone,
                  titulo: 'Selecione uma granja',
                  descricao: 'Escolha uma granja para continuar.',
                )
              : comModoLeitura(
                  papel: widget.nivel == null ? null : ref.watch(papelNaGranjaProvider(_selecionada)).valueOrNull,
                  nivel: widget.nivel,
                  child: widget.builder(context, _selecionada),
                ),
        ),
      ],
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: child,
    );
  }
}
