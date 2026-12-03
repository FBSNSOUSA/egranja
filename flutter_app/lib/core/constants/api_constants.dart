import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        defaultTargetPlatform,
        kIsWeb,
        kReleaseMode,
        visibleForTesting;

/// Constantes de configuração da API eGranja. [FLT-007]
///
/// A URL da API vem de `--dart-define=API_BASE_URL=https://.../api/v1`.
/// Sem a variável, o padrão depende da plataforma:
///
/// - **Web**: a mesma origem da página + `/api/v1` (o nginx do compose faz
///   proxy de `/api` para o backend).
/// - **Android (debug/profile)**: `http://10.0.2.2:8080/api/v1` (emulador).
/// - **iOS e desktop (debug/profile)**: `http://localhost:8080/api/v1`.
/// - **Mobile em release**: `API_BASE_URL` é obrigatória e precisa ser HTTPS;
///   [validate] falha no boot se não for.
///
/// `WS_URL` é opcional; por padrão deriva da URL da API (`http→ws`,
/// `https→wss`, caminho `/ws`).
class ApiConstants {
  ApiConstants._();

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _envWsUrl = String.fromEnvironment('WS_URL');

  /// URL base da API REST.
  static String get baseUrl => resolveBaseUrl(
        envValue: _envBaseUrl,
        isWeb: kIsWeb,
        platform: defaultTargetPlatform,
        webOrigin: kIsWeb ? Uri.base.origin : null,
      );

  /// URL base do WebSocket.
  static String get wsUrl {
    if (_envWsUrl.isNotEmpty) return _envWsUrl;
    return deriveWsUrl(baseUrl);
  }

  /// Valida a configuração no boot. Lança [StateError] em release mobile
  /// sem `API_BASE_URL` ou com URL sem HTTPS.
  static void validate() {
    validateConfig(
      envValue: _envBaseUrl,
      isWeb: kIsWeb,
      isRelease: kReleaseMode,
    );
  }

  /// Resolve a URL base (função pura, testável).
  @visibleForTesting
  static String resolveBaseUrl({
    required String envValue,
    required bool isWeb,
    required TargetPlatform platform,
    String? webOrigin,
  }) {
    if (envValue.isNotEmpty) return _stripTrailingSlash(envValue);
    if (isWeb) {
      final origin = (webOrigin == null || webOrigin.isEmpty)
          ? 'http://localhost:8080'
          : webOrigin;
      return '${_stripTrailingSlash(origin)}/api/v1';
    }
    if (platform == TargetPlatform.android) {
      return 'http://10.0.2.2:8080/api/v1';
    }
    return 'http://localhost:8080/api/v1';
  }

  /// Regras de validação (função pura, testável).
  @visibleForTesting
  static void validateConfig({
    required String envValue,
    required bool isWeb,
    required bool isRelease,
  }) {
    if (!isRelease || isWeb) return;
    if (envValue.isEmpty) {
      throw StateError(
        'API_BASE_URL não definida. Compile o release com '
        '--dart-define=API_BASE_URL=https://seu-servidor/api/v1',
      );
    }
    if (!envValue.startsWith('https://')) {
      throw StateError('API_BASE_URL precisa usar HTTPS em release.');
    }
  }

  /// Deriva a URL do WebSocket a partir da URL da API.
  @visibleForTesting
  static String deriveWsUrl(String apiBaseUrl) {
    final uri = Uri.parse(apiBaseUrl);
    final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
    return uri.replace(scheme: scheme, path: '/ws').toString();
  }

  static String _stripTrailingSlash(String v) =>
      v.endsWith('/') ? v.substring(0, v.length - 1) : v;

  /// Timeout para estabelecer conexão HTTP.
  static const Duration connectTimeout = Duration(seconds: 30);

  /// Timeout para receber resposta HTTP.
  static const Duration receiveTimeout = Duration(seconds: 30);

  /// Timeout para upload de arquivos.
  static const Duration uploadTimeout = Duration(seconds: 60);
}

