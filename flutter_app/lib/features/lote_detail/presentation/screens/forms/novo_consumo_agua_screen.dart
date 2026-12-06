import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import '../../providers/agua_provider.dart';
import '../../providers/lote_detail_provider.dart';
import '../../widgets/registro_form_layout.dart';

/// Registro do consumo diário de água (litros). Aceita milhar pt-BR
/// ("2.800" ou "1.500,75"), grava no aparelho e entra na fila de sync.
class NovoConsumoAguaScreen extends ConsumerStatefulWidget {
  const NovoConsumoAguaScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovoConsumoAguaScreen> createState() => _NovoConsumoAguaScreenState();
}

class _NovoConsumoAguaScreenState extends ConsumerState<NovoConsumoAguaScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantidadeController = TextEditingController();
  DateTime _data = DateTime.now();

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final success = await ref.read(aguaProvider(widget.loteId).notifier).criar(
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
    final state = ref.watch(aguaProvider(widget.loteId));

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _data,
      campos: [
        DatePickerField(
          key: const Key('agua_data'),
          label: 'Data',
          value: _data,
          required: true,
          maximumDate: DateTime.now(),
          onChange: (date) => setState(() => _data = date),
        ),
        kEspacoCampos,
        FormFieldWidget(
          key: const Key('agua_quantidade'),
          label: 'Quantidade de água consumida',
          placeholder: 'Ex.: 2.800',
          helperText: 'Consumo do dia pelo hidrômetro, em litros.',
          keyboardType: NumericInput.decimalKeyboard,
          inputFormatters: NumericInput.grouped(decimalDigits: 2),
          suffix: 'L',
          controller: _quantidadeController,
          required: true,
          validator: Validators.decimal(grouped: true, unit: 'L'),
        ),
      ],
      botao: BotaoSalvarRegistro(
        key: const Key('agua_salvar'),
        rotulo: 'Salvar consumo',
        salvando: state.isSaving,
        onPressed: _submit,
      ),
    );
  }
}
