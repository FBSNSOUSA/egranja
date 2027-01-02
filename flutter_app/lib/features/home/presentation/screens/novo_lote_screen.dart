import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/utils/validators.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/features/home/data/models/novo_lote_payload.dart';
import 'package:egranja_flutter/features/home/domain/alojamento.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/operacional/presentation/widgets/vazio_dialog.dart';

/// Função que pergunta a justificativa do vazio sanitário (I1). Devolve
/// `false` (desistiu), uma `String` (justificativa) ou `null` (liberado).
typedef VerificarVazio = Future<Object?> Function(BuildContext context, WidgetRef ref, String galpaoId);

String _iso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String _dataHora(DateTime d) => DateFormat('dd/MM HH:mm').format(d);

/// Assistente "Alojamento" (D109): galpão e data → origens → recebimento →
/// vacinas do incubatório e GTA de entrada. Tudo é gravado no aparelho e
/// enviado pelo sync, então funciona sem sinal.
class NovoLoteScreen extends ConsumerStatefulWidget {
  const NovoLoteScreen({super.key, this.verificarVazio});

  /// Para testes: substitui a consulta do vazio sanitário.
  final VerificarVazio? verificarVazio;

  @override
  ConsumerState<NovoLoteScreen> createState() => _NovoLoteScreenState();
}

class _NovoLoteScreenState extends ConsumerState<NovoLoteScreen> {
  static const _titulos = ['Galpão e data', 'Origens dos pintos', 'Recebimento', 'Vacinas e GTA'];
  static const _linhagens = ['Cobb 500', 'Ross 308', 'Hubbard', 'Outra'];

  final _forms = List.generate(4, (_) => GlobalKey<FormState>());
  int _passo = 0;
  bool _salvando = false;

  // Passo 1
  String? _galpaoId;
  DateTime _aloj = DateTime.now();
  DateTime _abate = DateTime.now().add(const Duration(days: 42));
  final _codigo = TextEditingController();
  final _cama = TextEditingController();

  // Passo 2
  bool _comOrigens = false;
  final List<OrigemLote> _origens = [];
  final _quantidade = TextEditingController();
  String _tipo = 'Misto';
  String? _linhagem;

  // Passo 3
  bool _comRecebimento = false;
  DateTime? _carregamento;
  DateTime? _chegada;
  final _tempCarr = TextEditingController();
  final _tempCheg = TextEditingController();
  final _pessoas = TextEditingController();
  final _tempAviario = TextEditingController();
  final _pesoPinto = TextEditingController(text: '42');
  final _mortos = TextEditingController(text: '0');
  final _placa = TextEditingController();
  final _motorista = TextEditingController();
  final _obs = TextEditingController();
  String? _uniformidade;
  String? _aspecto;
  bool _racao = false, _campanulas = false, _agua = false;

  // Passo 4
  final List<Map<String, dynamic>> _vacinas = [];
  bool _comGta = false;
  final _gtaNumero = TextEditingController();
  DateTime _gtaEmissao = DateTime.now();
  DateTime? _gtaValidade;
  final _gtaProcedencia = TextEditingController();
  final _gtaEstabelecimento = TextEditingController();
  final _gtaUf = TextEditingController();
  final _gtaMachos = TextEditingController();
  final _gtaFemeas = TextEditingController();
  final _gtaPlaca = TextEditingController();
  final _gtaAutenticidade = TextEditingController();
  final _gtaVacinas = TextEditingController();

  List<TextEditingController> get _controllers => [
        _codigo, _cama, _quantidade, _tempCarr, _tempCheg, _pessoas, _tempAviario, _pesoPinto, _mortos,
        _placa, _motorista, _obs, _gtaNumero, _gtaProcedencia, _gtaEstabelecimento, _gtaUf, _gtaMachos,
        _gtaFemeas, _gtaPlaca, _gtaAutenticidade, _gtaVacinas,
      ];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  double? _dec(TextEditingController c) => c.text.trim().isEmpty ? null : NumberUtils.parseDecimal(c.text);
  int? _int(TextEditingController c) => c.text.trim().isEmpty ? null : NumberUtils.parseInt(c.text);
  String? _txt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  int get _mortosChegada => _comRecebimento ? (_int(_mortos) ?? 0) : 0;
  Formacao get _formacao => calcularFormacao(_origens, mortosChegada: _mortosChegada);

  /// Aves do lote: com origens, soma − mortos na chegada; sem, o digitado.
  int? get _avesLote => _comOrigens ? _formacao.avesAlojadas : _int(_quantidade);

  AnaliseRecebimento get _analise => analisarRecebimento(
        carregamento: _carregamento,
        chegada: _chegada,
        tempCarregamento: _dec(_tempCarr),
        tempChegada: _dec(_tempCheg),
        tempAviario: _dec(_tempAviario),
        mortosChegada: _mortosChegada,
        recebidos: _comOrigens ? _formacao.alojada : (_int(_quantidade) ?? 0) + _mortosChegada,
      );

