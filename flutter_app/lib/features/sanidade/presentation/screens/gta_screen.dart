import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';

import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';

import '../../data/sanidade_p2e_api.dart';
import '../../domain/entities/sanidade_models.dart';
import '../providers/sanidade_p2e_provider.dart';
import '../widgets/seletores.dart';

String _fmt(DateTime? d) => d == null ? '-' : DateFormat('dd/MM/yyyy').format(d);

String _erro(Object e) {
  if (e is ServerException) return e.message;
  if (e is NetworkException) return e.message;
  return 'Erro inesperado. Tente novamente.';
}

/// GTA do lote: resumo, carencia na data de abate (D26) e emissao.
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

/// Conteudo da tela de GTA para um lote ja escolhido.
class GtaConteudo extends ConsumerWidget {
  const GtaConteudo({super.key, required this.loteId});

  final String loteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumo = ref.watch(gtaResumoProvider(loteId));
    return resumo.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => AppErrorWidget(
        message: _erro(e),
        onRetry: () => ref.invalidate(gtaResumoProvider(loteId)),
      ),
      data: (r) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(gtaResumoProvider(loteId)),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _ResumoCard(resumo: r),
            if (r.emCarencia) ...[
              const SizedBox(height: 12),
              _CarenciaCard(medicamentos: r.carencia),
            ],
            const SizedBox(height: 12),
            Semantics(
              button: true,
              label: 'Emitir GTA do lote',
              child: FilledButton.icon(
                key: const Key('gta_emitir'),
                onPressed: () async {
                  final emitida = await showDialog<bool>(
                    context: context,
                    builder: (_) => EmitirGtaDialog(loteId: loteId, resumo: r),
                  );
                  if (emitida == true) ref.invalidate(gtaResumoProvider(loteId));
                },
                icon: const Icon(Icons.add),
                label: const Text('Emitir GTA'),
              ),
            ),
            const SizedBox(height: 16),
            Text('GTAs emitidas',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (r.gtas.isEmpty)
              const Text('Nenhuma GTA emitida para este lote.',
                  key: Key('gta_vazia'))
            else
              for (final g in r.gtas) _GtaTile(gta: g, loteId: loteId),
          ],
        ),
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
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(resumo.galpao,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Aves alojadas: ${NumberUtils.formatInt(resumo.avesAlojadas)}'),
            Text('Aves vivas: ${NumberUtils.formatInt(resumo.avesVivas)}',
                key: const Key('gta_aves_vivas')),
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
            Row(children: [
              Icon(Icons.warning_amber_rounded, color: AppColors.danger),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Lote em carência na data de abate',
                    style: TextStyle(
                        fontWeight: FontWeight.bold, color: AppColors.danger)),
              ),
            ]),
            const SizedBox(height: 8),
            for (final m in medicamentos) Text('- ${m.resumo}'),
            const SizedBox(height: 8),
            const Text(
                'Emitir a GTA agora exige uma justificativa, que fica registrada.'),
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
      await service.compartilhar(pdf, texto: 'GTA - ${gta.destino}');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_erro(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.description_outlined),
        title: Text('${gta.destino} - ${NumberUtils.formatInt(gta.quantidade)} aves'),
        subtitle: Text(
            '${gta.finalidade} | emitida em ${_fmt(gta.dataEmissao)} | abate ${_fmt(gta.dataAbate)}'
            '${gta.numero != null ? ' | n. ${gta.numero}' : ''}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (gta.emitidaEmCarencia)
              Tooltip(
                message: gta.justificativaCarencia!,
                child: Chip(
                  label: const Text('Em carência'),
                  backgroundColor: AppColors.warningLight,
                ),
              ),
            IconButton(
              key: Key('gta_compartilhar_${gta.id}'),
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

/// Formulario de emissao. Se o servidor bloquear por carencia, pede a
/// justificativa e reenvia.
class EmitirGtaDialog extends ConsumerStatefulWidget {
  const EmitirGtaDialog({super.key, required this.loteId, required this.resumo});

  final String loteId;
  final GtaResumo resumo;

  @override
  ConsumerState<EmitirGtaDialog> createState() => _EmitirGtaDialogState();
}

class _EmitirGtaDialogState extends ConsumerState<EmitirGtaDialog> {
  final _origem = TextEditingController();
  final _destino = TextEditingController();
  final _finalidade = TextEditingController(text: 'Abate');
  final _quantidade = TextEditingController();
  final _certificado = TextEditingController();
  final _justificativa = TextEditingController();
  late DateTime _abate;
  bool _enviando = false;
  String? _erroGeral;
  List<MedicamentoCarencia>? _bloqueio;

  @override
  void initState() {
    super.initState();
    _abate = widget.resumo.dataPrevistaAbate ?? DateTime.now();
    _quantidade.text = widget.resumo.avesVivas.toString();
  }

  @override
  void dispose() {
    for (final c in [_origem, _destino, _finalidade, _quantidade, _certificado, _justificativa]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _valido =>
      _origem.text.trim().isNotEmpty &&
      _destino.text.trim().isNotEmpty &&
      _finalidade.text.trim().isNotEmpty &&
      (int.tryParse(_quantidade.text.trim()) ?? 0) > 0 &&
      (_bloqueio == null || _justificativa.text.trim().isNotEmpty);

  Future<void> _escolherData() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _abate,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d != null) setState(() => _abate = d);
  }

  Future<void> _emitir() async {
    setState(() {
      _enviando = true;
      _erroGeral = null;
    });
    final just = _justificativa.text.trim();
    try {
      await ref.read(sanidadeP2eApiProvider).emitirGta(widget.loteId, {
        'origem': _origem.text.trim(),
        'destino': _destino.text.trim(),
        'finalidade': _finalidade.text.trim(),
        'quantidade': int.parse(_quantidade.text.trim()),
        'data_abate': DateFormat('yyyy-MM-dd').format(_abate),
        if (_certificado.text.trim().isNotEmpty)
          'certificado_sanitario': _certificado.text.trim(),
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
      {TextInputType? teclado, int? maxLinhas}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: Key(chave),
        controller: c,
        keyboardType: teclado,
        maxLines: maxLinhas ?? 1,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: rotulo, border: const OutlineInputBorder()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Emitir GTA'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _campo('gta_origem', 'Origem', _origem),
              _campo('gta_destino', 'Destino', _destino),
              _campo('gta_finalidade', 'Finalidade', _finalidade),
              _campo('gta_quantidade', 'Quantidade de aves', _quantidade,
                  teclado: TextInputType.number),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton.icon(
                  key: const Key('gta_data_abate'),
                  onPressed: _escolherData,
                  icon: const Icon(Icons.event),
                  label: Text('Data de abate: ${_fmt(_abate)}'),
                ),
              ),
              _campo('gta_certificado', 'Certificado sanitário (opcional)', _certificado),
              if (_bloqueio != null) ...[
                Container(
                  key: const Key('gta_bloqueio'),
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Medicamento em carência na data de abate:',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      for (final m in _bloqueio!) Text('- ${m.resumo}'),
                    ],
                  ),
                ),
                _campo('gta_justificativa', 'Justificativa para emitir mesmo assim',
                    _justificativa, maxLinhas: 3),
              ],
              if (_erroGeral != null)
                Text(_erroGeral!,
                    key: const Key('gta_erro'),
                    style: TextStyle(color: AppColors.danger)),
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
          onPressed: _enviando || !_valido ? null : _emitir,
          child: Text(_bloqueio == null ? 'Emitir' : 'Emitir com justificativa'),
        ),
      ],
    );
  }
}
