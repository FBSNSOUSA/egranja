import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/lote_detail/domain/assistencia_tecnica.dart' show kAvisoFichaPrimeiroCaminhao;
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../domain/regras_operacionais.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Romaneio de apanha e entrega (I2). Os totais viram a sugestão do
/// fechamento do lote (D22). No primeiro caminhão, o app lembra de enviar a
/// ficha do lote junto (D132).
class RomaneioScreen extends StatelessWidget {
  const RomaneioScreen({super.key, this.loteId});

  final String? loteId;

  @override
  Widget build(BuildContext context) {
    return ComLoteSelecionado(
      loteId: loteId,
      icone: Icons.local_shipping_outlined,
      nivel: NivelEscrita.registro,
      builder: (context, id) => RomaneioConteudo(key: ValueKey(id), loteId: id),
    );
  }
}

class RomaneioConteudo extends ConsumerStatefulWidget {
  const RomaneioConteudo({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<RomaneioConteudo> createState() => _RomaneioState();
}

class _RomaneioState extends ConsumerState<RomaneioConteudo> {
  final _form = GlobalKey<FormState>();
  final _veiculo = TextEditingController();
  final _aves = TextEditingController();
  final _bruto = TextEditingController();
  final _liquido = TextEditingController();
  final _mortas = TextEditingController(text: '0');
  final _condenadas = TextEditingController(text: '0');
  DateTime _data = DateTime.now();

  @override
  void dispose() {
    for (final c in [_veiculo, _aves, _bruto, _liquido, _mortas, _condenadas]) {
      c.dispose();
    }
    super.dispose();
  }

  /// kg digitados -> gramas inteiras.
  int? _g(TextEditingController c) {
    final v = NumberUtils.parseDecimal(c.text);
    return v == null ? null : (v * 1000).round();
  }

  Future<void> _salvar() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(syncedRecordsProvider);
    final bruto = _bruto.text.trim().isEmpty ? null : _g(_bruto);
    final primeiro = (ref
                .read(registrosLocaisProvider((entity: SyncEntity.romaneio, parentId: widget.loteId, campoData: 'data')))
                .valueOrNull ??
            const [])
        .isEmpty;
    final reg = <String, dynamic>{
      'lote_id': widget.loteId,
      'data': hojeIso(_data),
      'veiculo': _veiculo.text.trim().isEmpty ? null : _veiculo.text.trim(),
      'aves_carregadas': NumberUtils.parseInt(_aves.text),
      'peso_bruto_g': bruto,
      'peso_liquido_g': _g(_liquido),
      'mortas_chegada': NumberUtils.parseInt(_mortas.text) ?? 0,
      'condenadas': NumberUtils.parseInt(_condenadas.text) ?? 0,
    };
    await repo.save(entity: SyncEntity.romaneio, id: repo.newId(), record: reg, payload: reg);
    for (final c in [_veiculo, _aves, _bruto, _liquido]) {
      c.clear();
    }
    _mortas.text = '0';
    _condenadas.text = '0';
    ref.invalidate(resumoRomaneiosProvider(widget.loteId));
    if (mounted) mostrarSnack(context, msgSalvoNoAparelho('Romaneio salvo'));
    if (primeiro && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('romaneio_aviso_ficha'),
          icon: const Icon(Icons.assignment_outlined),
          title: const Text('Envie a ficha neste caminhão'),
          content: const Text(kAvisoFichaPrimeiroCaminhao),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendi'))],
        ),
      );
    }
  }

  String? _inteiro(String? t, {bool obrigatorio = true, int min = 0}) {
    if (t == null || t.trim().isEmpty) return obrigatorio ? 'Obrigatório' : null;
    final v = NumberUtils.parseInt(t);
    if (v == null || v < min) return 'Número inválido';
    return null;
  }

  String? _peso(String? t, {bool obrigatorio = true}) {
    if (t == null || t.trim().isEmpty) return obrigatorio ? 'Obrigatório' : null;
    final v = NumberUtils.parseDecimal(t);
    if (v == null || v <= 0) return 'Peso inválido';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final lista = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.romaneio, parentId: widget.loteId, campoData: 'data')))
            .valueOrNull ??
        const <Map<String, dynamic>>[];
    var carregadas = 0, mortas = 0, cond = 0, liquidoG = 0;
    for (final r in lista) {
      carregadas += (r['aves_carregadas'] as num?)?.toInt() ?? 0;
      mortas += (r['mortas_chegada'] as num?)?.toInt() ?? 0;
      cond += (r['condenadas'] as num?)?.toInt() ?? 0;
      liquidoG += (r['peso_liquido_g'] as num?)?.toInt() ?? 0;
    }
    final entregues = avesEntregues(carregadas, mortas, cond);

    return ListView(padding: const EdgeInsets.all(16), children: [
      SecaoCard(
        titulo: 'Total entregue (vai para o fechamento)',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${lista.length} ${lista.length == 1 ? 'romaneio' : 'romaneios'}', key: const Key('romaneio_qtd')),
          Text('Aves entregues: ${NumberUtils.formatInt(entregues)}', key: const Key('romaneio_aves_entregues')),
          Text('Peso entregue: ${fmtDec(liquidoG / 1000, 1)} kg', key: const Key('romaneio_peso_entregue')),
          Text('Carregadas ${NumberUtils.formatInt(carregadas)}, mortas na chegada ${NumberUtils.formatInt(mortas)}, '
              'condenadas ${NumberUtils.formatInt(cond)}.'),
        ]),
      ),
      SecaoCard(
        titulo: 'Novo romaneio',
        child: Form(
          key: _form,
          child: Column(children: [
            DatePickerField(key: const Key('romaneio_data'), label: 'Data', value: _data, maximumDate: DateTime.now(), onChange: (d) => setState(() => _data = d)),
            const SizedBox(height: 12),
            FormFieldWidget(key: const Key('romaneio_veiculo'), label: 'Veículo (placa)', controller: _veiculo),
            const SizedBox(height: 12),
            FormFieldWidget(
              key: const Key('romaneio_aves'),
              label: 'Aves carregadas',
              controller: _aves,
              required: true,
              keyboardType: NumericInput.integerKeyboard,
              inputFormatters: NumericInput.integer(),
              validator: (t) => _inteiro(t, min: 1),
            ),
            const SizedBox(height: 12),
            FormFieldWidget(
              key: const Key('romaneio_bruto'),
              label: 'Peso bruto',
              suffix: 'kg',
              controller: _bruto,
              keyboardType: NumericInput.decimalKeyboard,
              inputFormatters: NumericInput.decimal(decimalDigits: 3),
              validator: (t) => _peso(t, obrigatorio: false),
            ),
            const SizedBox(height: 12),
            FormFieldWidget(
              key: const Key('romaneio_liquido'),
              label: 'Peso líquido entregue',
              suffix: 'kg',
              controller: _liquido,
              required: true,
              keyboardType: NumericInput.decimalKeyboard,
              inputFormatters: NumericInput.decimal(decimalDigits: 3),
              validator: _peso,
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: FormFieldWidget(
                  key: const Key('romaneio_mortas'),
                  label: 'Mortas na chegada',
                  controller: _mortas,
                  keyboardType: NumericInput.integerKeyboard,
                  inputFormatters: NumericInput.integer(),
                  validator: (t) => _inteiro(t, obrigatorio: false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FormFieldWidget(
                  key: const Key('romaneio_condenadas'),
                  label: 'Condenadas',
                  controller: _condenadas,
                  keyboardType: NumericInput.integerKeyboard,
                  inputFormatters: NumericInput.integer(),
                  validator: (t) => _inteiro(t, obrigatorio: false),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            OpBotao(key: const Key('romaneio_salvar'), rotulo: 'Salvar romaneio', icone: Icons.save_outlined, onPressed: _salvar),
          ]),
        ),
      ),
      SecaoCard(
        titulo: 'Romaneios do lote',
        child: lista.isEmpty
            ? const Text('Nenhum romaneio registrado.')
            : Column(children: [
                for (final r in lista)
                  ListTile(
                    key: Key('romaneio_${r['id']}'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 56,
                    title: Text('${fmtData(r['data'])}${r['veiculo'] != null ? '  -  ${r['veiculo']}' : ''}'),
                    subtitle: Text('${NumberUtils.formatInt((r['aves_carregadas'] as num?) ?? 0)} aves, '
                        '${fmtDec(((r['peso_liquido_g'] as num?) ?? 0) / 1000, 1)} kg líquidos'),
                    trailing: SyncBadge(status: r['sync_status'] as String?),
                  ),
              ]),
      ),
    ]);
  }
}