  void _snack(String msg, {bool erro = true}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: erro ? AppColors.danger : AppColors.success),
    );
  }

  bool _validarPasso() {
    if (!(_forms[_passo].currentState?.validate() ?? true)) return false;
    switch (_passo) {
      case 0:
        if (_galpaoId == null) {
          _snack('Selecione um galpão.');
          return false;
        }
      case 1:
        if (_comOrigens && _origens.isEmpty) {
          _snack('Adicione pelo menos uma origem ou desligue "Lote com origens".');
          return false;
        }
      case 2:
        if (_comRecebimento && (_avesLote ?? 0) <= 0) {
          _snack('Os mortos na chegada não podem ser iguais ou maiores que as aves recebidas.');
          return false;
        }
    }
    return true;
  }

  void _proximo() {
    if (!_validarPasso()) return;
    if (_passo < 3) {
      setState(() => _passo++);
    } else {
      _salvar();
    }
  }

  Future<void> _salvar() async {
    if (_salvando) return;
    final aves = _avesLote;
    if (aves == null || aves <= 0) {
      _snack('Informe as aves do lote.');
      return;
    }
    setState(() => _salvando = true);
    try {
      final verificar = widget.verificarVazio ?? pedirJustificativaDeVazio;
      final justificativa = await verificar(context, ref, _galpaoId!);
      if (justificativa == false) return;
      final f = _formacao;
      final repo = ref.read(syncedRecordsProvider);
      final lote = await ref.read(homeRepositoryProvider).criarLote(NovoLotePayload(
            vazioJustificativa: justificativa is String ? justificativa : null,
            galpaoId: _galpaoId!,
            dataAlojamento: _iso(_aloj),
            dataPrevistaAbate: _iso(_abate),
            quantidade: aves,
            tipo: _comOrigens ? f.tipo : _tipo,
            linhagem: _comOrigens ? f.linhagem : _linhagem,
            pesoInicialG: (_comRecebimento ? _dec(_pesoPinto) : null) ?? 42,
            codigoIntegradora: _txt(_codigo),
            camaCiclo: _int(_cama),
          ));
      // Filhos do lote, na ordem do envio (o pai vai antes).
      Future<void> salvar(String entity, Map<String, dynamic> reg) =>
          repo.save(entity: entity, id: repo.newId(), record: reg, payload: reg);
      final ids = <String, String>{};
      for (final o in _origens) {
        final reg = o.toPayload(lote.id);
        final id = repo.newId();
        ids[o.id] = id;
        await repo.save(entity: SyncEntity.loteOrigem, id: id, record: reg, payload: reg);
      }
      if (_comRecebimento) await salvar(SyncEntity.loteRecebimento, _recebimentoPayload(lote.id));
      for (final v in _vacinas) {
        final origem = v['_origem'] as String?;
        await salvar(SyncEntity.vacinacao, {
          ...Map.of(v)..remove('_origem'),
          'lote_id': lote.id,
          'lote_origem_id': origem == null ? null : ids[origem],
        });
      }
      if (_comGta) await salvar(SyncEntity.gta, _gtaPayload(lote.id));

      ref.read(homeProvider.notifier).refresh();
      if (!mounted) return;
      _snack(msgSalvoNoAparelho('Alojamento salvo'), erro: false);
      context.pop();
    } catch (e) {
      if (mounted) _snack('Erro ao salvar o alojamento: ${mensagemDoErro(e)}');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Map<String, dynamic> _recebimentoPayload(String loteId) => {
        'lote_id': loteId,
        'carregamento_em': _carregamento == null ? null : horaIso(_carregamento!),
        'temp_pinteira_carregamento': _dec(_tempCarr),
        'chegada_em': _chegada == null ? null : horaIso(_chegada!),
        'temp_pinteira_chegada': _dec(_tempCheg),
        'pessoas_descarregamento': _int(_pessoas),
        'temp_aviario': _dec(_tempAviario),
        'peso_medio_pinto_g': _dec(_pesoPinto),
        'mortos_chegada': _mortosChegada,
        'uniformidade': _uniformidade,
        'aspecto': _aspecto,
        'racao_comedouro': _racao,
        'campanulas_ligadas': _campanulas,
        'agua_bebedouro': _agua,
        'placa': _txt(_placa),
        'motorista': _txt(_motorista),
        'observacao': _txt(_obs),
      };

  Map<String, dynamic> _gtaPayload(String loteId) {
    final machos = _int(_gtaMachos), femeas = _int(_gtaFemeas);
    final vac = _txt(_gtaVacinas);
    return {
      'lote_id': loteId,
      'direcao': 'entrada',
      'numero': _txt(_gtaNumero),
      'data_emissao': _iso(_gtaEmissao),
      'validade': _gtaValidade == null ? null : _iso(_gtaValidade!),
      'procedencia_nome': _txt(_gtaProcedencia),
      'procedencia_estabelecimento': _txt(_gtaEstabelecimento),
      'procedencia_uf': _txt(_gtaUf)?.toUpperCase(),
      'machos': machos,
      'femeas': femeas,
      'quantidade': (machos == null && femeas == null) ? (_comOrigens ? _formacao.alojada : _avesLote) : 0,
      'placa': _txt(_gtaPlaca),
      'codigo_autenticidade': _txt(_gtaAutenticidade),
      'vacinacoes': vac == null
          ? <Map<String, dynamic>>[]
          : [
              for (final n in vac.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty))
                {'vacina': n, 'data': _iso(_gtaEmissao)},
            ],
    };
  }

  // ── Interface ──────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final online = ref.watch(connectivityProvider).maybeWhen(data: (v) => v, orElse: () => true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Passo ${_passo + 1} de 4', key: const Key('aloj_passo'), style: theme.textTheme.labelMedium),
            const SizedBox(height: 2),
            Text(_titulos[_passo], style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: (_passo + 1) / 4, minHeight: 6),
            ),
          ]),
        ),
        Expanded(
          child: Form(
            key: _forms[_passo],
            child: ListView(
              key: ValueKey('aloj_lista_$_passo'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (!online) const _AvisoOffline(),
                ...switch (_passo) {
                  0 => _passoGalpao(),
                  1 => _passoOrigens(),
                  2 => _passoRecebimento(),
                  _ => _passoVacinasGta(),
                },
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              // Voltar na largura do texto (não quebra "Volta/r" no celular).
              if (_passo > 0)
                OutlinedButton.icon(
                  key: const Key('aloj_voltar'),
                  onPressed: _salvando ? null : () => setState(() => _passo--),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Voltar'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                ),
              if (_passo > 0) const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('aloj_proximo'),
                  onPressed: _salvando ? null : _proximo,
                  icon: _salvando
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white))
                      : Icon(_passo < 3 ? Icons.arrow_forward : Icons.check),
                  // Uma linha sempre: no celular estreito o rótulo encolhe em vez de quebrar.
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(_passo < 3 ? 'Próximo' : (_salvando ? 'Salvando…' : 'Concluir alojamento'), maxLines: 1),
                  ),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }

  List<Widget> _passoGalpao() {
    final galpoes = ref.watch(galpaosProvider);
    return [
      galpoes.when(
        data: (lista) {
          if (lista.isEmpty) return const _SemGalpao();
          if (_galpaoId == null && lista.length == 1) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _galpaoId == null) setState(() => _galpaoId = lista.first.id);
            });
          }
          return DropdownField(
            label: 'Galpão',
            value: _galpaoId,
            required: true,
            options: [
              for (final g in lista)
                DropdownOption(
                  value: g.id,
                  label: g.nome,
                  subtitle: g.capacidade != null ? 'Capacidade: ${NumberUtils.formatInt(g.capacidade!)} aves' : null,
                ),
            ],
            onSelect: (o) => setState(() => _galpaoId = o.value),
            placeholder: 'Selecione o galpão',
          );
        },
        loading: () => const DropdownField(
            label: 'Galpão', options: [], required: true, disabled: true, placeholder: 'Carregando galpões…'),
        error: (e, s) => const DropdownField(
            label: 'Galpão', options: [], required: true, disabled: true, error: 'Erro ao carregar galpões'),
      ),
      const SizedBox(height: 16),
      DatePickerField(
        label: 'Data de alojamento',
        value: _aloj,
        required: true,
        maximumDate: DateTime.now().add(const Duration(days: 1)),
        onChange: (d) => setState(() {
          _aloj = d;
          _abate = d.add(const Duration(days: 42));
        }),
      ),
      const SizedBox(height: 16),
      DatePickerField(
        label: 'Data prevista de abate',
        value: _abate,
        required: true,
        minimumDate: _aloj.add(const Duration(days: 1)),
        onChange: (d) => setState(() => _abate = d),
        helperText: 'Sugestão: alojamento + 42 dias',
      ),
      const SizedBox(height: 24),
      const _Subtitulo('Integradora (opcional)'),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextFormField(
            key: const Key('aloj_codigo'),
            controller: _codigo,
            inputFormatters: [LengthLimitingTextInputFormatter(40)],
            decoration: const InputDecoration(labelText: 'Nº do lote', hintText: 'Ex.: 2609'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextFormField(
            key: const Key('aloj_cama'),
            controller: _cama,
            keyboardType: NumericInput.integerKeyboard,
            inputFormatters: NumericInput.integer(),
            decoration: const InputDecoration(labelText: 'Nº da cama', helperText: 'Vazio: anterior + 1'),
            validator: Validators.integer(required: false, min: 1, max: 99),
          ),
        ),
      ]),
    ];
  }

  List<Widget> _passoOrigens() {
    final f = _formacao;
    return [
      SwitchListTile(
        key: const Key('aloj_com_origens'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Lote com origens (ficha da integradora)'),
        subtitle: const Text('Informe cada incubatório e lote de matrizes. As aves do lote passam a ser a soma das origens.'),
        value: _comOrigens,
        onChanged: (v) => setState(() => _comOrigens = v),
      ),
      const SizedBox(height: 8),
      if (!_comOrigens) ...[
        TextFormField(
          key: const Key('aloj_quantidade'),
          controller: _quantidade,
          keyboardType: NumericInput.integerKeyboard,
          inputFormatters: NumericInput.quantidade(),
          decoration: const InputDecoration(
            labelText: 'Aves alojadas *',
            hintText: 'Ex.: 25.000',
            helperText: 'Pintos vivos colocados no galpão',
            prefixIcon: Icon(Icons.pets_outlined),
          ),
          validator: Validators.integer(),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        const _Subtitulo('Sexo'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'Femea', label: Text('Fêmea'), icon: Icon(Icons.female)),
            ButtonSegment(value: 'Macho', label: Text('Macho'), icon: Icon(Icons.male)),
            ButtonSegment(value: 'Misto', label: Text('Misto'), icon: Icon(Icons.people_outline)),
          ],
          selected: {_tipo},
          onSelectionChanged: (s) => setState(() => _tipo = s.first),
        ),
        const SizedBox(height: 16),
        DropdownField(
          label: 'Linhagem',
          value: _linhagem,
          options: [for (final l in _linhagens) DropdownOption(value: l, label: l)],
          onSelect: (o) => setState(() => _linhagem = o.value),
          placeholder: 'Selecione a linhagem',
        ),
      ] else ...[
        for (final o in _origens)
          _OrigemTile(
            origem: o,
            onEditar: () => _editarOrigem(o),
            onRemover: () => setState(() => _origens.remove(o)),
          ),
        if (_origens.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Nenhuma origem ainda. Use a ficha da integradora ou a GTA de entrada.'),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('aloj_add_origem'),
            onPressed: () => _editarOrigem(null),
            icon: const Icon(Icons.add),
            label: const Text('Adicionar origem'),
          ),
        ),
        if (_origens.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ResumoFormacao(formacao: f),
        ],
      ],
    ];
  }

  Future<void> _editarOrigem(OrigemLote? atual) async {
    final nova = await showDialog<OrigemLote>(context: context, builder: (_) => _OrigemDialog(atual: atual));
    if (nova == null || !mounted) return;
    setState(() {
      final i = atual == null ? -1 : _origens.indexOf(atual);
      if (i >= 0) {
        _origens[i] = nova;
      } else {
        _origens.add(nova);
      }
    });
  }

  Future<void> _escolherHora(bool carregamento) async {
    final base = (carregamento ? _carregamento : _chegada) ??
        (carregamento ? _aloj.subtract(const Duration(hours: 12)) : _aloj);
    final d = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: _aloj.subtract(const Duration(days: 5)),
      lastDate: _aloj.add(const Duration(days: 2)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (t == null || !mounted) return;
    setState(() {
      final v = DateTime(d.year, d.month, d.day, t.hour, t.minute);
      if (carregamento) {
        _carregamento = v;
      } else {
        _chegada = v;
      }
    });
  }

  List<Widget> _passoRecebimento() {
    final a = _analise;
    final aves = _avesLote;
    Widget numero(Key key, TextEditingController c, String rotulo, {String? sufixo, bool inteiro = false}) =>
        TextFormField(
          key: key,
          controller: c,
          keyboardType: inteiro ? NumericInput.integerKeyboard : NumericInput.decimalKeyboard,
          inputFormatters: inteiro ? NumericInput.integer() : NumericInput.decimal(decimalDigits: 1),
          decoration: InputDecoration(labelText: rotulo, suffixText: sufixo),
          onChanged: (_) => setState(() {}),
        );
    return [
      SwitchListTile(
        key: const Key('aloj_com_recebimento'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Registrar o recebimento agora'),
        subtitle: const Text('Horários, temperaturas da pinteira e mortos na chegada. Dá para fazer depois.'),
        value: _comRecebimento,
        onChanged: (v) => setState(() => _comRecebimento = v),
      ),
      if (_comRecebimento) ...[
        const SizedBox(height: 8),
        const _Subtitulo('Transporte'),
        _Par(
          OutlinedButton.icon(
            key: const Key('aloj_hora_carregamento'),
            onPressed: () => _escolherHora(true),
            icon: const Icon(Icons.schedule),
            label: Text(_carregamento == null
                ? 'Hora do carregamento'
                : 'Carregamento: ${_dataHora(_carregamento!)}'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          ),
          OutlinedButton.icon(
            key: const Key('aloj_hora_chegada'),
            onPressed: () => _escolherHora(false),
            icon: const Icon(Icons.schedule),
            label: Text(_chegada == null ? 'Hora da chegada' : 'Chegada: ${_dataHora(_chegada!)}'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          ),
        ),
        const SizedBox(height: 12),
        _Par(
          numero(const Key('aloj_temp_carr'), _tempCarr, 'Pinteira no carregamento', sufixo: '°C'),
          numero(const Key('aloj_temp_cheg'), _tempCheg, 'Pinteira na chegada', sufixo: '°C'),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextFormField(
              key: const Key('aloj_placa'),
              controller: _placa,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Placa'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextFormField(
              key: const Key('aloj_motorista'),
              controller: _motorista,
              decoration: const InputDecoration(labelText: 'Motorista'),
            ),
          ),
        ]),
        const SizedBox(height: 20),
        const _Subtitulo('Descarregamento'),
        Row(children: [
          Expanded(child: numero(const Key('aloj_mortos'), _mortos, 'Mortos na chegada', inteiro: true)),
          const SizedBox(width: 12),
          Expanded(child: numero(const Key('aloj_pessoas'), _pessoas, 'Pessoas', inteiro: true)),
        ]),
        const SizedBox(height: 12),
        _Par(
          numero(const Key('aloj_temp_aviario'), _tempAviario, 'Temperatura do aviário', sufixo: '°C'),
          numero(const Key('aloj_peso_pinto'), _pesoPinto, 'Peso médio do pinto', sufixo: 'g'),
        ),
        const SizedBox(height: 16),
        _Conceito(
          rotulo: 'Uniformidade',
          valor: _uniformidade,
          chave: 'aloj_uniformidade',
          onChanged: (v) => setState(() => _uniformidade = v),
        ),
        const SizedBox(height: 12),
        _Conceito(
          rotulo: 'Aspecto',
          valor: _aspecto,
          chave: 'aloj_aspecto',
          onChanged: (v) => setState(() => _aspecto = v),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Ração no comedouro'),
          value: _racao,
          onChanged: (v) => setState(() => _racao = v ?? false),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Campânulas ligadas'),
          value: _campanulas,
          onChanged: (v) => setState(() => _campanulas = v ?? false),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Água no bebedouro'),
          value: _agua,
          onChanged: (v) => setState(() => _agua = v ?? false),
        ),
        TextFormField(
          key: const Key('aloj_obs'),
          controller: _obs,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Observação'),
        ),
        const SizedBox(height: 16),
        _AnaliseCard(analise: a, avesLote: aves, mortos: _mortosChegada),
      ],
    ];
  }

  Future<void> _addVacina() async {
    final v = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _VacinaDialog(origens: _origens, data: _aloj.subtract(const Duration(days: 1))),
    );
    if (v != null && mounted) setState(() => _vacinas.add(v));
  }

  List<Widget> _passoVacinasGta() {
    return [
      const _Subtitulo('Vacinas do incubatório'),
      for (final v in _vacinas)
        Card(
          child: ListTile(
            leading: Icon(v['tipo_produto'] == 'probiotico' ? Icons.science_outlined : Icons.vaccines_outlined),
            title: Text(v['vacina'] as String),
            subtitle: Text([
              if (v['fabricante'] != null) v['fabricante'],
              if (v['dose'] != null) 'dose ${v['dose']}',
              if (v['_origem'] != null)
                _origens.where((o) => o.id == v['_origem']).map((o) => o.incubatorio).firstOrNull ?? '',
            ].join(' · ')),
            trailing: IconButton(
              tooltip: 'Remover',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() => _vacinas.remove(v)),
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('aloj_add_vacina'),
          onPressed: _addVacina,
          icon: const Icon(Icons.add),
          label: const Text('Adicionar vacina'),
        ),
      ),
      const SizedBox(height: 16),
      SwitchListTile(
        key: const Key('aloj_com_gta'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Registrar a GTA de entrada'),
        subtitle: const Text('Dados da guia que veio com os pintos. O Granjex registra a guia; quem emite é o órgão estadual.'),
        value: _comGta,
        onChanged: (v) => setState(() {
          _comGta = v;
          if (v && _gtaProcedencia.text.isEmpty && _origens.isNotEmpty) {
            _gtaEstabelecimento.text = _origens.first.incubatorio;
          }
        }),
      ),
      if (_comGta) ...[
        TextFormField(
          key: const Key('aloj_gta_numero'),
          controller: _gtaNumero,
          decoration: const InputDecoration(labelText: 'Nº da GTA', hintText: 'Ex.: PR 167292 AF'),
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('aloj_gta_procedencia'),
          controller: _gtaProcedencia,
          decoration: const InputDecoration(labelText: 'Procedência (nome) *', hintText: 'Empresa dona do incubatório'),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe a procedência' : null,
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            flex: 3,
            child: TextFormField(
              key: const Key('aloj_gta_estabelecimento'),
              controller: _gtaEstabelecimento,
              decoration: const InputDecoration(labelText: 'Estabelecimento'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextFormField(
              key: const Key('aloj_gta_uf'),
              controller: _gtaUf,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [LengthLimitingTextInputFormatter(2)],
              decoration: const InputDecoration(labelText: 'UF'),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: DatePickerField(
              label: 'Emissão',
              value: _gtaEmissao,
              onChange: (d) => setState(() => _gtaEmissao = d),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DatePickerField(
              label: 'Validade',
              value: _gtaValidade,
              minimumDate: _gtaEmissao,
              onChange: (d) => setState(() => _gtaValidade = d),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextFormField(
              key: const Key('aloj_gta_femeas'),
              controller: _gtaFemeas,
              keyboardType: NumericInput.integerKeyboard,
              inputFormatters: NumericInput.quantidade(),
              decoration: const InputDecoration(labelText: 'Fêmeas'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextFormField(
              key: const Key('aloj_gta_machos'),
              controller: _gtaMachos,
              keyboardType: NumericInput.integerKeyboard,
              inputFormatters: NumericInput.quantidade(),
              decoration: const InputDecoration(labelText: 'Machos'),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('aloj_gta_vacinas'),
          controller: _gtaVacinas,
          decoration: const InputDecoration(labelText: 'Vacinações na guia', hintText: 'Ex.: Marek, Bouba (separe por vírgula)'),
        ),
        const SizedBox(height: 12),
        _Par(
          TextFormField(
            key: const Key('aloj_gta_placa'),
            controller: _gtaPlaca,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Placa'),
          ),
          TextFormField(
            key: const Key('aloj_gta_autenticidade'),
            controller: _gtaAutenticidade,
            decoration: const InputDecoration(labelText: 'Código de autenticidade'),
          ),
        ),
      ],
      const SizedBox(height: 20),
      _ResumoFinal(
        aves: _avesLote,
        origens: _origens.length,
        recebimento: _comRecebimento,
        vacinas: _vacinas.length,
        gta: _comGta,
      ),
    ];
  }
}

// ── Widgets do assistente ────────────────────────────────────────────────

/// Dois campos lado a lado; no celular (rótulos longos) um embaixo do outro,
/// para o rótulo nunca ficar cortado.
class _Par extends StatelessWidget {
  const _Par(this.a, this.b);
  final Widget a;
  final Widget b;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => c.maxWidth < 440
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 12), b])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: a),
                const SizedBox(width: 12),
                Expanded(child: b),
              ]),
      );
}

class _Subtitulo extends StatelessWidget {
  const _Subtitulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(texto, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
      );
}

/// Sem galpão não há lote (D143): no lugar da lista vazia, o que falta e o
/// botão que leva aos primeiros passos (granja e galpão, uma pergunta por
/// tela). Quem não tem granja cadastra a granja antes.
class _SemGalpao extends ConsumerWidget {
  const _SemGalpao();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final temGranja = ref.watch(progressoPrimeiroUsoProvider).valueOrNull?.temGranja ?? true;
    return Container(
      key: const Key('aloj_sem_galpao'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GranjexCores.infoFundo,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        border: Border.all(color: GranjexCores.info),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, color: GranjexCores.info),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  temGranja ? 'Você ainda não tem galpão cadastrado' : 'Você ainda não tem granja nem galpão',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            temGranja
                ? 'O lote fica dentro de um galpão. Cadastre o galpão primeiro: só o nome e quantas aves cabem.'
                : 'O lote fica dentro de um galpão, e o galpão dentro da granja. '
                    'Cadastre a granja primeiro: só o nome e a cidade.',
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: Key(temGranja ? 'aloj_cadastrar_galpao' : 'aloj_cadastrar_granja'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: () => context.pushNamed(RouteNames.primeirosPassos),
            icon: const Icon(Icons.add),
            label: Text(temGranja ? 'Cadastrar galpão' : 'Cadastrar granja'),
          ),
        ],
      ),
    );
  }
}

