import '../screens/tarefas_screen.dart' show papelNaGranjaProvider;
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';

import '../providers/operacional_providers.dart';

/// Data de hoje no formato do protocolo (AAAA-MM-DD).
String hojeIso([DateTime? agora]) => DateFormat('yyyy-MM-dd').format(agora ?? DateTime.now());

/// Converte data ISO (com ou sem hora) em dd/MM/yyyy.
String fmtData(dynamic iso) {
  if (iso == null) return '-';
  final d = DateTime.tryParse(iso.toString());
  if (d == null) return iso.toString();
  // Data pura (AAAA-MM-DD) não muda de dia com o fuso; instante muda.
  return DateFormat('dd/MM/yyyy').format(iso.toString().length <= 10 ? d : d.toLocal());
}

/// Converte instante ISO em dd/MM/yyyy HH:mm no fuso do aparelho.
String fmtDataHora(dynamic iso) {
  if (iso == null) return '-';
  final d = DateTime.tryParse(iso.toString());
  return d == null ? iso.toString() : DateFormat('dd/MM/yyyy HH:mm').format(d.toLocal());
}

/// Data de evento da linha do tempo. Eventos de dia inteiro (alojamento,
/// vacina, pesagem...) chegam como meia-noite UTC: mostrar em hora local dava o
/// dia anterior às 21:00. Esses saem só com a data; os demais, com data e hora.
String fmtDataEvento(dynamic iso) {
  if (iso == null) return '-';
  final d = DateTime.tryParse(iso.toString());
  if (d == null) return iso.toString();
  final u = d.toUtc();
  if (u.hour == 0 && u.minute == 0 && u.second == 0 && u.millisecond == 0) {
    return DateFormat('dd/MM/yyyy').format(u);
  }
  return DateFormat('dd/MM/yyyy HH:mm').format(d.toLocal());
}

String fmtMoeda(num? v) => v == null ? '-' : NumberUtils.formatCurrency(v.toDouble());

String fmtDec(num? v, [int casas = 2]) => v == null ? '-' : NumberUtils.formatDecimal(v.toDouble(), casas);

double numDe(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '.')) ?? 0;

void mostrarSnack(BuildContext context, String mensagem, {bool erro = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(mensagem),
      backgroundColor: erro ? AppColors.danger : null,
    ));
}

/// Botão principal com alvo mínimo de 48 dp, chave e semântica.
class OpBotao extends StatelessWidget {
  const OpBotao({
    super.key,
    required this.rotulo,
    required this.onPressed,
    this.icone,
    this.carregando = false,
    this.secundario = false,
    this.altura = 48,
  });

  final String rotulo;
  final VoidCallback? onPressed;
  final IconData? icone;
  final bool carregando;
  final bool secundario;
  final double altura;

  @override
  Widget build(BuildContext context) {
    final filho = carregando
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Row(mainAxisSize: MainAxisSize.min, children: [
            if (icone != null) ...[Icon(icone, size: 20), const SizedBox(width: 8)],
            Flexible(child: Text(rotulo, textAlign: TextAlign.center)),
          ]);
    final acao = (carregando || ModoLeitura.of(context)) ? null : onPressed;
    final estilo = ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, altura)));
    // container: sem ele o botão se funde ao cartão de cima (SecaoCard) e o
    // cartão inteiro vira um "botão" que cobre o de verdade (no web, o toque
    // no centro do cartão caía fora do botão desenhado).
    return Semantics(
      container: true,
      button: true,
      label: rotulo,
      enabled: acao != null,
      child: secundario
          ? OutlinedButton(onPressed: acao, style: estilo, child: filho)
          : FilledButton(onPressed: acao, style: estilo, child: filho),
    );
  }
}

/// Selo de semáforo (verde/amarelo/vermelho) com texto, nunca só cor.
class SemaforoChip extends StatelessWidget {
  const SemaforoChip({super.key, required this.semaforo, this.rotulo});

  final String? semaforo;
  final String? rotulo;

  static (Color, Color, String, IconData) _visual(String? s) => switch (s) {
        'verde' => (AppColors.successLight, AppColors.success, 'Dentro da faixa', Icons.check_circle),
        'amarelo' => (AppColors.warningLight, AppColors.warning, 'Atenção', Icons.warning_amber),
        'vermelho' => (AppColors.dangerLight, AppColors.danger, 'Fora da faixa', Icons.error),
        _ => (AppColors.gray200, AppColors.gray700, 'Sem medição', Icons.help_outline),
      };

