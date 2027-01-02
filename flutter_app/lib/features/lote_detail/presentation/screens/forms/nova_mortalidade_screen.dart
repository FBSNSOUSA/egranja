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
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/ajuda/presentation/dica_primeira_vez.dart';
import 'package:egranja_flutter/features/config/presentation/providers/whatsapp_config_provider.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/mortalidade.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_mortalidade.dart';
import 'package:egranja_flutter/features/operacional/domain/foto_anotacao.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/preencher_com_foto.dart';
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

/// Registro de mortalidade do dia (D114): abre no lançamento rápido, com os
/// quatro contadores da ficha (natural, problema locomotor, refugo/caquético
/// e eliminado – outros); o modo detalhado registra uma causa com tipo de
/// baixa e observação.
class NovaMortalidadeScreen extends ConsumerStatefulWidget {
  const NovaMortalidadeScreen({super.key, required this.loteId, this.detalhado = false});

  final String loteId;

  /// Abre direto no formulário detalhado.
  final bool detalhado;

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
  String _tipoBaixa = 'natural';
  late bool _rapido = !widget.detalhado;
  Map<String, ContadorBaixa> _contadores = {for (final g in GrupoFicha.ordem) g: ContadorBaixa(grupo: g)};

  /// Dia cujos contadores já foram lidos dos registros (para reabrir e editar).
  String? _diaCarregado;

  // ── Preencher com foto (D144) ──
  LeituraDoFormulario? _leituraFoto;

  /// Contadores preenchidos pela foto e os que a IA leu com dúvida.
  Set<String> _lidosFoto = const {};
  Set<String> _confiraFoto = const {};
  String _resumoFoto = '';
  String? _outrosFoto;

  Future<void> _preencherComFoto() async {
    final l = await lerFotoParaFormulario(context, ref,
        loteId: widget.loteId, tipo: TipoDocumento.mortalidade, dataIso: dataIso(_data));
    if (l == null || !mounted) return;
    final linhas = l.leitura.mortalidades;
    if (linhas.isEmpty) return;
    final dia = escolherDiaDaFoto([for (final m in linhas) m.data], dataIso(_data));
    final doDia = [for (final m in linhas) if (dia == null || m.data.startsWith(dia)) m];
    final causas = ref.read(causasMortalidadeProvider).valueOrNull ?? const <CausaMortalidade>[];
    final contadores = {for (final g in GrupoFicha.ordem) g: ContadorBaixa(grupo: g)};
    final causasLidas = <String, Set<String>>{};
    final lidos = <String>{};
    final confira = <String>{};
    for (final m in doDia) {
      final g = GrupoFicha.ordem.contains(m.grupo)
          ? m.grupo!
          : (m.tipoBaixa == 'eliminado' ? GrupoFicha.outros : GrupoFicha.natural);
      contadores[g] = contadores[g]!.copyWith(quantidade: contadores[g]!.quantidade + m.quantidade);
      causasLidas.putIfAbsent(g, () => {}).add(m.causa);
      lidos.add(g);
      if (m.confira.isNotEmpty) confira.add(g);
      if (m.confira.contains('data')) confira.add('data');
    }
    // Causa detalhada só quando o papel traz uma só, da lista do contador.
    for (final e in causasLidas.entries) {
      final c = e.value.length == 1 ? e.value.first : null;
      if (c != null && c != GrupoFicha.causaPadrao(e.key) && _causasDoGrupo(e.key, causas).any((x) => x.codigo == c)) {
        contadores[e.key] = contadores[e.key]!.copyWith(causa: c);
      }
    }
    final data = dia == null ? null : dataDaFoto(dia);
    final outrosDias = {for (final m in linhas) if (m.data.length >= 10 && m.data.substring(0, 10) != dia) m.data.substring(0, 10)};
    setState(() {
      _leituraFoto = l;
      _rapido = true;
      if (data != null) {
        _data = data;
        lidos.add('data');
      }
      _contadores = contadores;
      // Os contadores da foto valem para o dia (não relê os já gravados).
      _diaCarregado = dataIso(_data);
      _lidosFoto = lidos;
      _confiraFoto = confira;
      final total = contadores.values.fold<int>(0, (s, c) => s + c.quantidade);
      _resumoFoto = '${NumberUtils.formatInt(total)} '
          '${NumberUtils.pluralizar(total, 'ave lida', 'aves lidas')} · ${_diaCurto(_data)}';
      final n = outrosDias.length;
      _outrosFoto = n == 0 ? null : (n == 1 ? 'A foto tem mais 1 dia.' : 'A foto tem mais $n dias.');
    });
  }

  Widget _destaque(String campo, Widget child) => DestaqueFoto(
        campo: 'mortalidade_$campo',
        ativo: _lidosFoto.contains(campo) || _confiraFoto.contains(campo),
        confira: _confiraFoto.contains(campo),
        child: child,
      );

  @override
  void initState() {
    super.initState();
    // As aves vivas vêm dos indicadores do lote (cache de 5 min).
    Future.microtask(() {
      ref.read(loteDetailProvider(widget.loteId).notifier).fetchIndicadores();
      ref.read(mortalidadeProvider(widget.loteId).notifier).fetch();
    });
  }