class _AvisoOffline extends StatelessWidget {
  const _AvisoOffline();

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.warningLight,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.warning),
        ),
        child: const Row(children: [
          Icon(Icons.wifi_off_outlined, color: AppColors.warning, size: 20),
          SizedBox(width: 8),
          Expanded(
            child: Text('Você está offline. O alojamento fica salvo no aparelho e é enviado quando a conexão voltar.'),
          ),
        ]),
      );
}

class _Conceito extends StatelessWidget {
  const _Conceito({required this.rotulo, required this.valor, required this.chave, required this.onChanged});
  final String rotulo;
  final String? valor;
  final String chave;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(rotulo, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final e in kConceitos.entries)
            ChoiceChip(
              key: Key('${chave}_${e.key}'),
              label: Text(e.value),
              selected: valor == e.key,
              onSelected: (s) => onChanged(s ? e.key : null),
            ),
        ]),
      ]);
}

class _OrigemTile extends StatelessWidget {
  const _OrigemTile({required this.origem, required this.onEditar, required this.onRemover});
  final OrigemLote origem;
  final VoidCallback onEditar;
  final VoidCallback onRemover;

  @override
  Widget build(BuildContext context) {
    final o = origem;
    final detalhes = [
      kSexos[o.sexo] ?? o.sexo,
      if (o.linhagemCodigo != null) o.linhagemCodigo!,
      if (o.linhagemEfetiva != null) o.linhagemEfetiva!,
      if (o.idadeMatrizSemanas != null) 'matriz ${o.idadeMatrizSemanas} sem.',
    ].join(' · ');
    return Card(
      child: ListTile(
        onTap: onEditar,
        leading: const Icon(Icons.egg_outlined),
        title: Text('${o.incubatorio} · ${NumberUtils.formatInt(o.quantidadeAlojada)} pintos'),
        subtitle: Text(detalhes),
        trailing: IconButton(tooltip: 'Remover origem', icon: const Icon(Icons.delete_outline), onPressed: onRemover),
      ),
    );
  }
}

