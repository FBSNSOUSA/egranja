/// Plataformas sem Notification API do navegador.
bool get notificacaoLocalSuportada => false;

Future<bool> pedirPermissaoNotificacao() async => false;

/// Sem efeito fora da web.
void mostrarNotificacaoLocal(String titulo, String corpo) {}
