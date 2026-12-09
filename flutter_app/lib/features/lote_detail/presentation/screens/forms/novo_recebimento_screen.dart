import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import '../../providers/lote_detail_provider.dart';
import '../../providers/racao_provider.dart';
import '../../widgets/registro_form_layout.dart';

/// Fases de ração na avicultura de corte. O valor é exatamente o nome em
/// `tipos_racao` (dados de referência, sem acento): o sync recusa outro nome.
/// Só o rótulo tem acento. Também usada pela foto de anotação (D101).
const kTiposRacaoOpcoes = [
  DropdownOption(value: 'Pre-Inicial', label: 'Pré-inicial (1 a 7 dias)'),
  DropdownOption(value: 'Inicial', label: 'Inicial (8 a 21 dias)'),
  DropdownOption(value: 'Crescimento', label: 'Crescimento (22 a 35 dias)'),
  DropdownOption(value: 'Finalizacao', label: 'Finalização (36 dias até a retirada)'),
];

/// Registro do recebimento de ração (kg, com milhar pt-BR: "12.000").
class NovoRecebimentoScreen extends ConsumerStatefulWidget {
  const NovoRecebimentoScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovoRecebimentoScreen> createState() => _NovoRecebimentoScreenState();
}

class _NovoRecebimentoScreenState extends ConsumerState<NovoRecebimentoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantidadeController = TextEditingController();
  final _fornecedorController = TextEditingController();
  final _loteRacaoController = TextEditingController();
  DateTime _dataRecebimento = DateTime.now();
  String? _tipoRacao;
  String? _origem;
  String? _erroTipo;
  String? _erroOrigem;

  static const _tiposRacao = kTiposRacaoOpcoes;

  static const _origens = [
    DropdownOption(value: 'compra', label: 'Compra'),
    DropdownOption(value: 'remanescente_anterior', label: 'Sobra do lote anterior'),
    DropdownOption(value: 'sobra_final', label: 'Sobra final'),
  ];

  Future<void> _submit() async {
    final valido = _formKey.currentState!.validate();
    setState(() {
      _erroTipo = _tipoRacao == null ? 'Selecione o tipo de ração.' : null;
      _erroOrigem = _origem == null ? 'Selecione a origem.' : null;
    });
    if (!valido || _tipoRacao == null || _origem == null) return;

    String? opcional(TextEditingController c) => c.text.trim().isNotEmpty ? c.text.trim() : null;
    final success = await ref.read(racaoProvider(widget.loteId).notifier).criarRecebimento(
          dataRecebimento: dataIso(_dataRecebimento),
          quantidadeKg: NumberUtils.parseGrouped(_quantidadeController.text)!,
          tipoRacao: _tipoRacao!,
          fornecedor: opcional(_fornecedorController),
          loteRacao: opcional(_loteRacaoController),
          origem: _origem!,
        );

    if (!mounted) return;
    if (success) {
      ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
      mostrarSucessoRegistro(context,
          ref.read(racaoProvider(widget.loteId)).successMessage ?? 'Recebimento de ração registrado.');
      context.pop();
    } else {
      mostrarErroRegistro(
          context, ref.read(racaoProvider(widget.loteId)).errorMessage ?? 'Não foi possível salvar o recebimento.',
          tentarDeNovo: _submit);
    }
  }

  @override
  void dispose() {
    _quantidadeController.dispose();
    _fornecedorController.dispose();
    _loteRacaoController.dispose();
    super.dispose();
  }

  Widget _erro(String? texto, String chave) => texto == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: GranjexEspaco.xs, left: GranjexEspaco.md),
          child: Text(texto,
              key: Key(chave),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: GranjexCores.erro)),
        );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(racaoProvider(widget.loteId));

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _dataRecebimento,
      campos: [
        DatePickerField(
          key: const Key('recebimento_data'),
          label: 'Data do recebimento',
          value: _dataRecebimento,
          required: true,
          maximumDate: DateTime.now(),
          onChange: (date) => setState(() => _dataRecebimento = date),
        ),
        kEspacoCampos,
        FormFieldWidget(
          key: const Key('recebimento_quantidade'),
          label: 'Quantidade recebida',
          placeholder: 'Ex.: 12.000',
          helperText: 'Peso da nota ou do romaneio da ração, em quilos.',
          keyboardType: NumericInput.decimalKeyboard,
          inputFormatters: NumericInput.grouped(decimalDigits: 2),
          suffix: 'kg',
          controller: _quantidadeController,
          required: true,
          validator: Validators.decimal(grouped: true, unit: 'kg'),
        ),
        kEspacoCampos,
        DropdownField(
          key: const Key('recebimento_tipo_racao'),
          label: 'Tipo de ração',
          value: _tipoRacao,
          options: _tiposRacao,
          required: true,
          placeholder: 'Selecione a fase da ração',
          onSelect: (option) => setState(() {
            _tipoRacao = option.value;
            _erroTipo = null;
          }),
        ),
        _erro(_erroTipo, 'recebimento_tipo_erro'),
        kEspacoCampos,
        DropdownField(
          key: const Key('recebimento_origem'),
          label: 'Origem',
          value: _origem,
          options: _origens,
          required: true,
          placeholder: 'Selecione a origem',
          onSelect: (option) => setState(() {
            _origem = option.value;
            _erroOrigem = null;
          }),
        ),
        _erro(_erroOrigem, 'recebimento_origem_erro'),
        kEspacoCampos,
        FormFieldWidget(
          key: const Key('recebimento_fornecedor'),
          label: 'Fornecedor (opcional)',
          placeholder: 'Ex.: fábrica da integradora',
          controller: _fornecedorController,
        ),
        kEspacoCampos,
        FormFieldWidget(
          key: const Key('recebimento_lote_racao'),
          label: 'Lote da ração (opcional)',
          placeholder: 'Número impresso no saco ou na nota',
          controller: _loteRacaoController,
        ),
      ],
      botao: BotaoSalvarRegistro(
        key: const Key('recebimento_salvar'),
        rotulo: 'Salvar recebimento',
        salvando: state.isSaving,
        onPressed: _submit,
      ),
    );
  }
}
