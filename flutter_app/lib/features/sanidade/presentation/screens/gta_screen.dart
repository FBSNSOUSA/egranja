import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';

import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';

import '../../data/sanidade_p2e_api.dart';
import '../../domain/entities/sanidade_models.dart';
import '../providers/sanidade_p2e_provider.dart';
import '../widgets/seletores.dart';

String _fmt(DateTime? d) => d == null ? '-' : DateFormat('dd/MM/yyyy').format(d);
String _iso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

String _erro(Object e) {
  if (e is ServerException) return e.message;
  if (e is NetworkException) return e.message;
  return 'Erro inesperado. Tente novamente.';
}

/// GTAs do lote (D106): abas Entrada (pintos que chegaram) e Saída (aves
/// para o abate, com a regra de carência, D26). O Granjex registra a guia;
/// quem emite é o órgão estadual de defesa agropecuária.
class GtaScreen extends StatelessWidget {
  const GtaScreen({super.key, this.loteId});

  final String? loteId;

  @override
  Widget build(BuildContext context) {
    return ComLoteSelecionado(
      loteId: loteId,
      icone: Icons.local_shipping_outlined,
      builder: (context, id) => GtaConteudo(key: ValueKey(id), loteId: id),
    );
  }
}

/// Conteúdo da tela de GTA para um lote já escolhido.
class GtaConteudo extends ConsumerWidget {
  const GtaConteudo({super.key, required this.loteId, this.abaInicial = 1});

  final String loteId;

  /// 0 = Entrada, 1 = Saída.
  final int abaInicial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumo = ref.watch(gtaResumoProvider(loteId));
    return resumo.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => AppErrorWidget(
        message: _erro(e),
        onRetry: () => ref.invalidate(gtaResumoProvider(loteId)),
      ),
      data: (r) => DefaultTabController(
        length: 2,
        initialIndex: abaInicial,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: TabBar(
                key: const Key('gta_abas'),
                // fundo claro: o tema do TabBar usa texto branco, pensado para a barra verde
                labelColor: Theme.of(context).colorScheme.primary,
                unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
                indicatorColor: Theme.of(context).colorScheme.primary,
                indicatorSize: TabBarIndicatorSize.tab,
                tabs: const [
                  Tab(key: Key('gta_aba_entrada'), icon: Icon(Icons.login), text: 'Entrada'),
                  Tab(key: Key('gta_aba_saida'), icon: Icon(Icons.logout), text: 'Saída'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(children: [
                _AbaGta(loteId: loteId, resumo: r, direcao: 'entrada'),
                _AbaGta(loteId: loteId, resumo: r, direcao: 'saida'),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _AbaGta extends ConsumerWidget {
  const _AbaGta({required this.loteId, required this.resumo, required this.direcao});

  final String loteId;
  final GtaResumo resumo;
  final String direcao;

  bool get _entrada => direcao == 'entrada';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = resumo;
    final gtas = r.gtas.where((g) => g.direcao == direcao).toList();
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(gtaResumoProvider(loteId)),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _ResumoCard(resumo: r),
          if (!_entrada && r.emCarencia) ...[
            const SizedBox(height: 12),
            _CarenciaCard(medicamentos: r.carencia),
          ],
          const SizedBox(height: 12),
          Text(
            _entrada
                ? 'Guia que acompanhou os pintos do incubatório até a granja.'
                : 'Guia das aves para o abate. Confira a carência antes de registrar.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Semantics(
            button: true,
            label: _entrada ? 'Registrar GTA de entrada' : 'Registrar GTA de saída',
            child: FilledButton.icon(
              key: Key('gta_registrar_$direcao'),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (_) => RegistrarGtaDialog(loteId: loteId, resumo: r, direcao: direcao),
                );
                if (ok == true) ref.invalidate(gtaResumoProvider(loteId));
              },
              icon: const Icon(Icons.add),
              label: const Text('Registrar GTA'),
            ),
          ),
          const SizedBox(height: 16),
          Text(_entrada ? 'GTAs de entrada' : 'GTAs de saída',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (gtas.isEmpty)
            Text(
              _entrada ? 'Nenhuma GTA de entrada registrada.' : 'Nenhuma GTA de saída registrada.',
              key: Key('gta_vazia_$direcao'),
            )
          else
            for (final g in gtas) _GtaTile(gta: g, loteId: loteId),
        ],
      ),
    );
  }
}

class _ResumoCard extends StatelessWidget {
  const _ResumoCard({required this.resumo});

  final GtaResumo resumo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(resumo.galpao, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Aves alojadas: ${NumberUtils.formatInt(resumo.avesAlojadas)}'),
            Text('Aves vivas: ${NumberUtils.formatInt(resumo.avesVivas)}', key: const Key('gta_aves_vivas')),
            Text('Abate previsto: ${_fmt(resumo.dataPrevistaAbate)}'),
          ],
        ),
      ),
    );
  }
}

class _CarenciaCard extends StatelessWidget {
  const _CarenciaCard({required this.medicamentos});

