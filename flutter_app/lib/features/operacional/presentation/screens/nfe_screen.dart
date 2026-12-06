import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../data/operacional_api.dart';
import '../../domain/regras_operacionais.dart';
import '../providers/operacional_providers.dart';
import '../widgets/leitor_codigo_barras.dart';
import '../widgets/op_widgets.dart';
import 'caixa_screen.dart' show kCategoriasCaixa;

/// Escolhe o arquivo XML e devolve o texto (substituível nos testes).
typedef EscolherXml = Future<String?> Function();

Future<String?> escolherXmlDoAparelho() async {
  final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['xml'], withData: true);
  final bytes = r?.files.single.bytes;
  return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
}

final escolherXmlProvider = Provider<EscolherXml>((ref) => escolherXmlDoAparelho);

/// Lê a chave pela câmera (substituível nos testes). Na web e onde não há
/// câmera, o botão fica oculto e vale a digitação.
typedef LerChave = Future<String?> Function(BuildContext context);
final lerChaveProvider = Provider<LerChave>((ref) => lerChaveDanfe);

/// Notas fiscais (L6): importa o XML ou digita/escaneia a chave de 44 dígitos,
/// revisa e confirma com vínculo ao caixa ou ao recebimento de ração.
class NfeScreen extends StatelessWidget {
  const NfeScreen({super.key, this.granjaId});

  final String? granjaId;

  @override
  Widget build(BuildContext context) {
    return ComGranjaSelecionada(
      granjaId: granjaId,
      icone: Icons.receipt_long_outlined,
      nivel: NivelEscrita.escrita,
      builder: (context, id) => NfeConteudo(key: ValueKey(id), granjaId: id),
    );
  }
}

class NfeConteudo extends ConsumerStatefulWidget {
  const NfeConteudo({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<NfeConteudo> createState() => _NfeState();
}

class _NfeState extends ConsumerState<NfeConteudo> {
  final _chave = TextEditingController();
  String? _erroChave;
  bool _enviando = false;

  @override
  void dispose() {
    _chave.dispose();
    super.dispose();
  }

  Future<void> _abrirRevisao(Map<String, dynamic> doc) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => RevisarNotaScreen(granjaId: widget.granjaId, nota: doc)),
    );
    ref.invalidate(notasProvider(widget.granjaId));
    if (ok == true && mounted) mostrarSnack(context, 'Nota confirmada.');
  }

  Future<void> _importarXml() async {
    final xml = await ref.read(escolherXmlProvider)();
    if (xml == null) return;
    setState(() => _enviando = true);
    try {
      final r = await ref.read(operacionalApiProvider).importarXml(widget.granjaId, xml);
      final doc = (r['documento'] as Map).cast<String, dynamic>();
      if (mounted) await _abrirRevisao(doc);
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _porChave() async {
    final chave = soDigitos(_chave.text);
    if (!chaveNfeValida(chave)) {
      setState(() => _erroChave = 'Chave inválida: são 44 dígitos e o último é o verificador.');
      return;
    }
    setState(() {
      _erroChave = null;
      _enviando = true;
    });
    try {
      final doc = await ref.read(operacionalApiProvider).notaPorChave(widget.granjaId, chave);
      _chave.clear();
      if (mounted) await _abrirRevisao(doc);
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _escanear() async {
    final c = await ref.read(lerChaveProvider)(context);
    if (c != null) setState(() => _chave.text = c);
  }

  @override
  Widget build(BuildContext context) {
    final notas = ref.watch(notasProvider(widget.granjaId));
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecaoCard(
        titulo: 'Importar nota',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OpBotao(key: const Key('nfe_importar_xml'), rotulo: 'Importar arquivo XML', icone: Icons.upload_file, carregando: _enviando, onPressed: _importarXml),
          const SizedBox(height: 16),
          FormFieldWidget(
            key: const Key('nfe_chave'),
            label: 'Chave de acesso (44 dígitos)',
            controller: _chave,
            keyboardType: TextInputType.number,
            error: _erroChave,
            helperText: 'Sem consultar a SEFAZ: o rascunho traz só o que a chave informa.',
            rightIcon: kIsWeb ? null : Icons.qr_code_scanner,
            onRightIconPress: kIsWeb ? null : _escanear,
          ),
          const SizedBox(height: 8),
          OpBotao(key: const Key('nfe_por_chave'), rotulo: 'Criar rascunho pela chave', icone: Icons.key, secundario: true, onPressed: _enviando ? null : _porChave),
        ]),
      ),
      const Text('O XML tem dado fiscal e pessoal e é guardado por 5 anos.', style: TextStyle(color: AppColors.gray700)),
      const SizedBox(height: 12),
      notas.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => AppErrorWidget(message: mensagemErro(e), onRetry: () => ref.invalidate(notasProvider(widget.granjaId))),
        data: (lista) => lista.isEmpty
            ? const EmptyState(icon: Icons.receipt_long_outlined, titulo: 'Nenhuma nota', descricao: 'Importe um XML ou digite a chave para começar.')
            : Column(children: [
                for (final n in lista)
                  Card(
                    key: Key('nota_${n['id']}'),
                    child: ListTile(
                      minTileHeight: 56,
                      leading: Icon(n['status'] == 'confirmado' ? Icons.check_circle : Icons.edit_note,
                          color: n['status'] == 'confirmado' ? AppColors.success : AppColors.warning),
                      title: Text('NF ${n['numero'] ?? '-'} - ${n['emitente_nome'] ?? 'emitente não informado'}'),
                      subtitle: Text('${n['status'] == 'confirmado' ? 'Confirmada' : 'Rascunho'} - ${fmtMoeda(n['valor_total'] == null ? null : numDe(n['valor_total']))}'),
                      trailing: n['status'] == 'confirmado' ? null : const Icon(Icons.chevron_right),
                      onTap: n['status'] == 'confirmado' ? null : () => _abrirRevisao(n),
                    ),
                  ),
              ]),
      ),
    ]);
  }
}

