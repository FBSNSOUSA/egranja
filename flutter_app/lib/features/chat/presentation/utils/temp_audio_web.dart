/// Na web o `record` grava num blob: o caminho e ignorado.
Future<String> caminhoAudioTemporario() async => '';

/// Na web nao ha arquivo para apagar (o blob e liberado pelo navegador).
void apagarAudioTemporario(String? path) {}