  final List<MedicamentoCarencia> medicamentos;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('gta_carencia'),
      color: AppColors.dangerLight,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(children: [
              Icon(Icons.warning_amber_rounded, color: AppColors.danger),
              SizedBox(width: 8),
              Expanded(
                child: Text('Lote em carência na data de abate',
                    style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.danger)),
              ),
            ]),
            const SizedBox(height: 8),
            for (final m in medicamentos) Text('- ${m.resumo}'),
            const SizedBox(height: 8),
            const Text('Registrar a GTA de saída agora exige uma justificativa, que fica registrada.'),
          ],
        ),
      ),
    );
  }
}

class _GtaTile extends ConsumerWidget {
  const _GtaTile({required this.gta, required this.loteId});

  final Gta gta;
  final String loteId;

  /// Baixa o PDF da GTA e abre o compartilhamento (share_plus, P2-A).
  Future<void> _compartilhar(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = ref.read(relatorioArquivoServiceProvider);
      final pdf = await service.baixarGtaPdf(loteId, gta.id);
      await service.compartilhar(pdf, texto: 'GTA - ${gta.entrada ? gta.procedenciaNome : gta.destinoNome}');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_erro(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = gta;
    final quem = g.entrada ? 'De ${g.procedenciaNome}' : 'Para ${g.destinoNome}';
    final detalhes = [
      if (g.numero != null) 'nº ${g.numero}',
      'emitida em ${_fmt(g.dataEmissao)}',
      if (g.validade != null) 'válida até ${_fmt(g.validade)}',
      if (!g.entrada) 'abate ${_fmt(g.dataAbate)}',
      if (g.femeas != null || g.machos != null) '${NumberUtils.formatInt(g.femeas ?? 0)} fêmeas · ${NumberUtils.formatInt(g.machos ?? 0)} machos',
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(g.entrada ? Icons.login : Icons.description_outlined),
        title: Text('$quem · ${NumberUtils.formatInt(g.quantidade)} aves'),
        subtitle: Text(detalhes),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (g.emitidaEmCarencia)
              Tooltip(
                message: g.justificativaCarencia!,
                child: const Chip(label: Text('Em carência'), backgroundColor: AppColors.warningLight),
              ),
            IconButton(
              key: Key('gta_compartilhar_${g.id}'),
              tooltip: 'Compartilhar PDF da GTA',
              icon: const Icon(Icons.share),
              onPressed: () => _compartilhar(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

/// Registro de uma GTA (entrada ou saída). Na saída, se o servidor bloquear
/// por carência, pede a justificativa e reenvia.
class RegistrarGtaDialog extends ConsumerStatefulWidget {
  const RegistrarGtaDialog({super.key, required this.loteId, required this.resumo, this.direcao = 'saida'});

  final String loteId;
  final GtaResumo resumo;
  final String direcao;

  @override
  ConsumerState<RegistrarGtaDialog> createState() => _RegistrarGtaDialogState();
}

class _RegistrarGtaDialogState extends ConsumerState<RegistrarGtaDialog> {
  final _numero = TextEditingController();
  final _procedencia = TextEditingController();
  final _destino = TextEditingController();
  final _finalidade = TextEditingController();
  final _quantidade = TextEditingController();
  final _femeas = TextEditingController();
  final _machos = TextEditingController();
  final _placa = TextEditingController();
  final _autenticidade = TextEditingController();
  final _certificado = TextEditingController();
  final _justificativa = TextEditingController();
  DateTime _emissao = DateTime.now();
  DateTime? _validade;
  late DateTime _abate;
  bool _enviando = false;
  String? _erroGeral;
  List<MedicamentoCarencia>? _bloqueio;

  bool get _entrada => widget.direcao == 'entrada';

  @override
  void initState() {
    super.initState();
    _abate = widget.resumo.dataPrevistaAbate ?? DateTime.now();
    _finalidade.text = _entrada ? 'Engorda' : 'Abate';
    _quantidade.text = NumberUtils.formatInt(_entrada ? widget.resumo.avesAlojadas : widget.resumo.avesVivas);
  }

  @override
  void dispose() {
    for (final c in [
      _numero, _procedencia, _destino, _finalidade, _quantidade, _femeas, _machos, _placa, _autenticidade,
      _certificado, _justificativa,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _int(TextEditingController c) => NumberUtils.parseInt(c.text.trim());
  String? _txt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  int get _total {
    final f = _int(_femeas), m = _int(_machos);
    if (f != null || m != null) return (f ?? 0) + (m ?? 0);
    return _int(_quantidade) ?? 0;
  }

  bool get _valido =>
      (_entrada ? _procedencia.text.trim().isNotEmpty : _destino.text.trim().isNotEmpty) &&
      _finalidade.text.trim().isNotEmpty &&
      _total > 0 &&
      (_bloqueio == null || _justificativa.text.trim().isNotEmpty);

  Future<void> _registrar() async {
    setState(() {
      _enviando = true;
      _erroGeral = null;
    });
    final just = _justificativa.text.trim();
    final f = _int(_femeas), m = _int(_machos);
    try {
      await ref.read(sanidadeP2eApiProvider).registrarGta(widget.loteId, {
        'direcao': widget.direcao,
        'numero': ?_txt(_numero),
        'data_emissao': _iso(_emissao),
        if (_validade != null) 'validade': _iso(_validade!),
        'procedencia_nome': ?_txt(_procedencia),
        'destino_nome': ?_txt(_destino),
        'finalidade': _finalidade.text.trim(),
        'quantidade': (f != null || m != null) ? 0 : _total,
        'femeas': ?f,
        'machos': ?m,
        'placa': ?_txt(_placa)?.toUpperCase(),
        'codigo_autenticidade': ?_txt(_autenticidade),
        if (!_entrada) 'data_abate': _iso(_abate),
        if (!_entrada) 'certificado_sanitario': ?_txt(_certificado),
        if (_bloqueio != null && just.isNotEmpty) 'justificativa_carencia': just,
      });
      if (mounted) Navigator.of(context).pop(true);
    } on LoteEmCarenciaException catch (e) {
      if (!mounted) return;
      setState(() => _bloqueio = e.medicamentos);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erroGeral = _erro(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Widget _campo(String chave, String rotulo, TextEditingController c,
      {TextInputType? teclado, int? maxLinhas, String? dica, String? ajuda, bool maiusculas = false, int? limite}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: Key(chave),
        controller: c,
        keyboardType: teclado,
        maxLines: maxLinhas ?? 1,
        textCapitalization: maiusculas ? TextCapitalization.characters : TextCapitalization.none,
        inputFormatters: [
          // Quantidade de aves com milhar pt-BR ("24.624").
          if (teclado == TextInputType.number) GroupedDecimalInputFormatter(decimalDigits: 0),
          if (limite != null) LengthLimitingTextInputFormatter(limite),
        ],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: rotulo, hintText: dica, helperText: ajuda, border: const OutlineInputBorder()),
      ),
    );
  }

  /// Data no mesmo campo dos outros formulários (rótulo flutuante e calendário).
  Widget _botaoData(String chave, String rotulo, DateTime? valor, ValueChanged<DateTime> aoEscolher) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: DatePickerField(
          key: Key(chave),
          label: rotulo,
          value: valor,
          minimumDate: DateTime.now().subtract(const Duration(days: 365)),
          maximumDate: DateTime.now().add(const Duration(days: 365)),
          onChange: (d) => setState(() => aoEscolher(d)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_entrada ? 'Registrar GTA de entrada' : 'Registrar GTA de saída'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _campo('gta_numero', 'Nº da GTA', _numero, dica: 'Ex.: SC 104233 AF', limite: 40),
              _botaoData('gta_data_emissao', 'Emissão', _emissao, (d) => _emissao = d),
              _botaoData('gta_validade', 'Validade', _validade, (d) => _validade = d),
              _campo('gta_procedencia', _entrada ? 'Procedência (quem enviou)' : 'Procedência', _procedencia,
                  ajuda: _entrada ? null : 'Vazio: esta granja'),
              _campo('gta_destino', _entrada ? 'Destino' : 'Destino (frigorífico)', _destino,
                  ajuda: _entrada ? 'Vazio: esta granja' : null),
              _campo('gta_finalidade', 'Finalidade', _finalidade),
              if (_entrada)
                Row(children: [
                  Expanded(child: _campo('gta_femeas', 'Fêmeas', _femeas, teclado: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: _campo('gta_machos', 'Machos', _machos, teclado: TextInputType.number)),
                ]),
              _campo('gta_quantidade', 'Quantidade de aves', _quantidade, teclado: TextInputType.number),
              if (!_entrada) _botaoData('gta_data_abate', 'Data de abate', _abate, (d) => _abate = d),
              _campo('gta_placa', 'Placa do veículo', _placa, maiusculas: true, limite: 10),
              _campo('gta_autenticidade', 'Código de autenticidade', _autenticidade, limite: 80),
              if (!_entrada) _campo('gta_certificado', 'Certificado sanitário (opcional)', _certificado),
              if (_bloqueio != null) ...[
                Container(
                  key: const Key('gta_bloqueio'),
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(color: AppColors.dangerLight, borderRadius: BorderRadius.circular(8)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Medicamento em carência na data de abate:',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      for (final m in _bloqueio!) Text('- ${m.resumo}'),
                    ],
                  ),
                ),
                _campo('gta_justificativa', 'Justificativa para registrar mesmo assim', _justificativa, maxLinhas: 3),
              ],
              if (_erroGeral != null)
                Text(_erroGeral!, key: const Key('gta_erro'), style: const TextStyle(color: AppColors.danger)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('gta_cancelar'),
          onPressed: _enviando ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('gta_confirmar'),
          onPressed: _enviando || !_valido ? null : _registrar,
          child: Text(_bloqueio == null ? 'Registrar' : 'Registrar com justificativa'),
        ),
      ],
    );
  }
}