  /// Lista única de causas (D25 / DOM-006) vinda do backend
  /// (GET /causas-mortalidade, P2-E), filtrada pelo tipo de baixa (D110).
  List<DropdownOption> _opcoesCausas(List<CausaMortalidade> causas) => [
        for (final c in causas)
          if (c.aceita(_tipoBaixa)) DropdownOption(value: c.codigo, label: c.nome),
      ];

  /// Causas do contador [grupo] no lançamento rápido.
  List<CausaMortalidade> _causasDoGrupo(String grupo, List<CausaMortalidade> causas) => [
        for (final c in causas)
          if (grupo == GrupoFicha.natural ? c.aceita('natural') : (c.aceita('eliminado') && c.grupoFicha == grupo)) c,
      ];

  /// Lê os contadores já lançados no dia (relançar edita, D114).
  void _carregarDia(List<Mortalidade> registros) {
    final dia = dataIso(_data);
    if (_diaCarregado == dia) return;
    _diaCarregado = dia;
    _contadores = contadoresDoDia(registros, dia, causas: ref.read(causasMortalidadeProvider).valueOrNull);
  }

  int get _totalRapido => _contadores.values.fold(0, (s, c) => s + c.quantidade);

  /// Aves vivas descontando o que este dia já tinha no lançamento rápido.
  int? get _vivasParaRapido {
    final vivas = _avesVivas;
    if (vivas == null) return null;
    final ja = contadoresDoDia(ref.read(mortalidadeProvider(widget.loteId)).mortalidades, dataIso(_data))
        .values
        .fold<int>(0, (s, c) => s + c.quantidade);
    return vivas + ja;
  }

  Future<void> _submitRapido() async {
    final vivas = _vivasParaRapido;
    if (vivas != null && _totalRapido > vivas) {
      mostrarErroRegistro(context,
          'Baixas (${NumberUtils.formatInt(_totalRapido)}) maiores que as aves vivas (${NumberUtils.formatInt(vivas)})');
      return;
    }
    final notifier = ref.read(mortalidadeProvider(widget.loteId).notifier);
    final ok = await notifier.salvarLancamentoRapido(
      data: dataIso(_data),
      contadores: _contadores,
      causas: ref.read(causasMortalidadeProvider).valueOrNull,
    );
    if (!mounted) return;
    final st = ref.read(mortalidadeProvider(widget.loteId));
    if (!ok) {
      mostrarErroRegistro(context, st.errorMessage ?? 'Não foi possível salvar o lançamento.', tentarDeNovo: _submitRapido);
      return;
    }
    ref.read(loteDetailProvider(widget.loteId).notifier).invalidateCache();
    mostrarSucessoRegistro(context, st.successMessage ?? 'Lançamento do dia salvo.');
    context.pop();
  }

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
          tipoBaixa: _tipoBaixa,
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
    if (_rapido && state.pagination != null) _carregarDia(state.mortalidades);

