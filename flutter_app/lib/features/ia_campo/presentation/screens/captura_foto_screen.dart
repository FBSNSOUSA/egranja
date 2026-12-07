import 'package:egranja_flutter/core/error/exceptions.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import 'package:egranja_flutter/core/utils/media_upload_helper.dart';

import '../../domain/ia_campo_models.dart';
import '../providers/ia_campo_providers.dart';
import '../widgets/ia_campo_widgets.dart';

/// Regiões da grade 3 × 2 do galpão (mapa de cama por região).
const regioesGalpao = {
  'frente-esq': 'Frente, esquerda',
  'frente-dir': 'Frente, direita',
  'meio-esq': 'Meio, esquerda',
  'meio-dir': 'Meio, direita',
  'fundo-esq': 'Fundo, esquerda',
  'fundo-dir': 'Fundo, direita',
};

/// Instruções da captura guiada de cada tipo.
List<String> instrucoesFoto(String tipo) => tipo == TipoCaptura.peso
    ? const [
        'Coloque o marcador de referência impresso (quadrado de 20 cm) no chão, entre as aves.',
        'Segure o celular na horizontal, com a câmera apontada para baixo, a uns 1,7 m do chão (braço estendido).',
        'O marcador e pelo menos 5 aves inteiras precisam aparecer na foto.',
        'Sem flash e sem sombra forte sobre as aves.',
      ]
    : const [
        'Fique a cerca de 1 m da cama, celular apontado para baixo.',
        'Sem flash direto: reflexo em cama úmida engana a análise.',
        'Uma foto por região do galpão (grade 3 × 2).',
        'Opcional: faça o teste do punho e dê o seu escore de 0 a 4.',
      ];

/// Captura guiada de foto da cama ou das aves (peso).
class CapturaFotoScreen extends ConsumerStatefulWidget {
  final String loteId;
  final String tipo;
  final ImagePicker? picker;

  const CapturaFotoScreen({super.key, required this.loteId, required this.tipo, this.picker});

  @override
  ConsumerState<CapturaFotoScreen> createState() => _CapturaFotoScreenState();
}

class _CapturaFotoScreenState extends ConsumerState<CapturaFotoScreen> {
  Uint8List? _bytes;
  String _contentType = 'image/jpeg';
  String? _regiao;
  double? _escore;
  bool _enviando = false;
  final _id = const Uuid().v4();

  bool get _cama => widget.tipo == TipoCaptura.cama;

  Future<void> _tirarFoto() async {
    if (!await garantirConsentimentoAudioImagem(context, ref)) return;
    final picker = widget.picker ?? ImagePicker();
    // Sem recompressão nem redimensionamento: a medição de área depende disso.
    final foto = await picker.pickImage(source: ImageSource.camera, imageQuality: 100);
    if (foto == null) return;
    final bytes = await foto.readAsBytes();
    setState(() {
      _bytes = bytes;
      _contentType = foto.mimeType ?? MediaUploadHelper.tipoPorNome(foto.name);
    });
  }

  Future<void> _enviar() async {
    final bytes = _bytes;
    if (bytes == null) return;
    setState(() => _enviando = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final c = await ref.read(iaCampoApiProvider).enviarCaptura(
            loteId: widget.loteId,
            id: _id,
            tipo: widget.tipo,
            bytes: bytes,
            contentType: _contentType,
            fileName: 'captura.jpg',
            regiao: _regiao,
            escoreManual: _cama ? _escore : null,
          );
      ref.invalidate(iaCampoResumoProvider(widget.loteId));
      messenger.showSnackBar(SnackBar(content: Text(c.aviso ?? 'Foto enviada. A análise aparece em instantes ($seloBeta).')));
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível enviar: ${mensagemDoErro(e)}')));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_cama ? 'Foto da cama (Beta)' : 'Foto para peso (Beta)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Align(alignment: Alignment.centerLeft, child: SeloBeta()),
          const SizedBox(height: 8),
          for (final (i, t) in instrucoesFoto(widget.tipo).indexed)
            ListTile(
              key: Key('instrucao_foto_$i'),
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
              title: Text(t),
            ),
          if (_cama) ...[
            DropdownButtonFormField<String>(
              key: const Key('campo_regiao'),
              initialValue: _regiao,
              decoration: const InputDecoration(labelText: 'Região do galpão'),
              items: [
                for (final e in regioesGalpao.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _regiao = v),
            ),
            const SizedBox(height: 12),
            const Text('Seu escore (opcional): 0 seca e solta … 4 emplastada'),
            Wrap(spacing: 8, children: [
              for (var i = 0; i <= 4; i++)
                Semantics(
                  label: 'Escore manual $i',
                  child: ChoiceChip(
                    key: Key('chip_escore_$i'),
                    label: Text('$i'),
                    selected: _escore == i.toDouble(),
                    onSelected: (s) => setState(() => _escore = s ? i.toDouble() : null),
                  ),
                ),
            ]),
          ],
          const SizedBox(height: 16),
          if (_bytes != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(_bytes!, key: const Key('preview_foto'), height: 220, fit: BoxFit.cover),
            ),
          const SizedBox(height: 16),
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              key: const Key('btn_tirar_foto'),
              icon: const Icon(Icons.photo_camera),
              label: Text(_bytes == null ? 'Tirar foto' : 'Tirar outra'),
              onPressed: _enviando ? null : _tirarFoto,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              key: const Key('btn_enviar_captura'),
              icon: _enviando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.cloud_upload),
              label: const Text('Enviar para análise'),
              onPressed: _bytes == null || _enviando ? null : _enviar,
            ),
          ),
        ],
      ),
    );
  }
}
