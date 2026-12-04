import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';

import '../../domain/entities/sanidade_models.dart';
import '../providers/sanidade_p2e_provider.dart';
import '../widgets/seletores.dart';

String _erro(Object e) {
  if (e is ServerException) return e.message;
  if (e is NetworkException) return e.message;
  return 'Erro inesperado. Tente novamente.';
}

/// Biosseguridade da granja: checklist com score e historico.
class BiosseguridadeScreen extends StatelessWidget {
  const BiosseguridadeScreen({super.key, this.granjaId});

  final String? granjaId;

  @override
  Widget build(BuildContext context) {
    return ComGranjaSelecionada(
      granjaId: granjaId,
      builder: (context, id) =>
          BiosseguridadeConteudo(key: ValueKey(id), granjaId: id),
    );
  }
}

/// Conteudo da tela para uma granja ja escolhida.
class BiosseguridadeConteudo extends ConsumerStatefulWidget {
  const BiosseguridadeConteudo({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<BiosseguridadeConteudo> createState() =>
      _BiosseguridadeConteudoState();
}

class _BiosseguridadeConteudoState extends ConsumerState<BiosseguridadeConteudo> {
  final Map<String, bool> _respostas = {};
  final Map<String, List<String>> _fotos = {}; // codigo -> midia_ids
  String? _enviandoFoto;
  bool _enviando = false;

  void _snack(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _registrar(List<ItemBiosseguranca> itens) async {
    setState(() => _enviando = true);
    try {
      final r = await ref.read(sanidadeP2eApiProvider).registrarBiosseguranca(
        widget.granjaId,
        data: DateFormat('yyyy-MM-dd').format(DateTime.now()),
        respostas: {for (final i in itens) i.codigo: _respostas[i.codigo] ?? false},
        fotos: _fotos,
      );
      ref.invalidate(biosseguridadeProvider(widget.granjaId));
      if (mounted) {
        setState(() {
          _respostas.clear();
          _fotos.clear();
        });
        _snack('Checklist registrado. Score: ${r.score.toStringAsFixed(0)}%');
      }
    } catch (e) {
      if (mounted) _snack(_erro(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Anexa uma foto ao item (midia da granja; guarda-se o midia_id).
  Future<void> _anexarFoto(String codigo) async {
    final xFile = await ImagePicker().pickImage(
        source: ImageSource.camera, maxWidth: 1280, maxHeight: 1280, imageQuality: 80);
    if (xFile == null || !mounted) return;
    setState(() => _enviandoFoto = codigo);
    try {
      final midia = await ref.read(mediaUploadHelperProvider).enviarXFile(
            xFile,
            granjaId: widget.granjaId,
            contexto: MidiaContexto.biosseguranca,
          );
      if (mounted) setState(() => (_fotos[codigo] ??= []).add(midia.id));
    } catch (e) {
      if (mounted) _snack(_erro(e));
    } finally {
      if (mounted) setState(() => _enviandoFoto = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final itens = ref.watch(itensBiosseguridadeProvider);
    final historico = ref.watch(biosseguridadeProvider(widget.granjaId));
    final theme = Theme.of(context);

    return itens.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => AppErrorWidget(
        message: _erro(e),
        onRetry: () => ref.invalidate(itensBiosseguridadeProvider),
      ),
      data: (lista) {
        final conformes = lista.where((i) => _respostas[i.codigo] == true).length;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Novo checklist',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Marque o que esta em conformidade hoje.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: AppColors.textSecondary)),
            for (final i in lista)
              CheckboxListTile(
                key: Key('bio_${i.codigo}'),
                title: Text(i.descricao),
                value: _respostas[i.codigo] ?? false,
                onChanged: (v) => setState(() => _respostas[i.codigo] = v ?? false),
                secondary: _enviandoFoto == i.codigo
                    ? const SizedBox(
                        width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    : IconButton(
                        key: Key('bio_foto_${i.codigo}'),
                        tooltip: 'Anexar foto',
                        icon: Badge(
                          isLabelVisible: (_fotos[i.codigo] ?? const []).isNotEmpty,
                          label: Text('${(_fotos[i.codigo] ?? const []).length}'),
                          child: const Icon(Icons.photo_camera_outlined),
                        ),
                        onPressed: _enviandoFoto != null ? null : () => _anexarFoto(i.codigo),
                      ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('Em conformidade: $conformes de ${lista.length}',
                  key: const Key('bio_contagem'),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            Semantics(
              button: true,
              label: 'Registrar checklist de biosseguridade',
              child: FilledButton(
                key: const Key('bio_registrar'),
                onPressed: _enviando ? null : () => _registrar(lista),
                child: const Text('Registrar checklist'),
              ),
            ),
            const SizedBox(height: 24),
            Text('Historico',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            historico.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Text(_erro(e)),
              data: (h) => h.isEmpty
                  ? const Text('Nenhum checklist registrado.', key: Key('bio_vazio'))
                  : Column(children: [
                      for (final c in h)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.fact_check_outlined),
                            title: Text(
                                c.data == null ? '-' : DateFormat('dd/MM/yyyy').format(c.data!)),
                            subtitle: Text('${c.conformes} de ${c.total} itens em conformidade'),
                            trailing: Text('${c.score.toStringAsFixed(0)}%',
                                key: Key('bio_score_${c.id}'),
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.bold)),
                          ),
                        ),
                    ]),
            ),
          ],
        );
      },
    );
  }
}
