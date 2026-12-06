import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/utils/whatsapp_utils.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/features/config/presentation/providers/whatsapp_config_provider.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';
import '../../providers/mortalidade_provider.dart';
import '../../providers/lote_detail_provider.dart';

/// Valida a quantidade de baixas: inteiro > 0 e, quando as aves vivas do lote
/// sao conhecidas, nao maior que elas (o servidor recusaria no envio).
String? validarBaixas(String? valor, int? avesVivas) {
  final base = Validators.integer()(valor);
  if (base != null) return base;
  final q = NumberUtils.parseInt(valor!)!;
  if (avesVivas != null && q > avesVivas) {
    return 'Baixas (${NumberUtils.formatInt(q)}) maiores que as aves vivas (${NumberUtils.formatInt(avesVivas)})';
  }
  return null;
}

/// Tela de registro de nova mortalidade.
class NovaMortalidadeScreen extends ConsumerStatefulWidget {
  const NovaMortalidadeScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovaMortalidadeScreen> createState() =>
      _NovaMortalidadeScreenState();
}

class _NovaMortalidadeScreenState
    extends ConsumerState<NovaMortalidadeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantidadeController = TextEditingController();
  final _observacaoController = TextEditingController();
  DateTime _data = DateTime.now();
  String? _causa;

  @override
  void initState() {
    super.initState();
    // as aves vivas vem dos indicadores do lote (cache de 5 min)
    Future.microtask(() => ref.read(loteDetailProvider(widget.loteId).notifier).fetchIndicadores());
  }

  /// Lista unica de causas (D25 / DOM-006) vinda do backend
  /// (GET /causas-mortalidade, P2-E). Eliminacao (refugo/descarte) aparece
  /// marcada e entra na mortalidade total.
  List<DropdownOption> _opcoesCausas(List<CausaMortalidade> causas) => [
        for (final c in causas)
          DropdownOption(
            value: c.codigo,
            label: c.eliminacao ? '${c.nome} (eliminação)' : c.nome,
          ),
      ];

  String _nomeCausa(String codigo) {
    final causas = ref.read(causasMortalidadeProvider).valueOrNull ?? const [];
    for (final c in causas) {
      if (c.codigo == codigo) return c.nome;
    }
    return codigo;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_causa == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecione a causa da mortalidade.')),
      );
      return;
    }

    final dataFormatted =
        '${_data.year}-${_data.month.toString().padLeft(2, '0')}-${_data.day.toString().padLeft(2, '0')}';

    final success = await ref
        .read(mortalidadeProvider(widget.loteId).notifier)
        .criar(
          data: dataFormatted,
          quantidade: NumberUtils.parseInt(_quantidadeController.text)!,
          causa: _causa!,
          observacao: _observacaoController.text.isNotEmpty
              ? _observacaoController.text
              : null,
        );

    if (success && mounted) {
      ref
          .read(loteDetailProvider(widget.loteId).notifier)
          .invalidateCache();

      final message =
          ref.read(mortalidadeProvider(widget.loteId)).successMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: AppColors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(message ?? 'Mortalidade registrada com sucesso!'),
              ),
            ],
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );

      // Oferecer compartilhamento via WhatsApp
      final whatsappPhone = ref.read(whatsappConfigProvider).phone;
      if (whatsappPhone.isNotEmpty && mounted) {
        final loteDetail = ref.read(loteDetailProvider(widget.loteId));
        final galpaoNome = loteDetail.lote?.galpaoNome ?? 'Galpao';
        final dia = _data.day.toString().padLeft(2, '0');
        final mes = _data.month.toString().padLeft(2, '0');
        final ano = _data.year;
        final dataDisplay = '$dia/$mes/$ano';
        final quantidade = NumberUtils.parseInt(_quantidadeController.text) ?? 0;

        final shouldShare = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Compartilhar via WhatsApp?'),
            content: const Text(
              'Deseja enviar o registro de mortalidade para o integrador via WhatsApp?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Nao'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.chat, size: 18),
                label: const Text('Compartilhar'),
              ),
            ],
          ),
        );

        if (shouldShare == true && mounted) {
          final whatsappMessage = WhatsAppUtils.formatarMortalidade(
            galpaoNome: galpaoNome,
            data: dataDisplay,
            quantidade: quantidade,
            causa: _nomeCausa(_causa!),
            observacao: _observacaoController.text.isNotEmpty
                ? _observacaoController.text
                : null,
          );

          final sent = await WhatsAppUtils.compartilhar(
            phone: whatsappPhone,
            message: whatsappMessage,
          );

          if (!sent && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Nao foi possivel abrir o WhatsApp.'),
                backgroundColor: AppColors.warning,
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      }

      if (mounted) context.pop();
    } else if (mounted) {
      final error =
          ref.read(mortalidadeProvider(widget.loteId)).errorMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline, color: AppColors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(error ?? 'Erro ao salvar mortalidade.'),
              ),
            ],
          ),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Tentar novamente',
            textColor: AppColors.white,
            onPressed: _submit,
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _quantidadeController.dispose();
    _observacaoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(mortalidadeProvider(widget.loteId));

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DatePickerField(
            key: const Key('mortalidade_data'),
            label: 'Data',
            value: _data,
            required: true,
            maximumDate: DateTime.now(),
            onChange: (date) => setState(() => _data = date),
          ),
          const SizedBox(height: 16),

          FormFieldWidget(
            key: const Key('mortalidade_quantidade'),
            label: 'Quantidade',
            placeholder: 'Numero de aves mortas',
            keyboardType: NumericInput.integerKeyboard,
            inputFormatters: NumericInput.integer(),
            controller: _quantidadeController,
            required: true,
            validator: (v) {
              final d = ref.read(loteDetailProvider(widget.loteId));
              return validarBaixas(v, d.indicadores?.avesVivas ?? d.lote?.avesVivas);
            },
          ),
          const SizedBox(height: 16),

          ref.watch(causasMortalidadeProvider).when(
                data: (causas) => DropdownField(
                  key: const Key('mortalidade_causa'),
                  label: 'Causa',
                  value: _causa,
                  options: _opcoesCausas(causas),
                  required: true,
                  placeholder: 'Selecione a causa',
                  onSelect: (option) =>
                      setState(() => _causa = option.value),
                ),
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => TextButton.icon(
                  key: const Key('recarregar_causas'),
                  onPressed: () => ref.invalidate(causasMortalidadeProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Não foi possível carregar as causas. Tentar de novo'),
                ),
              ),
          const SizedBox(height: 16),

          FormFieldWidget(
            key: const Key('mortalidade_observacao'),
            label: 'Observacao',
            placeholder: 'Observacoes adicionais (opcional)',
            controller: _observacaoController,
            multiline: true,
            numberOfLines: 3,
          ),
          const SizedBox(height: 24),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              key: const Key('mortalidade_salvar'),
              onPressed: state.isSaving ? null : _submit,
              icon: state.isSaving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : const Icon(Icons.save),
              label: Text(
                state.isSaving ? 'Salvando...' : 'Salvar Mortalidade',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
