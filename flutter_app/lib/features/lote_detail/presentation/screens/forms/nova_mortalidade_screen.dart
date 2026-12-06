import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/utils/whatsapp_utils.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/config/presentation/providers/whatsapp_config_provider.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';
import 'package:egranja_flutter/features/sanidade/presentation/providers/sanidade_p2e_provider.dart';
import '../../providers/lote_detail_provider.dart';
import '../../providers/mortalidade_provider.dart';
import '../../widgets/lote_contexto_header.dart';
import '../../widgets/registro_form_layout.dart';

/// Valida a quantidade de baixas: inteiro > 0 e, quando as aves vivas do lote
/// são conhecidas, não maior que elas (o servidor recusaria no envio).
String? validarBaixas(String? valor, int? avesVivas) {
  final base = Validators.integer()(valor);
  if (base != null) return base;
  final q = NumberUtils.parseInt(valor!)!;
  if (avesVivas != null && q > avesVivas) {
    return 'Baixas (${NumberUtils.formatInt(q)}) maiores que as aves vivas (${NumberUtils.formatInt(avesVivas)})';
  }
  return null;
}

/// Registro de mortalidade (mortes e eliminações) do dia.
class NovaMortalidadeScreen extends ConsumerStatefulWidget {
  const NovaMortalidadeScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<NovaMortalidadeScreen> createState() => _NovaMortalidadeScreenState();
}

class _NovaMortalidadeScreenState extends ConsumerState<NovaMortalidadeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantidadeController = TextEditingController();
  final _observacaoController = TextEditingController();
  DateTime _data = DateTime.now();
  String? _causa;
  String? _erroCausa;

  @override
  void initState() {
    super.initState();
    // As aves vivas vêm dos indicadores do lote (cache de 5 min).
    Future.microtask(() => ref.read(loteDetailProvider(widget.loteId).notifier).fetchIndicadores());
  }

  /// Lista única de causas (D25 / DOM-006) vinda do backend
  /// (GET /causas-mortalidade, P2-E). Eliminação (refugo/descarte) aparece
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

  int? get _avesVivas {
    final d = ref.read(loteDetailProvider(widget.loteId));
    return d.indicadores?.avesVivas ?? d.lote?.avesVivas;
  }

  Future<void> _submit() async {
    final valido = _formKey.currentState!.validate();
    if (_causa == null) {
      setState(() => _erroCausa = 'Selecione a causa da mortalidade.');
    }
    if (!valido || _causa == null) return;

    final quantidade = NumberUtils.parseInt(_quantidadeController.text)!;
    final observacao = _observacaoController.text.trim().isNotEmpty ? _observacaoController.text.trim() : null;
    final success = await ref.read(mortalidadeProvider(widget.loteId).notifier).criar(
          data: dataIso(_data),
          quantidade: quantidade,
          causa: _causa!,
          observacao: observacao,
        );

    if (!mounted) return;
    if (!success) {
      mostrarErroRegistro(context,
          ref.read(mortalidadeProvider(widget.loteId)).errorMessage ?? 'Não foi possível salvar a mortalidade.',
          tentarDeNovo: _submit);
      return;
    }

    ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
    mostrarSucessoRegistro(
        context, ref.read(mortalidadeProvider(widget.loteId)).successMessage ?? 'Mortalidade registrada.');

    // Oferecer o resumo pelo WhatsApp (se configurado).
    final whatsappPhone = ref.read(whatsappConfigProvider).phone;
    if (whatsappPhone.isNotEmpty && mounted) {
      final lote = loteParaContexto(ref, widget.loteId);
      final galpaoNome = (lote?.galpaoNome ?? '').isEmpty ? 'Galpão' : lote!.galpaoNome!;
      final shouldShare = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Enviar pelo WhatsApp?'),
          content: const Text('Quer mandar o registro de mortalidade para o integrador?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Agora não'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.chat, size: 18),
              label: const Text('Enviar'),
            ),
          ],
        ),
      );

      if (shouldShare == true && mounted) {
        final sent = await WhatsAppUtils.compartilhar(
          phone: whatsappPhone,
          message: WhatsAppUtils.formatarMortalidade(
            galpaoNome: galpaoNome,
            data: dataBr(_data),
            quantidade: quantidade,
            causa: _nomeCausa(_causa!),
            observacao: observacao,
          ),
        );
        if (!sent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Não foi possível abrir o WhatsApp.'),
              backgroundColor: GranjexCores.ambarQueimado,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }

    if (mounted) context.pop();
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
    final detalhe = ref.watch(loteDetailProvider(widget.loteId));
    final vivas = detalhe.indicadores?.avesVivas ?? detalhe.lote?.avesVivas;
    final theme = Theme.of(context);

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _data,
      campos: [
        DatePickerField(
          key: const Key('mortalidade_data'),
          label: 'Data',
          value: _data,
          required: true,
          maximumDate: DateTime.now(),
          onChange: (date) => setState(() => _data = date),
        ),
        kEspacoCampos,
        FormFieldWidget(
          key: const Key('mortalidade_quantidade'),
          label: 'Quantidade de aves mortas',
          placeholder: 'Ex.: 7',
          helperText: vivas == null ? null : 'Aves vivas no lote: ${NumberUtils.formatInt(vivas)}',
          keyboardType: NumericInput.integerKeyboard,
          inputFormatters: NumericInput.integer(),
          controller: _quantidadeController,
          required: true,
          validator: (v) => validarBaixas(v, _avesVivas),
        ),
        kEspacoCampos,
        ref.watch(causasMortalidadeProvider).when(
              data: (causas) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownField(
                    key: const Key('mortalidade_causa'),
                    label: 'Causa',
                    value: _causa,
                    options: _opcoesCausas(causas),
                    required: true,
                    placeholder: 'Selecione a causa',
                    onSelect: (option) => setState(() {
                      _causa = option.value;
                      _erroCausa = null;
                    }),
                  ),
                  if (_erroCausa != null)
                    Padding(
                      padding: const EdgeInsets.only(top: GranjexEspaco.xs, left: GranjexEspaco.md),
                      child: Text(_erroCausa!,
                          key: const Key('mortalidade_causa_erro'),
                          style: theme.textTheme.bodySmall?.copyWith(color: GranjexCores.erro)),
                    ),
                ],
              ),
              loading: () => const LinearProgressIndicator(),
              error: (_, _) => OutlinedButton.icon(
                key: const Key('recarregar_causas'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => ref.invalidate(causasMortalidadeProvider),
                icon: const Icon(Icons.refresh),
                label: const Text('Não foi possível carregar as causas. Tentar de novo'),
              ),
            ),
        kEspacoCampos,
        FormFieldWidget(
          key: const Key('mortalidade_observacao'),
          label: 'Observação (opcional)',
          placeholder: 'Ex.: aves encontradas perto do bebedouro 3',
          controller: _observacaoController,
          multiline: true,
          numberOfLines: 3,
        ),
      ],
      botao: BotaoSalvarRegistro(
        key: const Key('mortalidade_salvar'),
        rotulo: 'Salvar mortalidade',
        salvando: state.isSaving,
        onPressed: _submit,
      ),
    );
  }
}
