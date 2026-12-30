import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';
import '../../providers/agua_provider.dart';
import '../../providers/ficha_b2_provider.dart';
import '../../providers/lote_detail_provider.dart';
import '../../widgets/registro_form_layout.dart';

/// Registro do consumo diário de água. Dois modos (D118): a **leitura do
/// hidrômetro** (m³ acumulado e horário da leitura, como na ficha da
/// integradora; o consumo do dia sai da diferença para a leitura anterior)
/// ou o consumo direto em litros (milhar pt-BR, "2.800" ou "1.500,75").
/// Grava no aparelho e entra na fila de sync.
class NovoConsumoAguaScreen extends ConsumerStatefulWidget {
  const NovoConsumoAguaScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovoConsumoAguaScreen> createState() => _NovoConsumoAguaScreenState();
}

class _NovoConsumoAguaScreenState extends ConsumerState<NovoConsumoAguaScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantidadeController = TextEditingController();
  final _leituraController = TextEditingController();
  DateTime _data = DateTime.now();
  TimeOfDay _hora = TimeOfDay.now();
  bool _troca = false;

  /// `leitura` ou `litros`. Nulo até o usuário escolher: segue os registros
  /// do lote (com leitura anterior, abre na leitura).
  String? _modo;

  DateTime get _lidoEm => DateTime(_data.year, _data.month, _data.day, _hora.hour, _hora.minute);

  Future<void> _submit(String modo) async {
    if (!_formKey.currentState!.validate()) return;
    final notifier = ref.read(aguaProvider(widget.loteId).notifier);
    final success = modo == 'leitura'
        ? await notifier.criar(
            data: dataIso(_data),
            leituraM3: NumberUtils.parseGrouped(_leituraController.text)!,
            lidoEm: _lidoEm,
            trocaHidrometro: _troca,
          )
        : await notifier.criar(
            data: dataIso(_data),
            quantidadeLitros: NumberUtils.parseGrouped(_quantidadeController.text)!,
          );

    if (!mounted) return;
    if (success) {
      ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
      mostrarSucessoRegistro(context,
          ref.read(aguaProvider(widget.loteId)).successMessage ?? 'Consumo de água registrado.');
      context.pop();
    } else {
      mostrarErroRegistro(
          context, ref.read(aguaProvider(widget.loteId)).errorMessage ?? 'Não foi possível salvar o consumo de água.',
          tentarDeNovo: () => _submit(modo));
    }
  }

  @override
  void dispose() {
    _quantidadeController.dispose();
    _leituraController.dispose();
    super.dispose();
  }

  Future<void> _escolherHora() async {
    final h = await showTimePicker(context: context, initialTime: _hora, helpText: 'Horário da leitura');
    if (h != null) setState(() => _hora = h);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(aguaProvider(widget.loteId));
    final registros = ref.watch(registrosAguaProvider(widget.loteId)).valueOrNull ?? const <Map<String, dynamic>>[];
    final temLeitura = registros.any((r) => r['leitura_hidrometro_m3'] != null);
    final modo = _modo ?? (temLeitura ? 'leitura' : 'litros');
    final anterior = leituraAnterior(registros, _lidoEm.toUtc());
    final leitura = NumberUtils.parseGrouped(_leituraController.text);
    final theme = Theme.of(context);

    String previa() {
      if (_troca) return 'Troca de hidrômetro: esta leitura começa a nova contagem, sem consumo.';
      if (anterior == null) return 'Primeira leitura do lote: o consumo começa a contar na próxima leitura.';
      if (leitura == null) return 'Leitura anterior: ${NumberUtils.formatDecimal(anterior, 3)} m³.';
      final l = consumoDerivadoLitros(anterior, leitura);
      if (l == null) return 'A leitura é menor que a anterior (${NumberUtils.formatDecimal(anterior, 3)} m³). Confira ou marque a troca.';
      return 'Consumo do dia: ${NumberUtils.formatDecimal(l / 1000, 3)} m³ (${NumberUtils.formatDecimal(l, 0)} L).';
    }

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _data,
      campos: [
        SegmentedButton<String>(
          key: const Key('agua_modo'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'leitura', label: Text('Leitura do hidrômetro'), icon: Icon(Icons.speed_outlined)),
            ButtonSegment(value: 'litros', label: Text('Litros'), icon: Icon(Icons.water_drop_outlined)),
          ],
          selected: {modo},
          onSelectionChanged: (s) => setState(() => _modo = s.first),
        ),
        kEspacoCampos,
        DatePickerField(
          key: const Key('agua_data'),
          label: 'Data',
          value: _data,
          required: true,
          maximumDate: DateTime.now(),
          onChange: (date) => setState(() => _data = date),
        ),
        kEspacoCampos,
        if (modo == 'litros')
          FormFieldWidget(
            key: const Key('agua_quantidade'),
            label: 'Quantidade de água consumida',
            placeholder: 'Ex.: 2.800',
            helperText: 'Consumo do dia, em litros.',
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.grouped(decimalDigits: 2),
            suffix: 'L',
            controller: _quantidadeController,
            required: true,
            validator: Validators.decimal(grouped: true, unit: 'L'),
          )
        else ...[
          OutlinedButton.icon(
            key: const Key('agua_hora'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _escolherHora,
            icon: const Icon(Icons.schedule),
            label: Text('Horário da leitura: ${_hora.format(context)}'),
          ),
          kEspacoCampos,
          FormFieldWidget(
            key: const Key('agua_leitura'),
            label: 'Leitura do hidrômetro',
            placeholder: 'Ex.: 1.504,250',
            helperText: 'Número acumulado no visor, em m³.',
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.grouped(decimalDigits: 3),
            suffix: 'm³',
            controller: _leituraController,
            required: true,
            onChanged: (_) => setState(() {}),
            validator: (t) {
              final v = NumberUtils.parseGrouped(t ?? '');
              if (v == null) return 'Informe a leitura em m³.';
              if (!_troca && anterior != null && v < anterior) {
                return 'Menor que a leitura anterior (${NumberUtils.formatDecimal(anterior, 3)} m³).';
              }
              return null;
            },
          ),
          const SizedBox(height: GranjexEspaco.sm),
          Text(previa(), key: const Key('agua_previa'), style: theme.textTheme.bodyMedium),
          CheckboxListTile(
            key: const Key('agua_troca'),
            contentPadding: EdgeInsets.zero,
            value: _troca,
            onChanged: (v) => setState(() => _troca = v ?? false),
            title: const Text('Troquei o hidrômetro'),
            subtitle: const Text('A contagem recomeça nesta leitura.'),
          ),
        ],
      ],
      botao: BotaoSalvarRegistro(
        key: const Key('agua_salvar'),
        rotulo: modo == 'leitura' ? 'Salvar leitura' : 'Salvar consumo',
        salvando: state.isSaving,
        onPressed: () => _submit(modo),
      ),
    );
  }
}
