import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/features/lote_detail/domain/assistencia_tecnica.dart';
import '../../providers/assistencia_provider.dart';
import '../../widgets/ficha_pagina4_cards.dart' show NovaOrientacao, NovaOrientacaoDialog, corResultado;
import '../../widgets/lote_contexto_header.dart' show loteParaContexto;
import '../../widgets/registro_form_layout.dart';

/// Visita técnica (Onda C1, D126 a D130): os 19 itens da ficha com botões
/// grandes (OK, Atenção, Não conforme, N.A.), foto e observação por item,
/// data, hora e idade preenchidas, retirada de ração, orientações e o
/// "Dar visto". Tudo grava no aparelho e funciona sem sinal; só as fotos
/// precisam de conexão para subir.
class VisitaTecnicaScreen extends ConsumerStatefulWidget {
  const VisitaTecnicaScreen({super.key, required this.loteId, this.agora});

  final String loteId;

  /// Instante da visita (testes).
  final DateTime? agora;

  @override
  ConsumerState<VisitaTecnicaScreen> createState() => _VisitaTecnicaScreenState();
}

class _ItemEstado {
  ResultadoAvaliacao? resultado;
  String? observacao;
  final List<String> fotos = [];
}

class _VisitaTecnicaScreenState extends ConsumerState<VisitaTecnicaScreen> {
  final _formKey = GlobalKey<FormState>();
  final _obs = TextEditingController();
  late DateTime _realizadaEm;
  DateTime? _retirada;
  final Map<String, _ItemEstado> _itens = {for (final i in kItensAvaliacao) i.codigo: _ItemEstado()};
  final List<NovaOrientacao> _orientacoes = [];
  final List<String> _fotosGerais = [];
  String? _enviandoFoto;
  bool _salvando = false;

  @override
  void initState() {
    super.initState();
    _realizadaEm = widget.agora ?? DateTime.now();
  }

  @override
  void dispose() {
    _obs.dispose();
    super.dispose();
  }

  int get _avaliados => _itens.values.where((e) => e.resultado != null).length;

  void _marcarRestantesOk() {
    setState(() {
      for (final e in _itens.values) {
        e.resultado ??= ResultadoAvaliacao.ok;
      }
    });
  }

