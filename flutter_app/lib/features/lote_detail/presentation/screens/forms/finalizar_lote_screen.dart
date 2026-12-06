import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/finalizar_lote_payload.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';
import 'package:egranja_flutter/features/operacional/presentation/providers/operacional_providers.dart';
import '../../providers/lote_detail_provider.dart';

/// Tela de finalizacao de lote.
///
/// Coleta dados de encerramento (aves entregues, peso, sobra de racao)
/// e exibe dialogo de confirmacao antes de submeter.
class FinalizarLoteScreen extends ConsumerStatefulWidget {
  const FinalizarLoteScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<FinalizarLoteScreen> createState() =>
      _FinalizarLoteScreenState();
}

class _FinalizarLoteScreenState
    extends ConsumerState<FinalizarLoteScreen> {
  final _formKey = GlobalKey<FormState>();
  final _avesController = TextEditingController();
  final _pesoTotalController = TextEditingController();
  final _sobraRacaoController = TextEditingController();
  DateTime _dataFinalizacao = DateTime.now();
  bool _transferirSobra = true;

  Future<void> _showConfirmDialog() async {
    if (!_formKey.currentState!.validate()) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar Finalizacao'),
        content: const Text(
          'Tem certeza que deseja finalizar este lote? '
          'Esta acao nao pode ser desfeita.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
            ),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _submit();
    }
  }

  Future<void> _submit() async {
    final dataFormatted =
        '${_dataFinalizacao.year}-${_dataFinalizacao.month.toString().padLeft(2, '0')}-${_dataFinalizacao.day.toString().padLeft(2, '0')}';

    final sobraRacao = _sobraRacaoController.text.isNotEmpty
        ? NumberUtils.parseDecimal(_sobraRacaoController.text)
        : null;

    var payload = FinalizarLotePayload(
      dataFinalizacao: dataFormatted,
      avesEntregues: NumberUtils.parseInt(_avesController.text)!,
      // DOM-018: a API recebe gramas; o produtor digita kg do romaneio.
      pesoEntregueG: FinalizarLotePayload.kgParaGramas(
          NumberUtils.parseGrouped(_pesoTotalController.text)!),
      sobraRacaoKg: sobraRacao,
      transferirSobra: _transferirSobra && (sobraRacao ?? 0) > 0,
    );

    final notifier = ref.read(loteDetailProvider(widget.loteId).notifier);
    var resultado = await notifier.finalizarLote(payload);

    // D26: medicamento em carencia na data do abate exige justificativa.
    if (resultado is FinalizacaoEmCarencia && mounted) {
      final justificativa = await _pedirJustificativa(resultado.medicamentos);
      if (justificativa == null || !mounted) return;
      payload = payload.comJustificativa(justificativa);
      resultado = await notifier.finalizarLote(payload);
    }

    if (resultado is FinalizacaoOk && mounted) {
      final message =
          ref.read(loteDetailProvider(widget.loteId)).successMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: AppColors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(message ?? 'Lote finalizado com sucesso!'),
              ),
            ],
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
      // §4.6/§4.11: relatorio de fechamento gerado; oferece compartilhar o PDF.
      await _oferecerRelatorio(resultado.fechamento);
      if (!mounted) return;
      ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
      // Volta para a tela anterior (lote detail)
      context.pop();
    } else if (resultado is FinalizacaoErro && mounted) {
      final error = resultado.mensagem;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: AppColors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(error),
              ),
            ],
          ),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Pede a justificativa do abate em carencia (D26). Nulo = cancelado.
  Future<String?> _pedirJustificativa(List<String> medicamentos) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          key: const Key('dialogo_carencia'),
          title: const Text('Medicamento em carência'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Há medicamento em período de carência na data do abate. '
                  'Para finalizar, registre a justificativa (ex.: laudo do veterinário).',
                ),
                const SizedBox(height: 8),
                for (final m in medicamentos) Text('• $m'),
                const SizedBox(height: 12),
                Semantics(
                  label: 'Justificativa do abate em carência',
                  child: TextField(
                    key: const Key('campo_justificativa_carencia'),
                    controller: controller,
                    maxLines: 3,
                    maxLength: 2000,
                    onChanged: (_) => setLocal(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Justificativa',
                      helperText: 'Mínimo de 10 caracteres',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('botao_confirmar_carencia'),
              onPressed: controller.text.trim().length >= 10
                  ? () => Navigator.of(ctx).pop(controller.text.trim())
                  : null,
              child: const Text('Finalizar mesmo assim'),
            ),
          ],
        ),
      ),
    );
  }

  /// Mostra os indicadores oficiais e oferece compartilhar o PDF (REQ-004).
  Future<void> _oferecerRelatorio(Map<String, dynamic>? fechamento) async {
    if (!mounted) return;
    final f = fechamento != null ? FechamentoOficial.fromJson(fechamento) : null;
    final compartilhar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('dialogo_fechamento'),
        title: const Text('Lote finalizado'),
        content: f == null
            ? const Text('O relatório de fechamento está disponível.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Peso médio entregue: ${NumberUtils.formatWeight(f.pesoMedioEntregueG)}'),
                  Text('Viabilidade: ${NumberUtils.formatPercentage(f.viabilidadePct, decimals: 2)}'),
                  if (f.ca != null) Text('CA oficial: ${NumberUtils.formatDecimal(f.ca!, 3)}'),
                  if (f.iep != null)
                    Text('IEP: ${NumberUtils.formatDecimal(f.iep!, 1)}'
                        '${f.classificacaoIep != null ? ' (${f.classificacaoIep})' : ''}'),
                ],
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            key: const Key('botao_compartilhar_fechamento'),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.share),
            label: const Text('Compartilhar PDF'),
          ),
        ],
      ),
    );
    if (compartilhar != true || !mounted) return;
    try {
      final service = ref.read(relatorioArquivoServiceProvider);
      final pdf = await service.baixarFechamentoPdf(widget.loteId);
      await service.compartilhar(pdf, texto: 'Relatório de fechamento do lote');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível baixar o PDF. Tente em Relatórios.')),
      );
    }
  }

  /// Romaneios do lote (I2): aves e peso entregues já somados (D22).
  Map<String, dynamic>? _sugestaoRomaneio;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _preencherPeloRomaneio());
  }

  /// Quando há romaneio, a tela de fechamento já vem preenchida. Offline ou
  /// sem romaneio, o produtor digita como antes.
  Future<void> _preencherPeloRomaneio() async {
    try {
      final r = await ref.read(operacionalApiProvider).resumoRomaneios(widget.loteId);
      final totais = (r['totais'] as Map?)?.cast<String, dynamic>();
      if (totais == null || ((totais['romaneios'] as num?) ?? 0) == 0 || !mounted) return;
      final sug = (r['sugestao_fechamento'] as Map).cast<String, dynamic>();
      setState(() {
        _sugestaoRomaneio = totais;
        if (_avesController.text.isEmpty) {
          _avesController.text = '${(sug['aves_entregues'] as num).toInt()}';
        }
        if (_pesoTotalController.text.isEmpty) {
          _pesoTotalController.text = NumberUtils.formatGroupedInput((sug['peso_entregue_g'] as num) / 1000, maxDecimals: 2);
        }
      });
    } catch (_) {
      // Sem rede ou sem permissão: segue com a digitação manual.
    }
  }

  @override
  void dispose() {
    _avesController.dispose();
    _pesoTotalController.dispose();
    _sobraRacaoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(loteDetailProvider(widget.loteId));
    final theme = Theme.of(context);

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Aviso
          Card(
            color: AppColors.warningLight,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Ao finalizar o lote, nao sera possivel adicionar novos registros.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_sugestaoRomaneio != null) ...[
            const SizedBox(height: 12),
            Card(
              key: const Key('finalizar_romaneio_aviso'),
              color: AppColors.infoLight,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Preenchido pelos ${_sugestaoRomaneio!['romaneios']} romaneio(s) do lote: '
                  '${NumberUtils.formatInt((_sugestaoRomaneio!['aves_entregues'] as num?) ?? 0)} aves entregues. '
                  'Confira e ajuste se precisar.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),

          DatePickerField(
            label: 'Data da Finalizacao',
            value: _dataFinalizacao,
            required: true,
            maximumDate: DateTime.now(),
            onChange: (date) =>
                setState(() => _dataFinalizacao = date),
          ),
          const SizedBox(height: 16),

          FormFieldWidget(
            key: const Key('finalizar_aves'),
            label: 'Aves Entregues',
            placeholder: 'Quantidade de aves entregues ao abate',
            keyboardType: NumericInput.integerKeyboard,
            inputFormatters: NumericInput.integer(),
            controller: _avesController,
            required: true,
            validator: Validators.integer(),
          ),
          const SizedBox(height: 16),

          FormFieldWidget(
            key: const Key('finalizar_peso'),
            label: 'Peso Total Entregue',
            placeholder: 'Peso total em kg',
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.grouped(decimalDigits: 2),
            suffix: 'kg',
            controller: _pesoTotalController,
            required: true,
            validator: Validators.decimal(grouped: true),
          ),
          const SizedBox(height: 16),

          FormFieldWidget(
            label: 'Sobra de Racao',
            placeholder: 'Quantidade em kg (opcional)',
            keyboardType: NumericInput.decimalKeyboard,
            inputFormatters: NumericInput.decimal(decimalDigits: 2),
            suffix: 'kg',
            controller: _sobraRacaoController,
            validator: Validators.decimal(required: false, allowZero: true),
          ),
          const SizedBox(height: 8),
          Semantics(
            label: 'Transferir a sobra de ração para o próximo lote do galpão',
            child: SwitchListTile(
              key: const Key('switch_transferir_sobra'),
              contentPadding: EdgeInsets.zero,
              value: _transferirSobra,
              onChanged: (v) => setState(() => _transferirSobra = v),
              title: const Text('Transferir sobra para o próximo lote'),
              subtitle: const Text(
                  'Lançada como "remanescente" no próximo lote do mesmo galpão.'),
            ),
          ),
          const SizedBox(height: 16),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed:
                  state.isFinalizando ? null : _showConfirmDialog,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
              ),
              icon: state.isFinalizando
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: Text(
                state.isFinalizando ? 'Finalizando...' : 'Finalizar Lote',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