  @override
  Widget build(BuildContext context) {
    final (fundo, texto, padrao, icone) = _visual(semaforo);
    final r = rotulo ?? padrao;
    return Semantics(
      label: 'Semáforo: $r',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, color: texto, size: 18),
          const SizedBox(width: 6),
          Text(r, style: TextStyle(color: texto, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

/// Selo "a validar pelo veterinário" para limiares provisórios.
class AvisoVeterinario extends StatelessWidget {
  const AvisoVeterinario({super.key, this.texto = 'Limiares a validar pelo veterinário. O app não faz diagnóstico.'});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(8)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.info_outline, color: AppColors.info, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: const TextStyle(color: AppColors.gray800))),
      ]),
    );
  }
}

/// Indicador de sincronização de um registro local.
class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, required this.status});

  final String? status;

  @override
  Widget build(BuildContext context) {
    if (status == null || status == 'synced') return const SizedBox.shrink();
    final erro = status == 'error';
    return Tooltip(
      message: erro ? 'Recusado pelo servidor' : 'Aguardando envio',
      child: Icon(erro ? Icons.error_outline : Icons.cloud_upload_outlined,
          size: 18, color: erro ? AppColors.danger : AppColors.warning),
    );
  }
}

/// Seletor de galpão (lista do aparelho) com o conteúdo do galpão escolhido.
class ComGalpaoSelecionado extends ConsumerStatefulWidget {
  const ComGalpaoSelecionado({
    super.key,
    required this.builder,
    this.galpaoId,
    this.icone = Icons.warehouse_outlined,
    this.nivel,
  });

  final String? galpaoId;
  final IconData icone;

  /// Nível de gravação da tela: quem não pode gravar vê os botões desabilitados.
  final NivelEscrita? nivel;
  final Widget Function(BuildContext context, String galpaoId, String granjaId) builder;

  @override
  ConsumerState<ComGalpaoSelecionado> createState() => _ComGalpaoState();
}

class _ComGalpaoState extends ConsumerState<ComGalpaoSelecionado> {
  String _sel = '';

  @override
  void initState() {
    super.initState();
    _sel = widget.galpaoId ?? '';
  }

  @override
  Widget build(BuildContext context) {
    final galpoes = ref.watch(galpoesLocaisProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    if (_sel.isEmpty && galpoes.isNotEmpty) {
      Future.microtask(() {
        if (mounted && _sel.isEmpty) setState(() => _sel = '${galpoes.first['id']}');
      });
    }
    final opcoes = [
      for (final g in galpoes) DropdownOption(value: '${g['id']}', label: '${g['nome'] ?? 'Galpão'}'),
    ];
    final escolhido = galpoes.where((g) => '${g['id']}' == _sel).firstOrNull;
    return Column(children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: const Border(bottom: BorderSide(color: AppColors.divider)),
        ),
        child: DropdownField(
          key: const Key('seletor_galpao'),
          label: 'Galpão',
          value: _sel.isNotEmpty ? _sel : null,
          options: opcoes,
          placeholder: 'Selecione um galpão...',
          onSelect: (o) => setState(() => _sel = o.value),
        ),
      ),
      Expanded(
        child: escolhido == null
            ? EmptyState(
                icon: widget.icone,
                titulo: 'Selecione um galpão',
                descricao: galpoes.isEmpty
                    ? 'Nenhum galpão no aparelho ainda. Abra o app com internet para sincronizar.'
                    : 'Escolha um galpão para continuar.',
              )
            : comModoLeitura(
                papel: widget.nivel == null ? null : ref.watch(papelNaGranjaProvider('${escolhido['granja_id'] ?? ''}')).valueOrNull,
                nivel: widget.nivel,
                child: widget.builder(context, _sel, '${escolhido['granja_id'] ?? ''}'),
              ),
      ),
    ]);
  }
}

/// Cartão de seção com título.
class SecaoCard extends StatelessWidget {
  const SecaoCard({super.key, required this.titulo, required this.child, this.acao});

  final String titulo;
  final Widget child;
  final Widget? acao;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(titulo, style: Theme.of(context).textTheme.titleMedium)),
            ?acao,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      ),
    );
  }
}