/// Revisão da nota com campos editáveis e vínculo.
class RevisarNotaScreen extends ConsumerStatefulWidget {
  const RevisarNotaScreen({super.key, required this.granjaId, required this.nota});

  final String granjaId;
  final Map<String, dynamic> nota;

  @override
  ConsumerState<RevisarNotaScreen> createState() => _RevisarState();
}

class _RevisarState extends ConsumerState<RevisarNotaScreen> {
  late final _numero = TextEditingController(text: '${widget.nota['numero'] ?? ''}');
  late final _valor = TextEditingController(
      text: widget.nota['valor_total'] == null ? '' : NumberUtils.formatInput(numDe(widget.nota['valor_total']), maxDecimals: 2));
  String _vinculo = 'nenhum';
  String _categoria = 'insumos';
  String? _lote;
  int _item = 0;
  bool _salvando = false;

  @override
  void dispose() {
    _numero.dispose();
    _valor.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _itens =>
      ((widget.nota['itens'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();

  Future<void> _confirmar() async {
    final valor = NumberUtils.parseDecimal(_valor.text);
    final comPeso = [for (var i = 0; i < _itens.length; i++) if (_itens[i]['peso_kg'] != null) i];
    final item = comPeso.contains(_item) || comPeso.isEmpty ? _item : comPeso.first;
    final corpo = <String, dynamic>{
      if (_numero.text.trim().isNotEmpty) 'numero': _numero.text.trim(),
      'valor_total': ?valor,
      if (_vinculo == 'caixa') 'vinculo': {'tipo': 'caixa', 'categoria': _categoria},
      if (_vinculo == 'recebimento_racao') 'vinculo': {'tipo': 'recebimento_racao', 'lote_id': _lote, 'item_indice': item},
    };
    if (_vinculo == 'recebimento_racao' && _lote == null) {
      mostrarSnack(context, 'Escolha o lote que recebeu a ração.', erro: true);
      return;
    }
    setState(() => _salvando = true);
    try {
      await ref.read(operacionalApiProvider).confirmarNota('${widget.nota['id']}', corpo);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final galpoes = ref.watch(galpoesLocaisProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    final nomes = {for (final g in galpoes.where((g) => g['granja_id'] == widget.granjaId)) '${g['id']}': '${g['nome']}'};
    final lotes = (ref.watch(registrosLotesProvider).valueOrNull ?? const <Map<String, dynamic>>[])
        .where((l) => nomes.containsKey('${l['galpao_id']}') && l['status'] == 'ativo')
        .toList();
    final itensPeso = [
      for (var i = 0; i < _itens.length; i++)
        if (_itens[i]['peso_kg'] != null) (i: i, rotulo: '${_itens[i]['descricao']} (${fmtDec(numDe(_itens[i]['peso_kg']), 0)} kg)'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Revisar nota')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SecaoCard(
          titulo: 'Dados da nota',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Chave: ${widget.nota['chave']}', key: const Key('nfe_rev_chave')),
            Text('Emitente: ${widget.nota['emitente_nome'] ?? '-'} (${widget.nota['emitente_cnpj'] ?? '-'})'),
            const SizedBox(height: 12),
            FormFieldWidget(key: const Key('nfe_rev_numero'), label: 'Número', controller: _numero),
            const SizedBox(height: 12),
            FormFieldWidget(
              key: const Key('nfe_rev_valor'),
              label: 'Valor total',
              suffix: 'R\$',
              controller: _valor,
              keyboardType: NumericInput.decimalKeyboard,
              inputFormatters: NumericInput.decimal(decimalDigits: 2),
            ),
          ]),
        ),
        if (_itens.isNotEmpty)
          SecaoCard(
            titulo: 'Itens',
            child: Column(children: [
              for (final it in _itens)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${it['descricao']}'),
                  subtitle: Text('${fmtDec(numDe(it['quantidade']), 2)} ${it['unidade']} - ${fmtMoeda(numDe(it['valor']))}'),
                ),
            ]),
          ),
        SecaoCard(
          titulo: 'Vínculo',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<String>(
              key: const Key('nfe_vinculo'),
              segments: const [
                ButtonSegment(value: 'nenhum', label: Text('Nenhum')),
                ButtonSegment(value: 'caixa', label: Text('Caixa')),
                ButtonSegment(value: 'recebimento_racao', label: Text('Ração')),
              ],
              selected: {_vinculo},
              onSelectionChanged: (s) => setState(() => _vinculo = s.first),
            ),
            if (_vinculo == 'caixa') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('nfe_categoria'),
                initialValue: _categoria,
                decoration: const InputDecoration(labelText: 'Categoria da despesa'),
                items: [
                  for (final e in kCategoriasCaixa.entries.where((e) => e.key != 'venda_cama_esterco'))
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _categoria = v ?? 'insumos'),
              ),
            ],
            if (_vinculo == 'recebimento_racao') ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('nfe_lote'),
                initialValue: _lote,
                decoration: const InputDecoration(labelText: 'Lote que recebeu'),
                items: [for (final l in lotes) DropdownMenuItem(value: '${l['id']}', child: Text('${nomes['${l['galpao_id']}']}'))],
                onChanged: (v) => setState(() => _lote = v),
              ),
              const SizedBox(height: 12),
              if (itensPeso.isEmpty)
                const Text('A nota não tem item em kg ou tonelada para virar recebimento.')
              else
                DropdownButtonFormField<int>(
                  key: const Key('nfe_item'),
                  initialValue: itensPeso.any((e) => e.i == _item) ? _item : itensPeso.first.i,
                  decoration: const InputDecoration(labelText: 'Item da nota'),
                  items: [for (final e in itensPeso) DropdownMenuItem(value: e.i, child: Text(e.rotulo, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => _item = v ?? 0),
                ),
            ],
          ]),
        ),
        OpBotao(key: const Key('nfe_confirmar'), rotulo: 'Confirmar nota', icone: Icons.check, carregando: _salvando, onPressed: _confirmar),
      ]),
    );
  }
}

final registrosLotesProvider = StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  return ref.watch(syncedRecordsProvider).watch(SyncEntity.lote);
});
