import '../../features/auth/presentation/providers/auth_provider.dart';

/// Regras de redirecionamento do app (função pura, testável). [FLT-004]
///
/// - Enquanto a sessão salva é verificada no boot (`initial`/`checking`),
///   toda rota vai para `/splash?from=<destino>`.
/// - Sem sessão, rota protegida vai para `/login?from=<destino>`.
/// - Com sessão, rotas públicas e o splash vão para `from` (se for um
///   caminho interno válido) ou para `/`.
/// - Rotas restritas por perfil voltam para `/`.
class RouteGuard {
  RouteGuard._();

  static const splash = '/splash';
  static const login = '/login';

  /// Link do e-mail de redefinicao de senha: abre sempre (com ou sem sessao,
  /// inclusive durante a verificacao do boot), sem perder o token da query.
  static const redefinirSenha = '/redefinir-senha';

  /// Link do convite enviado pelo técnico (`/convite/<token>`): abre sempre,
  /// com ou sem sessão, para o produtor criar a senha e aceitar os termos.
  static const convitePrefix = '/convite/';

  /// Rotas acessíveis sem login.
  static const publicRoutes = {'/login', '/register', '/forgot-password', '/terminal'};

  /// Prefixos de rota permitidos só para alguns perfis.
  static const Map<String, Set<String>> restrictedPrefixes = {
    '/produtores': {'tecnico'},
    '/tecnico': {'tecnico'},
    '/admin': {'admin'},
  };

  /// Retorna o destino do redirect, ou `null` para seguir.
  ///
  /// [location] é o caminho casado (`state.matchedLocation`) e [uri] a URI
  /// completa pedida (com query), usada para montar `from`.
  static String? redirect({
    required AuthState auth,
    required String location,
    required Uri uri,
  }) {
    if (location == redefinirSenha || location.startsWith(convitePrefix)) return null;
    final isPublic = publicRoutes.contains(location);
    final isSplash = location == splash;
    final checking =
        auth.status == AuthStatus.initial || auth.status == AuthStatus.checking;

    if (checking) {
      if (isSplash) return null;
      return _withFrom(splash, isPublic ? null : uri.toString());
    }

    final isAuthenticated = auth.status == AuthStatus.authenticated;

    if (!isAuthenticated) {
      if (isPublic) return null;
      final from = isSplash ? uri.queryParameters['from'] : uri.toString();
      return _withFrom(login, from);
    }

    if (isPublic || isSplash) {
      final from = sanitizeFrom(uri.queryParameters['from']);
      return from ?? '/';
    }

    if (!canAccess(auth.user?.tipo, location)) return '/';
    return null;
  }

  /// `true` se o perfil [tipo] pode abrir [location].
  static bool canAccess(String? tipo, String location) {
    for (final entry in restrictedPrefixes.entries) {
      if (location == entry.key || location.startsWith('${entry.key}/')) {
        return tipo != null && entry.value.contains(tipo);
      }
    }
    return true;
  }

  /// Aceita só caminhos internos (`/x`), nunca `//host` ou URL absoluta,
  /// nem rotas públicas/splash (evita loop).
  static String? sanitizeFrom(String? from) {
    if (from == null || from.isEmpty) return null;
    if (!from.startsWith('/') || from.startsWith('//')) return null;
    final path = Uri.tryParse(from)?.path ?? from;
    if (publicRoutes.contains(path) || path == splash) return null;
    return from;
  }

  static String _withFrom(String target, String? from) {
    final safe = sanitizeFrom(from);
    if (safe == null || safe == '/') return target;
    return Uri(path: target, queryParameters: {'from': safe}).toString();
  }
}
