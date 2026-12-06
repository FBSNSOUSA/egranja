import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import '../../providers/lote_detail_provider.dart';
import '../../providers/racao_provider.dart';
import '../../widgets/registro_form_layout.dart';

/// Registro do consumo diário de ração (kg). Aceita milhar pt-BR
/// ("1.450,5"), grava no aparelho e entra na fila de sync.
class NovoConsumoScreen extends ConsumerStatefulWidget {
  const NovoConsumoScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovoConsumoScreen> createState() => _NovoConsumoScreenState();
}

class _NovoConsumoScreenState extends ConsumerState<NovoConsumoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantidadeController = TextEditingController();
  DateTime _data = DateTime.now();

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final success = await ref.read(racaoProvider(widget.loteId).notifier).criarConsumo(
          data: dataIso(_data),
          quantidadeKg: NumberUtils.parseGrouped(_quantidadeController.text)!,
        );

    if (!mounted) return;
    if (success) {
      ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
      mostrarSucessoRegistro(context,
          ref.read(racaoProvider(widget.loteId)).successMessage ?? 'Consumo de ração registrado.');
      context.pop();
    } else {
      mostrarErroRegistro(
          context, ref.read(racaoProvider(widget.loteId)).errorMessage ?? 'Não foi possível salvar o consumo.',
          tentarDeNovo: _submit);
    }
  }

  @override
  void dispose() {
    _quantidadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(racaoProvider(widget.loteId));

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _data,
      campos: [
        DatePickerField(
          key: const Key('racao_data'),
          label: 'Data',
          value: _data,
          required: true,
          maximumDate: DateTime.now(),
          onChange: (date) => setState(() => _data = date),
        ),
        kEspacoCampos,
        FormFieldWidget(
          key: const Key('racao_quantidade'),
          label: 'Quantidade de ração consumida',
          placeholder: 'Ex.: 1.450,5',
          helperText: 'Ração servida às aves no dia, em quilos.',
          keyboardType: NumericInput.decimalKeyboard,
          inputFormatters: NumericInput.grouped(decimalDigits: 2),
          suffix: 'kg',
          controller: _quantidadeController,
          required: true,
          validator: Validators.decimal(grouped: true, unit: 'kg'),
        ),
      ],
      botao: BotaoSalvarRegistro(
        key: const Key('racao_salvar'),
        rotulo: 'Salvar consumo',
        salvando: state.isSaving,
        onPressed: _submit,
      ),
    );
  }
}
