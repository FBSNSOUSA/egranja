import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import '../../domain/entities/medicamento.dart';
import '../providers/medicamentos_provider.dart';

/// Unidades da quantidade (iguais ao servidor, D121).
const kUnidadesMedicamento = ['kg', 'g', 'L', 'mL', 'un', 'dose'];

/// Registro de medicamento terapêutico com os campos da ficha (D121):
/// produto, quantidade + unidade, partida, validade, período, carência,
/// veterinário (nome e CRMV) e prescrição. Grava no aparelho; o operador
/// também registra.
class NovoMedicamentoScreen extends ConsumerStatefulWidget {
  const NovoMedicamentoScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovoMedicamentoScreen> createState() => _NovoMedicamentoScreenState();
}

class _NovoMedicamentoScreenState extends ConsumerState<NovoMedicamentoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _medicamentoController = TextEditingController();
  final _dosagemController = TextEditingController();
  final _carenciaController = TextEditingController();
  final _responsavelController = TextEditingController();
  final _observacaoController = TextEditingController();
  final _quantidadeController = TextEditingController();
  final _partidaController = TextEditingController();
  final _vetNomeController = TextEditingController();
  final _vetCrmvController = TextEditingController();
  final _prescricaoController = TextEditingController();
  DateTime _dataInicio = DateTime.now();
  DateTime _dataFim = DateTime.now();
  DateTime? _validade;
  bool _emTratamento = false;
  String? _via;
  String _unidade = 'mL';

  static const _viasAdministracao = [
    DropdownOption(value: 'Oral', label: 'Oral (água de bebida)'),
    DropdownOption(value: 'Racao', label: 'Via ração'),
    DropdownOption(value: 'Injetavel', label: 'Injetável'),
    DropdownOption(value: 'Topica', label: 'Tópica'),
    DropdownOption(value: 'Inalacao', label: 'Inalação (nebulização)'),
    DropdownOption(value: 'Outra', label: 'Outra'),
  ];

  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _br(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// Prévia com as mesmas regras da lista (liberação e validade).
  Medicamento get _previa => Medicamento(
        id: '',
        loteId: widget.loteId,
        dataInicio: _iso(_dataInicio),
        dataFim: _emTratamento ? null : _iso(_dataFim),
        medicamento: '',
        periodoCarenciaDias: NumberUtils.parseInt(_carenciaController.text),
        validade: _validade == null ? null : _iso(_validade!),
      );

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    if (!_emTratamento && _dataFim.isBefore(_dataInicio)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('A data de término deve ser igual ou posterior à de início.')),
      );
      return;
    }

    final carencia = _carenciaController.text.isNotEmpty ? NumberUtils.parseInt(_carenciaController.text) : null;
    final quantidade = NumberUtils.parseGrouped(_quantidadeController.text);

    final success = await ref.read(medicamentosProvider(widget.loteId).notifier).criar(
          medicamento: _medicamentoController.text.trim(),
          dataInicio: _iso(_dataInicio),
          dataFim: _emTratamento ? null : _iso(_dataFim),
          dosagem: _dosagemController.text,
          via: _via,
          periodoCarenciaDias: carencia,
          responsavel: _responsavelController.text,
          observacao: _observacaoController.text,
          quantidade: quantidade,
          unidade: quantidade == null ? null : _unidade,
          partida: _partidaController.text,
          validade: _validade == null ? null : _iso(_validade!),
          veterinarioNome: _vetNomeController.text,
          veterinarioCrmv: _vetCrmvController.text,
          prescricao: _prescricaoController.text,
        );

    if (!mounted) return;
    final st = ref.read(medicamentosProvider(widget.loteId));
    if (success) {
      if (st.successMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(st.successMessage!)));
      }
      context.pop();
    } else if (st.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(st.errorMessage!), backgroundColor: AppColors.danger),
      );
    }
  }

  @override
  void dispose() {
    for (final c in [
      _medicamentoController,
      _dosagemController,
      _carenciaController,
      _responsavelController,
      _observacaoController,
      _quantidadeController,
      _partidaController,
      _vetNomeController,
      _vetCrmvController,
      _prescricaoController,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(medicamentosProvider(widget.loteId));
    final theme = Theme.of(context);
    final previa = _previa;
    const espaco = SizedBox(height: 16);

    Widget secao(String titulo) => Padding(
          padding: const EdgeInsets.only(top: GranjexEspaco.sm, bottom: GranjexEspaco.sm),
          child: Text(titulo, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        );

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          secao('Produto'),
          FormFieldWidget(
            key: const Key('med_nome'),
            label: 'Medicamento',
            placeholder: 'Nome comercial do produto',
            controller: _medicamentoController,
            required: true,
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o nome do medicamento.' : null,
          ),
          espaco,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 3,
              child: FormFieldWidget(
                key: const Key('med_quantidade'),
                label: 'Quantidade usada',
                placeholder: 'Ex.: 1,5',
                controller: _quantidadeController,
                keyboardType: NumericInput.decimalKeyboard,
                inputFormatters: NumericInput.grouped(decimalDigits: 3),
                validator: Validators.decimal(grouped: true, required: false),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                key: const Key('med_unidade'),
                initialValue: _unidade,
                decoration: const InputDecoration(labelText: 'Unidade'),
                items: [for (final u in kUnidadesMedicamento) DropdownMenuItem(value: u, child: Text(u))],
                onChanged: (u) => setState(() => _unidade = u ?? _unidade),
              ),
            ),
          ]),
          espaco,
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: FormFieldWidget(
                key: const Key('med_partida'),
                label: 'Partida',
                placeholder: 'Lote do fabricante',
                controller: _partidaController,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DatePickerField(
                key: const Key('med_validade'),
                label: 'Validade',
                value: _validade,
                onChange: (d) => setState(() => _validade = d),
              ),
            ),
          ]),
          if (previa.validadeVencida) ...[
            const SizedBox(height: 8),
            _Aviso(
              key: const Key('med_aviso_validade'),
              icone: Icons.warning_amber_rounded,
              cor: AppColors.warning,
              fundo: AppColors.warningLight,
              texto: 'A validade (${_br(_validade!)}) vence antes do último dia de uso. '
                  'O registro é aceito, mas confira o produto com o veterinário.',
            ),
          ],
          espaco,
          secao('Administração'),
          DatePickerField(
            key: const Key('med_inicio'),
            label: 'Data de início',
            value: _dataInicio,
            required: true,
            maximumDate: DateTime.now(),
            onChange: (date) => setState(() => _dataInicio = date),
          ),
          SwitchListTile(
            key: const Key('med_em_tratamento'),
            contentPadding: EdgeInsets.zero,
            value: _emTratamento,
            onChanged: (v) => setState(() => _emTratamento = v),
            title: const Text('Tratamento em andamento'),
            subtitle: const Text('Sem data de término: o lote fica em carência até informar o fim.'),
          ),
          if (!_emTratamento) ...[
            DatePickerField(
              key: const Key('med_fim'),
              label: 'Data de término',
              value: _dataFim,
              required: true,
              minimumDate: _dataInicio,
              onChange: (date) => setState(() => _dataFim = date),
            ),
            espaco,
          ],
          FormFieldWidget(
            key: const Key('med_dosagem'),
            label: 'Dosagem',
            placeholder: 'Ex.: 1 mL/L de água',
            controller: _dosagemController,
          ),
          espaco,
          DropdownField(
            label: 'Via de administração',
            value: _via,
            options: _viasAdministracao,
            placeholder: 'Selecione a via...',
            onSelect: (option) => setState(() => _via = option.value),
          ),
          espaco,
          FormFieldWidget(
            key: const Key('med_carencia'),
            label: 'Período de carência',
            placeholder: 'Dias de carência',
            controller: _carenciaController,
            keyboardType: NumericInput.integerKeyboard,
            inputFormatters: NumericInput.integer(),
            suffix: 'dias',
            onChanged: (_) => setState(() {}),
            validator: Validators.integer(required: false, allowZero: true),
          ),
          if (previa.liberacaoEm != null) ...[
            const SizedBox(height: 8),
            Text('Liberação da carência em ${_br(previa.liberacaoEm!)}.',
                key: const Key('med_liberacao'), style: theme.textTheme.bodyMedium),
          ],
          espaco,
          secao('Prescrição'),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 3,
              child: FormFieldWidget(
                key: const Key('med_vet_nome'),
                label: 'Veterinário',
                placeholder: 'Nome do responsável',
                controller: _vetNomeController,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FormFieldWidget(
                key: const Key('med_vet_crmv'),
                label: 'CRMV',
                placeholder: 'Ex.: GO 1234',
                controller: _vetCrmvController,
              ),
            ),
          ]),
          espaco,
          FormFieldWidget(
            key: const Key('med_prescricao'),
            label: 'Prescrição / autorização',
            placeholder: 'Número ou referência da receita',
            controller: _prescricaoController,
          ),
          espaco,
          FormFieldWidget(
            label: 'Responsável pela aplicação',
            placeholder: 'Nome de quem aplicou',
            controller: _responsavelController,
          ),
          espaco,
          FormFieldWidget(
            label: 'Observação',
            placeholder: 'Observações adicionais (opcional)',
            controller: _observacaoController,
            multiline: true,
            numberOfLines: 3,
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              key: const Key('med_salvar'),
              onPressed: state.isSaving ? null : _submit,
              child: state.isSaving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                    )
                  : const Text('Salvar medicamento'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({super.key, required this.icone, required this.cor, required this.fundo, required this.texto});

  final IconData icone;
  final Color cor;
  final Color fundo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icone, color: cor),
        const SizedBox(width: 8),
        Expanded(child: Text(texto)),
      ]),
    );
  }
}
