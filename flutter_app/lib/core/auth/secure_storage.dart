import 'secure_storage_native.dart' if (dart.library.js_interop) 'secure_storage_web.dart'
    as platform_storage;

/// Armazenamento da sessão (tokens JWT e usuário logado).
///
/// No mobile usa FlutterSecureStorage (Keychain/Keystore). Na web usa
/// localStorage, sem criptografia no cliente (ver FLT-008).
class SecureStorage {
  static const String accessTokenKey = 'egranja_access_token';
  static const String refreshTokenKey = 'egranja_refresh_token';
  static const String userKey = 'egranja_user';

  Future<void> saveAccessToken(String token) async {
    await platform_storage.write(key: accessTokenKey, value: token);
  }

  Future<String?> getAccessToken() async {
    return platform_storage.read(key: accessTokenKey);
  }

  Future<void> saveRefreshToken(String token) async {
    await platform_storage.write(key: refreshTokenKey, value: token);
  }

  Future<String?> getRefreshToken() async {
    return platform_storage.read(key: refreshTokenKey);
  }

  /// Salva o JSON do usuário logado (permite abrir o app sem rede).
  Future<void> saveUser(String userJson) async {
    await platform_storage.write(key: userKey, value: userJson);
  }

  Future<String?> getUser() async {
    return platform_storage.read(key: userKey);
  }

  // ── Modo terminal (L7) ────────────────────────────────────────────────
  // A chave do dispositivo e o contexto do galpão sobrevivem ao logout: o
  // tablet continua cadastrado quando o operador sai.
  static const String terminalKeyKey = 'egranja_terminal_key';
  static const String terminalContextKey = 'egranja_terminal_ctx';

  Future<void> saveTerminalKey(String key) => platform_storage.write(key: terminalKeyKey, value: key);

  Future<String?> getTerminalKey() => platform_storage.read(key: terminalKeyKey);

  Future<void> clearTerminalKey() async {
    await platform_storage.delete(key: terminalKeyKey);
    await platform_storage.delete(key: terminalContextKey);
  }

  Future<void> saveTerminalContext(String json) => platform_storage.write(key: terminalContextKey, value: json);

  Future<String?> getTerminalContext() => platform_storage.read(key: terminalContextKey);

  /// Apaga toda a sessão: tokens e usuário.
  Future<void> clearTokens() async {
    await Future.wait([
      platform_storage.delete(key: accessTokenKey),
      platform_storage.delete(key: refreshTokenKey),
      platform_storage.delete(key: userKey),
    ]);
  }
}