  Future<void> _escolherDataHora() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _realizadaEm,
      firstDate: DateTime.now().subtract(const Duration(days: 90)),
      lastDate: DateTime.now(),
      helpText: 'Data da visita',
    );
    if (d == null || !mounted) return;
    final h = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_realizadaEm), helpText: 'Hora da visita');
    if (!mounted) return;
    setState(() => _realizadaEm = DateTime(d.year, d.month, d.day, h?.hour ?? _realizadaEm.hour, h?.minute ?? _realizadaEm.minute));
  }

  Future<void> _escolherRetirada() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _retirada ?? _realizadaEm,
      firstDate: DateTime.now().subtract(const Duration(days: 90)),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      helpText: 'Data da retirada de ração',
    );
    if (d == null || !mounted) return;
    final h = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 6, minute: 0), helpText: 'Horário da retirada');
    if (!mounted) return;
    setState(() => _retirada = DateTime(d.year, d.month, d.day, h?.hour ?? 6, h?.minute ?? 0));
  }

  Future<void> _observacao(String codigo) async {
    final r = await showDialog<String>(
      context: context,
      builder: (_) => _ObservacaoItemDialog(titulo: rotuloItem(codigo), inicial: _itens[codigo]!.observacao ?? ''),
    );
    if (r == null) return;
    setState(() => _itens[codigo]!.observacao = r.trim().isEmpty ? null : r.trim());
  }

  /// Foto do item (ou geral, com [codigo] nulo). Precisa de conexão.
  Future<void> _foto(String? codigo) async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1280, maxHeight: 1280, imageQuality: 80);
    if (x == null || !mounted) return;
    setState(() => _enviandoFoto = codigo ?? '_geral');
    try {
      final m = await ref.read(mediaUploadHelperProvider).enviarXFile(x, loteId: widget.loteId, contexto: MidiaContexto.visita);
      if (mounted) setState(() => (codigo == null ? _fotosGerais : _itens[codigo]!.fotos).add(m.id));
    } catch (_) {
      if (mounted) {
        mostrarErroRegistro(context, 'A foto precisa de conexão para subir. A avaliação continua sendo salva no aparelho.');
      }
    } finally {
      if (mounted) setState(() => _enviandoFoto = null);
    }
  }

  Future<void> _novaOrientacao() async {
    final r = await showDialog<NovaOrientacao>(context: context, builder: (_) => const NovaOrientacaoDialog());
    if (r != null) setState(() => _orientacoes.add(r));
  }

  Future<void> _salvar({required bool visto}) async {
    if (visto && _avaliados < kItensAvaliacao.length) {
      mostrarErroRegistro(context, 'Avalie os ${kItensAvaliacao.length} itens antes de dar o visto '
          '(use N.A. para o que não se aplica).');
      return;
    }
    if (_avaliados == 0) {
      mostrarErroRegistro(context, 'Avalie pelo menos um item.');
      return;
    }
    if (visto) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Dar visto na visita?'),
          content: const Text('Depois do visto a visita não pode ser alterada. '
              'Correções viram uma nova visita ou uma orientação.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Revisar')),
            FilledButton(key: const Key('visita_confirmar_visto'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Dar visto')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _salvando = true);
    final repo = ref.read(assistenciaRepoProvider);
    final lote = loteParaContexto(ref, widget.loteId);
    final aloj = DateTime.tryParse(lote?.dataAlojamento ?? '');
    try {
      final vid = await repo.salvarVisita(
        loteId: widget.loteId,
        realizadaEm: _realizadaEm,
        avaliacoes: [
          for (final i in kItensAvaliacao)
            if (_itens[i.codigo]!.resultado != null)
              AvaliacaoItem(
                itemCodigo: i.codigo,
                resultado: _itens[i.codigo]!.resultado!,
                observacao: _itens[i.codigo]!.observacao,
                midiaIds: List.of(_itens[i.codigo]!.fotos),
              ),
        ],
        observacoes: _obs.text,
        retiradaRacaoEm: _retirada,
        visto: visto,
        midiaIds: List.of(_fotosGerais),
        idadeDias: aloj == null ? null : idadeNoDia(aloj, _realizadaEm),
      );
      for (final o in _orientacoes) {
        await repo.salvarOrientacao(
          loteId: widget.loteId,
          visitaId: vid,
          data: dataIso(_realizadaEm),
          texto: o.texto,
          gerarTarefa: o.gerarTarefa,
          prazoTarefa: o.prazo == null ? null : dataIso(o.prazo!),
        );
      }
      if (!mounted) return;
      mostrarSucessoRegistro(context,
          '${visto ? 'Visita com visto salva' : 'Visita salva'} no aparelho. O envio ao servidor é automático.');
      if (context.canPop()) context.pop();
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível salvar a visita.');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Widget _botaoResultado(String codigo, ResultadoAvaliacao r) {
    final sel = _itens[codigo]!.resultado == r;
    final c = corResultado(r);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: SizedBox(
          height: 48,
          child: OutlinedButton(
            key: Key('visita_${codigo}_${r.valor}'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              backgroundColor: sel ? c.fundo : null,
              foregroundColor: sel ? c.cor : GranjexCores.cinzaTexto,
              side: BorderSide(color: sel ? c.cor : GranjexCores.linha, width: sel ? 2 : 1),
            ),
            onPressed: () => setState(() => _itens[codigo]!.resultado = sel ? null : r),
            // Rótulo curto (NC) no botão para todos terem o mesmo tamanho de letra;
            // o leitor de tela e a dica dizem o nome inteiro.
            child: Tooltip(
              message: r.rotulo,
              child: Semantics(
                label: r.rotulo,
                excludeSemantics: true,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(r.curto, style: TextStyle(fontWeight: sel ? FontWeight.w700 : FontWeight.w500)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(ItemAvaliacao it) {
    final e = _itens[it.codigo]!;
    final theme = Theme.of(context);
    return Card(
      key: Key('visita_item_${it.codigo}'),
      margin: const EdgeInsets.only(bottom: GranjexEspaco.sm),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(GranjexEspaco.md, GranjexEspaco.sm, GranjexEspaco.xs, GranjexEspaco.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(it.rotulo, style: theme.textTheme.titleSmall)),
            IconButton(
              key: Key('visita_obs_${it.codigo}'),
              tooltip: 'Observação do item',
              onPressed: () => _observacao(it.codigo),
              icon: Icon(e.observacao == null ? Icons.edit_note : Icons.notes, color: e.observacao == null ? null : GranjexCores.info),
            ),
            IconButton(
              key: Key('visita_foto_${it.codigo}'),
              tooltip: 'Foto do item',
              onPressed: _enviandoFoto != null ? null : () => _foto(it.codigo),
              icon: _enviandoFoto == it.codigo
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Badge(
                      isLabelVisible: e.fotos.isNotEmpty,
                      label: Text('${e.fotos.length}'),
                      child: const Icon(Icons.photo_camera_outlined),
                    ),
            ),
          ]),
          Row(children: [for (final r in ResultadoAvaliacao.values) _botaoResultado(it.codigo, r)]),
          if (e.observacao != null)
            Padding(
              padding: const EdgeInsets.only(top: GranjexEspaco.xs, right: GranjexEspaco.sm),
              child: Text(e.observacao!, style: theme.textTheme.bodySmall),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lote = loteParaContexto(ref, widget.loteId);
    final aloj = DateTime.tryParse(lote?.dataAlojamento ?? '');
    final idade = aloj == null ? null : idadeNoDia(aloj, _realizadaEm);
    final dd = _realizadaEm.day.toString().padLeft(2, '0');
    final mm = _realizadaEm.month.toString().padLeft(2, '0');
    final hh = _realizadaEm.hour.toString().padLeft(2, '0');
    final mi = _realizadaEm.minute.toString().padLeft(2, '0');

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _realizadaEm,
      campos: [
        Text('Avaliação técnica', style: theme.textTheme.titleLarge),
        const SizedBox(height: GranjexEspaco.xs),
        Text('Ficha PLAN_AGR_9014 rev. 12. Salva no aparelho e funciona sem sinal.', style: theme.textTheme.bodySmall),
        kEspacoCampos,
        OutlinedButton.icon(
          key: const Key('visita_data_hora'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 56), alignment: Alignment.centerLeft),
          onPressed: _escolherDataHora,
          icon: const Icon(Icons.event),
          label: Text('Visita em $dd/$mm/${_realizadaEm.year} às $hh:$mi${idade == null ? '' : ' · $idade dias'}'),
        ),
        kEspacoCampos,
        Row(children: [
          Expanded(
            child: Text('$_avaliados de ${kItensAvaliacao.length} itens avaliados',
                key: const Key('visita_progresso'), style: theme.textTheme.bodyMedium),
          ),
          TextButton.icon(
            key: const Key('visita_restantes_ok'),
            onPressed: _avaliados == kItensAvaliacao.length ? null : _marcarRestantesOk,
            icon: const Icon(Icons.done_all),
            label: const Text('Restantes OK'),
          ),
        ]),
        Text('NC = não conforme · N.A. = não se aplica', style: theme.textTheme.bodySmall),
        const SizedBox(height: GranjexEspaco.sm),
        for (final it in kItensAvaliacao) _item(it),
        kEspacoCampos,
        TextField(
          key: const Key('visita_observacoes'),
          controller: _obs,
          minLines: 2,
          maxLines: 5,
          maxLength: 4000,
          decoration: const InputDecoration(labelText: 'Observações da visita (opcional)'),
        ),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('visita_retirada'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52), alignment: Alignment.centerLeft),
              onPressed: _escolherRetirada,
              icon: const Icon(Icons.grain),
              label: Text(_retirada == null
                  ? 'Data e horário da retirada de ração'
                  : 'Retirada de ração: ${_retirada!.day.toString().padLeft(2, '0')}/'
                      '${_retirada!.month.toString().padLeft(2, '0')} às '
                      '${_retirada!.hour.toString().padLeft(2, '0')}:${_retirada!.minute.toString().padLeft(2, '0')}'),
            ),
          ),
          if (_retirada != null)
            IconButton(
                tooltip: 'Limpar a retirada', onPressed: () => setState(() => _retirada = null), icon: const Icon(Icons.close)),
        ]),
        const SizedBox(height: GranjexEspaco.sm),
        OutlinedButton.icon(
          key: const Key('visita_foto_geral'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 52), alignment: Alignment.centerLeft),
          onPressed: _enviandoFoto != null ? null : () => _foto(null),
          icon: const Icon(Icons.add_a_photo_outlined),
          label: Text(_fotosGerais.isEmpty ? 'Foto da visita (opcional)' : '${_fotosGerais.length} ${NumberUtils.pluralizar(_fotosGerais.length, 'foto', 'fotos')} da visita'),
        ),
        kEspacoCampos,
        Row(children: [
          Expanded(child: Text('Orientações técnicas', style: theme.textTheme.titleMedium)),
          TextButton.icon(
            key: const Key('visita_nova_orientacao'),
            onPressed: _novaOrientacao,
            icon: const Icon(Icons.add),
            label: const Text('Orientação'),
          ),
        ]),
        if (_orientacoes.isEmpty)
          Text('Nenhuma orientação nesta visita.', style: theme.textTheme.bodySmall)
        else
          for (final (i, o) in _orientacoes.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(Icons.arrow_right_alt),
              title: Text(o.texto),
              subtitle: o.gerarTarefa
                  ? Text('Vira tarefa para o produtor${o.prazo == null ? '' : ' até ${dataBr(o.prazo!)}'}',
                      style: theme.textTheme.bodySmall?.copyWith(color: GranjexCores.info))
                  : null,
              trailing: IconButton(
                tooltip: 'Remover a orientação',
                icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                onPressed: () => setState(() => _orientacoes.removeAt(i)),
              ),
            ),
      ],
      botao: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BotaoSalvarRegistro(
          key: const Key('visita_dar_visto'),
          rotulo: 'Dar visto e salvar',
          icone: Icons.verified_outlined,
          salvando: _salvando,
          onPressed: () => _salvar(visto: true),
        ),
        const SizedBox(height: GranjexEspaco.sm),
        SizedBox(
          height: 52,
          child: OutlinedButton(
            key: const Key('visita_salvar_sem_visto'),
            onPressed: _salvando ? null : () => _salvar(visto: false),
            child: const Text('Salvar sem visto'),
          ),
        ),
      ]),
    );
  }
}

/// Observação de um item (o diálogo é dono do controlador).
class _ObservacaoItemDialog extends StatefulWidget {
  const _ObservacaoItemDialog({required this.titulo, required this.inicial});

  final String titulo;
  final String inicial;

  @override
  State<_ObservacaoItemDialog> createState() => _ObservacaoItemDialogState();
}

class _ObservacaoItemDialogState extends State<_ObservacaoItemDialog> {
  late final _c = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: TextField(
        key: const Key('visita_obs_item'),
        controller: _c,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        maxLength: 2000,
        decoration: const InputDecoration(hintText: 'Ex.: 31 °C na pinteira'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('visita_obs_item_salvar'),
          onPressed: () => Navigator.pop(context, _c.text),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
