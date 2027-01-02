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
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/ajuda/presentation/dica_primeira_vez.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/racao.dart';
import 'package:egranja_flutter/features/operacional/domain/foto_anotacao.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/preencher_com_foto.dart';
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

/// Movimento de ração da ficha (D112): recebida da fábrica (com NF e tipo),
/// recebida de outro criador ou transferida a outro criador (com o nome do
/// parceiro) e sobra do lote anterior. Quilos com milhar pt-BR ("12.000").
class NovoRecebimentoScreen extends ConsumerStatefulWidget {
  const NovoRecebimentoScreen({super.key, required this.loteId, this.movimentoInicial});

  final String loteId;
  final String? movimentoInicial;

  @override
  ConsumerState<NovoRecebimentoScreen> createState() => _NovoRecebimentoScreenState();
}

class _NovoRecebimentoScreenState extends ConsumerState<NovoRecebimentoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _quantidadeController = TextEditingController();
  final _fornecedorController = TextEditingController();
  final _loteRacaoController = TextEditingController();
  final _nfController = TextEditingController();
  final _serieController = TextEditingController();
  final _parceiroController = TextEditingController();
  final _codigoParceiroController = TextEditingController();
  final _observacaoController = TextEditingController();
  DateTime _dataRecebimento = DateTime.now();
  String? _tipoRacao;
  String? _erroTipo;
  late String _movimento = widget.movimentoInicial ?? MovimentoRacao.recebimentoFabrica;

  /// "Mais detalhes" aberto (NF, origem, observação). Começa aberto quando
  /// a tela já chega com outro movimento escolhido.
  late bool _maisDetalhes = widget.movimentoInicial != null && widget.movimentoInicial != MovimentoRacao.recebimentoFabrica;

  // ── Preencher com foto (D144) ──
  LeituraDoFormulario? _leituraFoto;

  /// Campos preenchidos pela foto e os que a IA leu com dúvida.
  Set<String> _lidosFoto = const {};
  Set<String> _confiraFoto = const {};
  String? _outrosFoto;

  Future<void> _preencherComFoto() async {
    final l = await lerFotoParaFormulario(context, ref,
        loteId: widget.loteId, tipo: TipoDocumento.recebimento, dataIso: dataIso(_dataRecebimento));
    if (l == null || !mounted) return;
    final recs = l.leitura.recebimentos;
    if (recs.isEmpty) return;
    final dia = escolherDiaDaFoto([for (final r in recs) r.dataRecebimento], dataIso(_dataRecebimento));
    final r = recs.firstWhere((r) => dia != null && r.dataRecebimento.startsWith(dia), orElse: () => recs.first);
    final data = dataDaFoto(r.dataRecebimento);
    final tipoValido = _tiposRacao.any((o) => o.value == r.tipoRacaoNome);
    final lidos = <String>{
      'quantidade',
      if (tipoValido) 'tipo',
      if (data != null) 'data',
      if (r.numeroNota.isNotEmpty) 'nf',
      if (r.fornecedor.isNotEmpty) 'fornecedor',
      if (r.loteRacao.isNotEmpty) 'lote',
    };
    const campos = {
      'quantidade_kg': 'quantidade',
      'tipo_racao_nome': 'tipo',
      'data_recebimento': 'data',
      'numero_nota': 'nf',
      'fornecedor': 'fornecedor',
      'lote_racao': 'lote',
    };
    setState(() {
      _leituraFoto = l;
      _movimento = MovimentoRacao.recebimentoFabrica;
      _quantidadeController.text = NumberUtils.formatGroupedInput(r.quantidadeKg, maxDecimals: 2);
      if (tipoValido) {
        _tipoRacao = r.tipoRacaoNome;
        _erroTipo = null;
      }
      if (data != null) _dataRecebimento = data;
      if (r.numeroNota.isNotEmpty) _nfController.text = r.numeroNota;
      if (r.fornecedor.isNotEmpty) _fornecedorController.text = r.fornecedor;
      if (r.loteRacao.isNotEmpty) _loteRacaoController.text = r.loteRacao;
      if (lidos.length > 3 || r.numeroNota.isNotEmpty) _maisDetalhes = true;
      _lidosFoto = lidos;
      // Tipo não reconhecido: fica em branco e pede conferência.
      _confiraFoto = {
        for (final c in r.confira)
          if (campos[c] != null) campos[c]!,
        if (!tipoValido) 'tipo',
      };
      final outras = recs.length - 1;
      _outrosFoto = outras <= 0
          ? null
          : (outras == 1 ? 'A foto tem mais 1 nota.' : 'A foto tem mais $outras notas.');
    });
  }

  Widget _destaque(String campo, Widget child) => DestaqueFoto(
        campo: 'recebimento_$campo',
        ativo: _lidosFoto.contains(campo) || _confiraFoto.contains(campo),
        confira: _confiraFoto.contains(campo),
        child: child,
      );

  /// O que está valendo em "Mais detalhes", para conferir sem abrir.
  String _resumoDetalhes() {
    final partes = <String>[
      MovimentoRacao.rotulo(_movimento),
      if (_fabrica && _nfController.text.trim().isNotEmpty) 'NF ${_nfController.text.trim()}',
    ];
    return _fabrica && partes.length == 1 ? '${partes.first} · nota fiscal, fornecedor, observação' : partes.join(' · ');
  }

  static const _tiposRacao = kTiposRacaoOpcoes;

  bool get _fabrica => _movimento == MovimentoRacao.recebimentoFabrica;
  bool get _entreCriadores => MovimentoRacao.entreCriadores(_movimento);
  bool get _exigeTipo => MovimentoRacao.exigeTipo(_movimento);

  String get _rotuloData => switch (_movimento) {
        MovimentoRacao.transferidoCriador => 'Data da transferência',
        MovimentoRacao.sobraLoteAnterior => 'Data',
        _ => 'Data do recebimento',
      };

  String get _rotuloQuantidade => switch (_movimento) {
        MovimentoRacao.transferidoCriador => 'Quantidade transferida',
        MovimentoRacao.sobraLoteAnterior => 'Sobra do lote anterior',
        _ => 'Quantidade recebida',
      };

  Future<void> _submit() async {
    final valido = _formKey.currentState!.validate();
    setState(() => _erroTipo = _exigeTipo && _tipoRacao == null ? 'Selecione o tipo de ração.' : null);
    if (!valido || _erroTipo != null) return;

    String? opcional(TextEditingController c) => c.text.trim().isNotEmpty ? c.text.trim() : null;
    final success = await ref.read(racaoProvider(widget.loteId).notifier).criarRecebimento(
          dataRecebimento: dataIso(_dataRecebimento),
          quantidadeKg: NumberUtils.parseGrouped(_quantidadeController.text)!,
          movimento: _movimento,
          tipoRacao: _tipoRacao,
          fornecedor: _fabrica ? opcional(_fornecedorController) : null,
          loteRacao: _fabrica ? opcional(_loteRacaoController) : null,
          nfNumero: _fabrica ? opcional(_nfController) : null,
          nfSerie: _fabrica ? opcional(_serieController) : null,
          contraparteNome: _entreCriadores ? opcional(_parceiroController) : null,
          contraparteCodigo: _entreCriadores ? opcional(_codigoParceiroController) : null,
          observacao: opcional(_observacaoController),
        );

    if (!mounted) return;
    if (success) {
      ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
      mostrarSucessoRegistro(
          context, ref.read(racaoProvider(widget.loteId)).successMessage ?? 'Movimento de ração registrado.');
      context.pop();
    } else {
      mostrarErroRegistro(context,
          ref.read(racaoProvider(widget.loteId)).errorMessage ?? 'Não foi possível salvar o movimento de ração.',
          tentarDeNovo: _submit);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _quantidadeController,
      _fornecedorController,
      _loteRacaoController,
      _nfController,
      _serieController,
      _parceiroController,
      _codigoParceiroController,
      _observacaoController,
    ]) {
      c.dispose();
    }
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
    final theme = Theme.of(context);

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _dataRecebimento,
      campos: [
        const DicaPrimeiraVez(
          marca: MarcaPrimeiroUso.dicaRacao,
          texto: 'Digite os quilos da nota, escolha o tipo e toque em Salvar recebimento.',
        ),
        BotaoPreencherComFoto(onPressed: _preencherComFoto),
        if (_leituraFoto != null) ...[
          AvisoFotoPreenchida(
            lido: 'Nota de ração lida.',
            duvidas: _confiraFoto.length,
            outros: _outrosFoto,
            onVerTodos: () => abrirFotoCompleta(context, widget.loteId, _leituraFoto!),
            onFechar: () => setState(() => _leituraFoto = null),
          ),
          kEspacoCampos,
        ],
        // O do dia a dia primeiro: quanto chegou e de que fase. Nota fiscal,
        // origem e observação ficam em "Mais detalhes".
        _destaque('quantidade', FormFieldWidget(
          key: const Key('recebimento_quantidade'),
          label: _rotuloQuantidade,
          placeholder: 'Ex.: 12.000',
          helperText: _fabrica ? 'Peso da nota fiscal, em quilos.' : 'Peso em quilos.',
          keyboardType: NumericInput.decimalKeyboard,
          inputFormatters: NumericInput.grouped(decimalDigits: 2),
          suffix: 'kg',
          controller: _quantidadeController,
          required: true,
          autofocus: true,
          style: theme.textTheme.headlineSmall,
          validator: Validators.decimal(grouped: true, unit: 'kg'),
        )),
        kEspacoCampos,
        _destaque('tipo', DropdownField(
          key: const Key('recebimento_tipo_racao'),
          label: _exigeTipo ? 'Tipo de ração' : 'Tipo de ração (opcional)',
          value: _tipoRacao,
          options: _tiposRacao,
          required: _exigeTipo,
          placeholder: 'Selecione a fase da ração',
          onSelect: (option) => setState(() {
            _tipoRacao = option.value;
            _erroTipo = null;
          }),
        )),
        _erro(_erroTipo, 'recebimento_tipo_erro'),
        kEspacoCampos,
        _destaque('data', DatePickerField(
          key: const Key('recebimento_data'),
          label: _rotuloData,
          value: _dataRecebimento,
          required: true,
          maximumDate: DateTime.now(),
          onChange: (date) => setState(() => _dataRecebimento = date),
        )),
        kEspacoCampos,
        SecaoRecolhivel(
          chave: 'recebimento_mais_detalhes',
          titulo: 'Mais detalhes',
          resumo: _resumoDetalhes(),
          // Entre criadores o nome do parceiro é obrigatório: fica aberto.
          aberta: _maisDetalhes || _entreCriadores,
          onAlternar: () => setState(() => _maisDetalhes = !(_maisDetalhes || _entreCriadores)),
          filhos: [
            Text('De onde veio a ração', style: theme.textTheme.titleSmall),
            const SizedBox(height: GranjexEspaco.sm),
            Wrap(
              spacing: GranjexEspaco.sm,
              runSpacing: GranjexEspaco.sm,
              children: [
                for (final m in MovimentoRacao.formulario)
                  ChoiceChip(
                    key: Key('movimento_$m'),
                    label: Text(MovimentoRacao.rotulo(m)),
                    selected: _movimento == m,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => setState(() {
                      _movimento = m;
                      _erroTipo = null;
                    }),
                  ),
              ],
            ),
            if (_fabrica) ...[
              kEspacoCampos,
              // Nº e série lado a lado só com folga (fonte grande empilha).
              LayoutBuilder(builder: (context, c) {
                final nf = _destaque('nf', FormFieldWidget(
                  key: const Key('recebimento_nf_numero'),
                  label: 'Nº da nota fiscal',
                  placeholder: 'Ex.: 004512',
                  keyboardType: TextInputType.number,
                  controller: _nfController,
                ));
                final serie = FormFieldWidget(
                  key: const Key('recebimento_nf_serie'),
                  label: 'Série',
                  placeholder: 'Ex.: 1',
                  controller: _serieController,
                );
                if (c.maxWidth < 320 * MediaQuery.textScalerOf(context).scale(1)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [nf, kEspacoCampos, serie],
                  );
                }
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 2, child: nf),
                  const SizedBox(width: GranjexEspaco.md),
                  Expanded(child: serie),
                ]);
              }),
              kEspacoCampos,
              _destaque('fornecedor', FormFieldWidget(
                key: const Key('recebimento_fornecedor'),
                label: 'Fornecedor (opcional)',
                placeholder: 'Ex.: fábrica da integradora',
                controller: _fornecedorController,
              )),
              kEspacoCampos,
              _destaque('lote', FormFieldWidget(
                key: const Key('recebimento_lote_racao'),
                label: 'Lote da ração (opcional)',
                placeholder: 'Número impresso no saco ou na nota',
                controller: _loteRacaoController,
              )),
            ],
            if (_entreCriadores) ...[
              kEspacoCampos,
              FormFieldWidget(
                key: const Key('recebimento_parceiro'),
                label: _movimento == MovimentoRacao.recebidoCriador ? 'Recebida de (criador)' : 'Transferida para (criador)',
                placeholder: 'Nome do parceiro',
                controller: _parceiroController,
                required: true,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o nome do parceiro.' : null,
              ),
              kEspacoCampos,
              FormFieldWidget(
                key: const Key('recebimento_parceiro_codigo'),
                label: 'Código do parceiro (opcional)',
                placeholder: 'Código na integradora',
                controller: _codigoParceiroController,
              ),
            ],
            kEspacoCampos,
            FormFieldWidget(
              key: const Key('recebimento_observacao'),
              label: 'Observação (opcional)',
              controller: _observacaoController,
              multiline: true,
              numberOfLines: 2,
            ),
          ],
        ),
      ],
      botao: BotaoSalvarRegistro(
        key: const Key('recebimento_salvar'),
        rotulo: _fabrica ? 'Salvar recebimento' : 'Salvar movimento',
        salvando: state.isSaving,
        onPressed: _submit,
      ),
    );
  }
}
