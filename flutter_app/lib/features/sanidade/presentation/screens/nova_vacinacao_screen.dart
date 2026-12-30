import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import '../providers/vacinacoes_provider.dart';

/// Tela de registro de nova vacinacao.
class NovaVacinacaoScreen extends ConsumerStatefulWidget {
  const NovaVacinacaoScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovaVacinacaoScreen> createState() =>
      _NovaVacinacaoScreenState();
}

class _NovaVacinacaoScreenState extends ConsumerState<NovaVacinacaoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _vacinaOutraController = TextEditingController();
  final _loteProdutoController = TextEditingController();
  final _responsavelController = TextEditingController();
  final _observacaoController = TextEditingController();
  final _doseController = TextEditingController();
  final _fabricanteController = TextEditingController();
  DateTime _data = DateTime.now();

  /// Onde foi aplicada: granja ou incubatório (D105).
  String _local = 'campo';

  /// vacina | probiotico | outro.
  String _tipoProduto = 'vacina';
  String? _vacinaSelecionada;
  String? _viaAdministracao;

  /// Vacinas mais comuns na avicultura de corte brasileira (incluindo as
  /// vetorizadas e o probiótico aplicados no incubatório, D105).
  static const _vacinasComuns = [
    DropdownOption(value: 'HVT-IBD (vetorizada)', label: 'HVT-IBD (vetorizada)'),
    DropdownOption(value: 'HVT-ND (vetorizada)', label: 'HVT-ND (vetorizada)'),
    DropdownOption(value: 'Marek', label: 'Marek (HVT)'),
    DropdownOption(value: 'Gumboro', label: 'Gumboro (IBD)'),
    DropdownOption(value: 'Newcastle', label: 'Newcastle (ND)'),
    DropdownOption(value: 'Bronquite Infecciosa', label: 'Bronquite Infecciosa (IB)'),
    DropdownOption(value: 'Bouba Aviaria', label: 'Bouba aviária'),
    DropdownOption(value: 'Bouba suave', label: 'Bouba suave'),
    DropdownOption(value: 'Influenza Aviaria', label: 'Influenza aviária'),
    DropdownOption(value: 'Coccidiose', label: 'Coccidiose'),
    DropdownOption(value: 'Reovirus', label: 'Reovírus'),
    DropdownOption(value: 'Probiotico', label: 'Probiótico'),
    DropdownOption(value: 'Outra', label: 'Outra (especificar)'),
  ];

  /// Vias de administracao padrao para vacinas avicolas.
  static const _viasAdministracao = [
    DropdownOption(value: 'Agua de bebida', label: 'Água de bebida'),
    DropdownOption(value: 'Spray ocular', label: 'Spray ocular (gota no olho)'),
    DropdownOption(value: 'Subcutanea', label: 'Subcutânea'),
    DropdownOption(value: 'Intramuscular', label: 'Intramuscular'),
    DropdownOption(value: 'Spray', label: 'Spray (nebulização)'),
    DropdownOption(value: 'Membrana alar', label: 'Membrana alar'),
    DropdownOption(value: 'In ovo', label: 'In ovo (incubatório)'),
    DropdownOption(value: 'Outra', label: 'Outra'),
  ];

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_vacinaSelecionada == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecione o tipo de vacina.')),
      );
      return;
    }

    // Se "Outra", usar o texto digitado; caso contrario, o valor do dropdown
    final nomeVacina = _vacinaSelecionada == 'Outra'
        ? _vacinaOutraController.text.trim()
        : _vacinaSelecionada!;

    if (nomeVacina.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe o nome da vacina.')),
      );
      return;
    }

    final dataFormatted =
        '${_data.year}-${_data.month.toString().padLeft(2, '0')}-${_data.day.toString().padLeft(2, '0')}';

    final success = await ref
        .read(vacinacoesProvider(widget.loteId).notifier)
        .criar(
          vacina: nomeVacina,
          data: dataFormatted,
          loteProduto: _loteProdutoController.text.trim(),
          viaAdministracao: _viaAdministracao,
          responsavel: _responsavelController.text.trim(),
          observacao: _observacaoController.text.trim(),
          local: _local,
          dose: _doseController.text.trim(),
          fabricante: _fabricanteController.text.trim(),
          tipoProduto: _tipoProduto,
        );

    if (success && mounted) {
      final message =
          ref.read(vacinacoesProvider(widget.loteId)).successMessage;
      if (message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
      context.pop();
    } else if (mounted) {
      final error =
          ref.read(vacinacoesProvider(widget.loteId)).errorMessage;
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _vacinaOutraController.dispose();
    _loteProdutoController.dispose();
    _responsavelController.dispose();
    _observacaoController.dispose();
    _doseController.dispose();
    _fabricanteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(vacinacoesProvider(widget.loteId));

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DatePickerField(
            label: 'Data de aplicação',
            value: _data,
            required: true,
            maximumDate: DateTime.now(),
            onChange: (date) => setState(() => _data = date),
          ),
          const SizedBox(height: 16),

          DropdownField(
            label: 'Tipo de vacina',
            value: _vacinaSelecionada,
            options: _vacinasComuns,
            required: true,
            placeholder: 'Selecione a vacina...',
            onSelect: (option) => setState(() {
              _vacinaSelecionada = option.value;
              if (option.value == 'Probiotico') _tipoProduto = 'probiotico';
            }),
          ),
          if (_vacinaSelecionada == 'Outra') ...[
            const SizedBox(height: 16),
            FormFieldWidget(
              label: 'Nome da vacina',
              placeholder: 'Especifique o nome da vacina',
              controller: _vacinaOutraController,
              required: true,
              validator: (v) {
                if (_vacinaSelecionada == 'Outra' &&
                    (v == null || v.trim().isEmpty)) {
                  return 'Informe o nome da vacina.';
                }
                return null;
              },
            ),
          ],
          const SizedBox(height: 16),
          Text('Local de aplicação', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            key: const Key('vacinacao_local'),
            segments: const [
              ButtonSegment(value: 'campo', label: Text('Granja'), icon: Icon(Icons.home_work_outlined)),
              ButtonSegment(value: 'incubatorio', label: Text('Incubatório'), icon: Icon(Icons.egg_outlined)),
            ],
            selected: {_local},
            onSelectionChanged: (s) => setState(() => _local = s.first),
          ),
          const SizedBox(height: 16),
          Text('Tipo de produto', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 6),
          SegmentedButton<String>(
            key: const Key('vacinacao_tipo_produto'),
            segments: const [
              ButtonSegment(value: 'vacina', label: Text('Vacina')),
              ButtonSegment(value: 'probiotico', label: Text('Probiótico')),
              ButtonSegment(value: 'outro', label: Text('Outro')),
            ],
            selected: {_tipoProduto},
            onSelectionChanged: (s) => setState(() => _tipoProduto = s.first),
          ),
          const SizedBox(height: 16),

          FormFieldWidget(
            label: 'Lote do produto',
            placeholder: 'Número do lote da vacina (opcional)',
            controller: _loteProdutoController,
          ),
          const SizedBox(height: 16),

          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: FormFieldWidget(
                key: const Key('vacinacao_dose'),
                label: 'Dose',
                placeholder: 'Ex.: 1 ou 0,5 ml',
                controller: _doseController,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FormFieldWidget(
                key: const Key('vacinacao_fabricante'),
                label: 'Fornecedor (laboratório)',
                placeholder: 'Opcional',
                controller: _fabricanteController,
              ),
            ),
          ]),
          const SizedBox(height: 16),

          DropdownField(
            label: 'Via de administração',
            value: _viaAdministracao,
            options: _viasAdministracao,
            placeholder: 'Selecione a via...',
            onSelect: (option) =>
                setState(() => _viaAdministracao = option.value),
          ),
          const SizedBox(height: 16),

          FormFieldWidget(
            label: 'Responsável',
            placeholder: 'Nome do responsável pela vacinação',
            controller: _responsavelController,
          ),
          const SizedBox(height: 16),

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
            child: FilledButton(
              onPressed: state.isSaving ? null : _submit,
              child: state.isSaving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : const Text('Salvar vacinação'),
            ),
          ),
        ],
      ),
    );
  }
}