    return RegistroFormLayout(
      formKey: _formKey,
      loteId: widget.loteId,
      data: _data,
      campos: [
        const DicaPrimeiraVez(
          marca: MarcaPrimeiroUso.dicaMortalidade,
          texto: 'Toque no + uma vez para cada ave morta de hoje. Depois, no botão verde embaixo.',
        ),
        BotaoPreencherComFoto(onPressed: _preencherComFoto),
        if (_leituraFoto != null) ...[
          AvisoFotoPreenchida(
            lido: _resumoFoto,
            duvidas: _confiraFoto.length,
            outros: _outrosFoto,
            onVerTodos: () => abrirFotoCompleta(context, widget.loteId, _leituraFoto!),
            onFechar: () => setState(() => _leituraFoto = null),
          ),
          const SizedBox(height: GranjexEspaco.sm),
        ],
        // Rápido: os 4 contadores logo no topo; data (hoje) e o modo
        // detalhado, abaixo.
        if (_rapido) ..._camposRapido(theme, vivas) else ..._camposDetalhado(theme, vivas),
        kEspacoCampos,
        _destaque('data', DatePickerField(
          key: const Key('mortalidade_data'),
          label: 'Data',
          value: _data,
          required: true,
          maximumDate: DateTime.now(),
          onChange: (date) => setState(() {
            _data = date;
            // Com a foto, os contadores lidos seguem para a data escolhida.
            _diaCarregado = _leituraFoto != null ? dataIso(date) : null;
          }),
        )),
        const SizedBox(height: GranjexEspaco.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('mortalidade_modo'),
            onPressed: () => setState(() {
              _rapido = !_rapido;
              _diaCarregado = null;
            }),
            icon: Icon(_rapido ? Icons.edit_note : Icons.exposure_plus_1),
            label: Text(_rapido ? 'Registrar com causa e observação' : 'Voltar aos contadores do dia'),
          ),
        ),
      ],
      botao: _rapido
          ? BotaoSalvarRegistro(
              key: const Key('mortalidade_rapido_salvar'),
              rotulo: _totalRapido == 0 ? 'Salvar dia sem baixas' : 'Salvar lançamento do dia',
              salvando: state.isSaving,
              onPressed: _submitRapido,
            )
          : BotaoSalvarRegistro(
              key: const Key('mortalidade_salvar'),
              rotulo: 'Salvar mortalidade',
              salvando: state.isSaving,
              onPressed: _submit,
            ),
    );
  }

  List<Widget> _camposDetalhado(ThemeData theme, int? vivas) {
    return [
        SegmentedButton<String>(
          key: const Key('mortalidade_tipo_baixa'),
          segments: const [
            ButtonSegment(value: 'natural', label: Text('Morte natural')),
            ButtonSegment(value: 'eliminado', label: Text('Eliminação')),
          ],
          selected: {_tipoBaixa},
          onSelectionChanged: (s) => setState(() {
            _tipoBaixa = s.first;
            final causas = ref.read(causasMortalidadeProvider).valueOrNull ?? const <CausaMortalidade>[];
            if (_causa != null && !causas.any((c) => c.codigo == _causa && c.aceita(_tipoBaixa))) _causa = null;
          }),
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
    ];
  }

  List<Widget> _camposRapido(ThemeData theme, int? vivas) {
    final causas = ref.watch(causasMortalidadeProvider).valueOrNull ?? const <CausaMortalidade>[];
    return [
      Text(
        // Fonte grande: texto curto, para os 4 contadores e a data caberem.
        _fonteGrande(context) ? 'Toque em + para cada ave.' : 'Toque em + para cada ave morta ou eliminada hoje.',
        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      for (final g in GrupoFicha.ordem) ...[
        _destaque(g, ContadorBaixaCard(
          key: Key('contador_$g'),
          contador: _contadores[g]!,
          causas: g == GrupoFicha.locomotor ? const [] : _causasDoGrupo(g, causas),
          onChanged: (c) => setState(() => _contadores = {..._contadores, g: c}),
        )),
        const SizedBox(height: GranjexEspaco.sm),
      ],
      const SizedBox(height: GranjexEspaco.sm),
      Text(
        'Total do dia: ${NumberUtils.formatInt(_totalRapido)} '
        '${NumberUtils.pluralizar(_totalRapido, 'ave', 'aves')}',
        key: const Key('mortalidade_rapido_total'),
        style: theme.textTheme.titleMedium,
      ),
      if (vivas != null)
        Text(
          'Aves vivas no lote: ${NumberUtils.formatInt(vivas)}',
          style: theme.textTheme.bodySmall,
        ),
    ];
  }
}

/// "hoje", "ontem" ou dd/mm (aviso curto da foto, D144).
String _diaCurto(DateTime d) {
  final hoje = DateTime.now();
  final dia = DateTime(d.year, d.month, d.day);
  final diff = DateTime(hoje.year, hoje.month, hoje.day).difference(dia).inDays;
  if (diff == 0) return 'hoje';
  if (diff == 1) return 'ontem';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
}

/// Fonte do sistema acima de 1,25: a tela de mortalidade compacta os textos.
bool _fonteGrande(BuildContext context) => MediaQuery.textScalerOf(context).scale(100) > 125;

/// Contador de um tipo de baixa da ficha: − e + com toque de 48 dp e causa
/// detalhada opcional.
class ContadorBaixaCard extends StatelessWidget {
  const ContadorBaixaCard({super.key, required this.contador, required this.causas, required this.onChanged});

  final ContadorBaixa contador;
  final List<CausaMortalidade> causas;
  final ValueChanged<ContadorBaixa> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final g = contador.grupo;
    final q = contador.quantidade;
    final nome = GrupoFicha.rotuloCurto(g);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md, vertical: GranjexEspaco.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nome, style: theme.textTheme.titleSmall),
                      // Com fonte grande o nome já quebra em 2 linhas: o
                      // subtítulo sai para a lista caber sem rolar.
                      if (!_fonteGrande(context))
                        Text(g == GrupoFicha.natural ? 'Morte natural' : 'Eliminação',
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                IconButton.outlined(
                  key: Key('contador_${g}_menos'),
                  tooltip: 'Tirar uma ave de $nome',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: q == 0 ? null : () => onChanged(contador.copyWith(quantidade: q - 1)),
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 56,
                  // Fonte grande ou 3 dígitos: o número encolhe, não vaza.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('$q',
                        key: Key('contador_${g}_valor'),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ),
                IconButton.filled(
                  key: Key('contador_${g}_mais'),
                  tooltip: 'Somar uma ave em $nome',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  onPressed: () => onChanged(contador.copyWith(quantidade: q + 1)),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (q > 0 && causas.length > 1) ...[
              const SizedBox(height: GranjexEspaco.sm),
              DropdownField(
                key: Key('contador_${g}_causa'),
                label: 'Causa (opcional)',
                value: contador.causaEfetiva,
                options: [for (final c in causas) DropdownOption(value: c.codigo, label: c.nome)],
                onSelect: (o) => onChanged(o.value == GrupoFicha.causaPadrao(g)
                    ? contador.copyWith(limparCausa: true)
                    : contador.copyWith(causa: o.value)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
