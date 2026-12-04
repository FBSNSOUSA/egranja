import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Caminho para gravar o audio (m4a) no diretorio temporario.
Future<String> caminhoAudioTemporario() async {
  final dir = await getTemporaryDirectory();
  return '${dir.path}/egranja_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
}

/// Apaga o arquivo temporario (ignora falhas).
void apagarAudioTemporario(String? path) {
  if (path == null || path.isEmpty) return;
  try {
    File(path).deleteSync();
  } catch (_) {}
}
