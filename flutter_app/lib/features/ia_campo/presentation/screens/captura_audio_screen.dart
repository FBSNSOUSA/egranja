import 'package:egranja_flutter/core/error/exceptions.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:uuid/uuid.dart';

import 'package:egranja_flutter/features/chat/presentation/utils/temp_audio.dart';

import '../../domain/ia_campo_models.dart';
import '../providers/ia_campo_providers.dart';
import '../widgets/ia_campo_widgets.dart';

/// Regras da gravação guiada (30 a 60 s).
abstract final class GravacaoGuiada {
  static const minimoS = 30;
  static const maximoS = 60;

  /// Perfil de análise: WAV PCM 16 kHz mono, sem AGC nem supressão de ruído
  /// do sistema (IA-006: o processamento do SO apaga tosses e muda as bandas).
  static const config = RecordConfig(
    encoder: AudioEncoder.wav,
    sampleRate: 16000,
    numChannels: 1,
    autoGain: false,
    echoCancel: false,
    noiseSuppress: false,
  );

  static bool podeEncerrar(int segundos) => segundos >= minimoS;
  static bool deveParar(int segundos) => segundos >= maximoS;
}

const checklistAudio = [
  'Estou parado no centro do galpão, a 1 a 1,5 m do chão',
  'Ninguém está falando perto (vozes são descartadas)',
  'Ventilação no estado normal do horário',
  'Sem máquina ligada perto (trator, gerador, lavadora)',
];

/// Captura guiada de 30 a 60 s do som do galpão.
class CapturaAudioScreen extends ConsumerStatefulWidget {
  final String loteId;
  final AudioRecorder? gravador;

  const CapturaAudioScreen({super.key, required this.loteId, this.gravador});

  @override
  ConsumerState<CapturaAudioScreen> createState() => _CapturaAudioScreenState();
}

class _CapturaAudioScreenState extends ConsumerState<CapturaAudioScreen> {
  late final AudioRecorder _rec = widget.gravador ?? AudioRecorder();
  final _marcados = List<bool>.filled(checklistAudio.length, false);
  String _ventilacao = 'normal';
  bool _gravando = false;
  bool _enviando = false;
  int _segundos = 0;
  String? _caminho;
  Timer? _timer;
  final _id = const Uuid().v4();

  bool get _checklistOk => _marcados.every((m) => m);

  @override
  void dispose() {
    _timer?.cancel();
    _rec.dispose();
    super.dispose();
  }

  Future<void> _iniciar() async {
    if (!await garantirConsentimentoAudioImagem(context, ref)) return;
    if (!await _rec.hasPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Permita o uso do microfone para gravar.')));
      }
      return;
    }
    final base = await caminhoAudioTemporario();
    await _rec.start(GravacaoGuiada.config, path: base.replaceAll('.m4a', '.wav'));
    setState(() {
      _gravando = true;
      _segundos = 0;
      _caminho = null;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _segundos++);
      if (GravacaoGuiada.deveParar(_segundos)) _parar();
    });
  }

  Future<void> _parar() async {
    _timer?.cancel();
    final p = await _rec.stop();
    if (!mounted) return;
    setState(() {
      _gravando = false;
      _caminho = p;
    });
  }

  Future<void> _enviar() async {
    final p = _caminho;
    if (p == null) return;
    setState(() => _enviando = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await XFile(p).readAsBytes();
      final c = await ref.read(iaCampoApiProvider).enviarCaptura(
            loteId: widget.loteId,
            id: _id,
            tipo: TipoCaptura.som,
            bytes: bytes,
            contentType: 'audio/wav',
            fileName: 'galpao.wav',
            metadados: {'ventilacao': _ventilacao, 'duracao_s': _segundos},
          );
      apagarAudioTemporario(p);
      ref.invalidate(iaCampoResumoProvider(widget.loteId));
      messenger.showSnackBar(SnackBar(content: Text(c.aviso ?? 'Áudio enviado. Se houver voz, o trecho será descartado.')));
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível enviar: ${mensagemDoErro(e)}')));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final restante = GravacaoGuiada.maximoS - _segundos;
    return Scaffold(
      appBar: AppBar(title: const Text('Som do galpão (Beta)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Align(alignment: Alignment.centerLeft, child: SeloBeta()),
          const SizedBox(height: 8),
          for (var i = 0; i < checklistAudio.length; i++)
            CheckboxListTile(
              key: Key('check_audio_$i'),
              contentPadding: EdgeInsets.zero,
              value: _marcados[i],
              title: Text(checklistAudio[i]),
              onChanged: _gravando ? null : (v) => setState(() => _marcados[i] = v ?? false),
            ),
          DropdownButtonFormField<String>(
            key: const Key('campo_ventilacao'),
            initialValue: _ventilacao,
            decoration: const InputDecoration(labelText: 'Ventilação e nebulização agora'),
            items: const [
              DropdownMenuItem(value: 'normal', child: Text('Normal do horário')),
              DropdownMenuItem(value: 'exaustores_ligados', child: Text('Exaustores ligados')),
              DropdownMenuItem(value: 'nebulizacao', child: Text('Nebulização ligada')),
              DropdownMenuItem(value: 'desligada', child: Text('Tudo desligado')),
            ],
            onChanged: _gravando ? null : (v) => setState(() => _ventilacao = v ?? 'normal'),
          ),
          const SizedBox(height: 24),
          Center(
            child: Semantics(
              label: _gravando ? 'Gravando, $_segundos segundos' : 'Pronto para gravar',
              child: Text(
                _gravando ? '$_segundos s (faltam $restante s)' : (_caminho != null ? 'Gravado: $_segundos s' : '30 a 60 s'),
                key: const Key('contador_audio'),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 72,
            child: FilledButton.icon(
              key: const Key('btn_gravar_audio'),
              icon: Icon(_gravando ? Icons.stop : Icons.mic, size: 32),
              label: Text(_gravando
                  ? (GravacaoGuiada.podeEncerrar(_segundos) ? 'Encerrar' : 'Gravando… (mínimo 30 s)')
                  : 'Gravar'),
              onPressed: _gravando
                  ? (GravacaoGuiada.podeEncerrar(_segundos) ? _parar : null)
                  : (_checklistOk && !_enviando ? _iniciar : null),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              key: const Key('btn_enviar_audio'),
              icon: const Icon(Icons.cloud_upload),
              label: const Text('Enviar para análise'),
              onPressed: _caminho == null || _gravando || _enviando ? null : _enviar,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Vozes humanas são detectadas no servidor e descartadas antes da análise. '
            'Se houver voz, o áudio original é apagado.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