class _ResumoFormacao extends StatelessWidget {
  const _ResumoFormacao({required this.formacao});
  final Formacao formacao;

  @override
  Widget build(BuildContext context) {
    final f = formacao;
    return Card(
      color: AppColors.infoLight,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Total: ${NumberUtils.formatInt(f.alojada)} pintos em ${f.origens} '
              '${f.origens == 1 ? 'origem' : 'origens'}', key: const Key('aloj_total_origens')),
          if (f.programada > 0) Text('Programado: ${NumberUtils.formatInt(f.programada)}'),
          Text('Lote: ${kSexos[f.tipo] ?? f.tipo}${f.linhagem != null ? ' · ${f.linhagem}' : ''}'),
        ]),
      ),
    );
  }
}

class _AnaliseCard extends StatelessWidget {
  const _AnaliseCard({required this.analise, required this.avesLote, required this.mortos});
  final AnaliseRecebimento analise;
  final int? avesLote;
  final int mortos;

  @override
  Widget build(BuildContext context) {
    final a = analise;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (avesLote != null)
            Text('Aves alojadas: ${NumberUtils.formatInt(avesLote!)}'
                '${mortos > 0 ? ' (descontados ${NumberUtils.formatInt(mortos)} mortos na chegada)' : ''}',
                key: const Key('aloj_aves_lote'), style: const TextStyle(fontWeight: FontWeight.w600)),
          if (a.tempoTransporteTexto != null) Text('Tempo de transporte: ${a.tempoTransporteTexto}'),
          if (a.quedaPinteiraC != null)
            Text('Queda na pinteira: ${NumberUtils.formatDecimal(a.quedaPinteiraC!, 1)} °C'),
          for (final al in a.alertas)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                const Icon(Icons.warning_amber_rounded, color: AppColors.warning, size: 18),
                const SizedBox(width: 6),
                Expanded(child: Text(kAlertasRecebimento[al] ?? al, key: Key('aloj_alerta_$al'))),
              ]),
            ),
          if (a.alertas.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Limites padrão, a validar pelo veterinário.', style: Theme.of(context).textTheme.bodySmall),
            ),
          const SizedBox(height: 4),
          Text('Mortos na chegada não entram na mortalidade do lote.', style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }
}

class _ResumoFinal extends StatelessWidget {
  const _ResumoFinal({required this.aves, required this.origens, required this.recebimento, required this.vacinas, required this.gta});
  final int? aves;
  final int origens;
  final bool recebimento;
  final int vacinas;
  final bool gta;

  @override
  Widget build(BuildContext context) => Card(
        color: AppColors.successLight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Resumo', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('Aves alojadas: ${aves == null ? '-' : NumberUtils.formatInt(aves!)}', key: const Key('aloj_resumo_aves')),
            Text('Origens: $origens · Recebimento: ${recebimento ? 'sim' : 'depois'}'),
            Text('Vacinas do incubatório: $vacinas · GTA de entrada: ${gta ? 'sim' : 'não'}'),
          ]),
        ),
      );
}

/// Formulário de uma origem (linha da "Formação do lote").
class _OrigemDialog extends StatefulWidget {
  const _OrigemDialog({this.atual});
  final OrigemLote? atual;

  @override
  State<_OrigemDialog> createState() => _OrigemDialogState();
}

class _OrigemDialogState extends State<_OrigemDialog> {
  final _form = GlobalKey<FormState>();
  late final _incubatorio = TextEditingController(text: widget.atual?.incubatorio ?? '');
  late final _alojada = TextEditingController(text: widget.atual == null ? '' : NumberUtils.formatInt(widget.atual!.quantidadeAlojada));
  late final _programada = TextEditingController(
      text: widget.atual?.quantidadeProgramada == null ? '' : NumberUtils.formatInt(widget.atual!.quantidadeProgramada!));
  late final _codigo = TextEditingController(text: widget.atual?.linhagemCodigo ?? '');
  late final _idade = TextEditingController(text: widget.atual?.idadeMatrizSemanas?.toString() ?? '');
  late final _recria = TextEditingController(text: widget.atual?.loteRecria ?? '');
  late final _producao = TextEditingController(text: widget.atual?.loteProducao ?? '');
  late String _sexo = widget.atual?.sexo ?? 'Femea';
  late bool _recriaGap = widget.atual?.recriaGlobalGap ?? false;
  late bool _producaoGap = widget.atual?.producaoGlobalGap ?? false;

  @override
  void dispose() {
    for (final c in [_incubatorio, _alojada, _programada, _codigo, _idade, _recria, _producao]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  void _ok() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop(OrigemLote(
      id: widget.atual?.id ?? UniqueKey().toString(),
      incubatorio: _incubatorio.text.trim(),
      quantidadeAlojada: NumberUtils.parseInt(_alojada.text)!,
      quantidadeProgramada: NumberUtils.parseInt(_programada.text),
      sexo: _sexo,
      linhagemCodigo: _t(_codigo),
      idadeMatrizSemanas: NumberUtils.parseInt(_idade.text),
      loteRecria: _t(_recria),
      recriaGlobalGap: _recriaGap,
      loteProducao: _t(_producao),
      producaoGlobalGap: _producaoGap,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final canonica = linhagemCanonica(_codigo.text);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(widget.atual == null ? 'Nova origem' : 'Editar origem'),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextFormField(
                key: const Key('origem_incubatorio'),
                controller: _incubatorio,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Incubatório *'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o incubatório' : null,
              ),
              const SizedBox(height: 12),
              _Par(
                TextFormField(
                  key: const Key('origem_alojada'),
                  controller: _alojada,
                  keyboardType: NumericInput.integerKeyboard,
                  inputFormatters: NumericInput.quantidade(),
                  decoration: const InputDecoration(labelText: 'Qtd. alojada *'),
                  validator: Validators.integer(),
                ),
                TextFormField(
                  key: const Key('origem_programada'),
                  controller: _programada,
                  keyboardType: NumericInput.integerKeyboard,
                  inputFormatters: NumericInput.quantidade(),
                  decoration: const InputDecoration(labelText: 'Qtd. programada'),
                  validator: Validators.integer(required: false),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'Femea', label: Text('Fêmea')),
                  ButtonSegment(value: 'Macho', label: Text('Macho')),
                  ButtonSegment(value: 'Misto', label: Text('Misto')),
                ],
                selected: {_sexo},
                onSelectionChanged: (s) => setState(() => _sexo = s.first),
              ),
              const SizedBox(height: 12),
              _Par(
                TextFormField(
                  key: const Key('origem_linhagem'),
                  controller: _codigo,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Linhagem (código)',
                    hintText: 'Ex.: RO_95TM1',
                    helperText: canonica == null ? null : 'Curva: $canonica',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                TextFormField(
                  key: const Key('origem_idade'),
                  controller: _idade,
                  keyboardType: NumericInput.integerKeyboard,
                  inputFormatters: NumericInput.integer(),
                  decoration: const InputDecoration(labelText: 'Idade da matriz', suffixText: 'semanas'),
                  validator: Validators.integer(required: false, min: 18, max: 80),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('origem_recria'),
                controller: _recria,
                decoration: const InputDecoration(labelText: 'Lote de recria'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Recria certificada Global G.A.P.'),
                value: _recriaGap,
                onChanged: (v) => setState(() => _recriaGap = v),
              ),
              TextFormField(
                key: const Key('origem_producao'),
                controller: _producao,
                decoration: const InputDecoration(labelText: 'Lote de produção'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Produção certificada Global G.A.P.'),
                value: _producaoGap,
                onChanged: (v) => setState(() => _producaoGap = v),
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(key: const Key('origem_ok'), onPressed: _ok, child: const Text('Salvar origem')),
      ],
    );
  }
}

/// Formulário de uma vacina do incubatório (D105).
class _VacinaDialog extends StatefulWidget {
  const _VacinaDialog({required this.origens, required this.data});
  final List<OrigemLote> origens;
  final DateTime data;

  @override
  State<_VacinaDialog> createState() => _VacinaDialogState();
}

class _VacinaDialogState extends State<_VacinaDialog> {
  final _form = GlobalKey<FormState>();
  final _vacina = TextEditingController();
  final _partida = TextEditingController();
  final _dose = TextEditingController();
  final _fabricante = TextEditingController();
  String _tipo = 'vacina';
  String? _origem;

  @override
  void dispose() {
    for (final c in [_vacina, _partida, _dose, _fabricante]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _t(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Vacina do incubatório'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextFormField(
                key: const Key('vacina_nome'),
                controller: _vacina,
                decoration: const InputDecoration(labelText: 'Vacina ou produto *'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o produto' : null,
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final s in kVacinasSugeridas)
                  ActionChip(
                    label: Text(s),
                    onPressed: () => setState(() {
                      _vacina.text = s;
                      if (s == 'Probiótico') _tipo = 'probiotico';
                    }),
                  ),
              ]),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'vacina', label: Text('Vacina')),
                  ButtonSegment(value: 'probiotico', label: Text('Probiótico')),
                  ButtonSegment(value: 'outro', label: Text('Outro')),
                ],
                selected: {_tipo},
                onSelectionChanged: (s) => setState(() => _tipo = s.first),
              ),
              const SizedBox(height: 12),
              if (widget.origens.isNotEmpty) ...[
                DropdownButtonFormField<String?>(
                  initialValue: _origem,
                  decoration: const InputDecoration(labelText: 'Origem (incubatório)'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Todas as origens')),
                    for (final o in widget.origens) DropdownMenuItem<String?>(value: o.id, child: Text(o.incubatorio)),
                  ],
                  onChanged: (v) => setState(() => _origem = v),
                ),
                const SizedBox(height: 12),
              ],
              Row(children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('vacina_partida'),
                    controller: _partida,
                    decoration: const InputDecoration(labelText: 'Partida'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    key: const Key('vacina_dose'),
                    controller: _dose,
                    decoration: const InputDecoration(labelText: 'Dose'),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('vacina_fabricante'),
                controller: _fabricante,
                decoration: const InputDecoration(labelText: 'Fornecedor (laboratório)'),
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('vacina_ok'),
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.of(context).pop(<String, dynamic>{
              'data': _iso(widget.data),
              'vacina': _vacina.text.trim(),
              'local': 'incubatorio',
              'tipo_produto': _tipo,
              'lote_produto': _t(_partida),
              'dose': _t(_dose),
              'fabricante': _t(_fabricante),
              '_origem': _origem,
            });
          },
          child: const Text('Adicionar'),
        ),
      ],
    );
  }
}
