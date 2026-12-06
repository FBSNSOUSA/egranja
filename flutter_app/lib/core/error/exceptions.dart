// Exceções do eGranja.
//
// Cada exceção carrega um [code] legível por máquina (o `error.code` da API,
// quando houver) e uma [message] amigável em pt-BR para o usuário.

/// Erro devolvido pelo servidor (HTTP 4xx/5xx ou resposta inesperada).
class ServerException implements Exception {
  final String code;
  final String message;

  /// Status HTTP, quando houve resposta.
  final int? statusCode;

  /// `error.details` da API (objeto JSON livre).
  final Map<String, dynamic> details;

  const ServerException({
    this.code = 'SERVER_ERROR',
    this.message = 'Erro interno do servidor. Tente novamente mais tarde.',
    this.statusCode,
    this.details = const {},
  });

  @override
  String toString() => 'ServerException($code: $message)';
}

/// Erro de cache/armazenamento local.
class CacheException implements Exception {
  final String code;
  final String message;

  const CacheException({
    this.code = 'CACHE_ERROR',
    this.message = 'Erro ao acessar dados locais.',
  });

  @override
  String toString() => 'CacheException($code: $message)';
}

/// Erro de rede (sem conexão, timeout).
///
/// [code] é `NETWORK_ERROR` quando não houve conexão e `TIMEOUT` quando a
/// requisição saiu mas a resposta não chegou (o servidor pode ter gravado).
class NetworkException implements Exception {
  final String code;
  final String message;

  const NetworkException({
    this.code = 'NETWORK_ERROR',
    this.message =
        'Sem conexão com a internet. Verifique sua conexão e tente novamente.',
  });

  @override
  String toString() => 'NetworkException($code: $message)';
}

/// Erro de autenticação (401, sessão expirada).
class AuthException implements Exception {
  final String code;
  final String message;

  const AuthException({
    this.code = 'AUTH_ERROR',
    this.message = 'Erro de autenticação.',
  });

  @override
  String toString() => 'AuthException($code: $message)';
}

/// Mensagem usada quando uma gravação falha por falta de conexão.
///
/// Enquanto a fila offline (P2-B) não existir, o registro **não** é salvo e
/// o usuário precisa saber disso. [SYNC-001, UX-002]
const String kMsgNaoSalvoSemConexao =
    'Sem conexão: o registro NÃO foi salvo. Tente novamente quando houver sinal.';

/// Texto amigável (pt-BR) para qualquer erro mostrado ao usuário.
///
/// Nunca devolve `toString()` cru de exceção (DioException, TypeError, etc.):
/// exceções do app trazem [message]; as demais viram uma frase genérica.
String mensagemDoErro(Object? erro) {
  if (erro is ServerException) return erro.message;
  if (erro is NetworkException) return erro.message;
  if (erro is AuthException) return erro.message;
  if (erro is CacheException) return erro.message;
  // `Exception('mensagem em pt-BR')` lancada pelos repositorios
  if (erro is Exception) {
    final t = erro.toString();
    if (t.startsWith('Exception: ') && !_textoTecnico.hasMatch(t)) return t.substring('Exception: '.length);
  }
  return 'Ocorreu um erro inesperado. Tente novamente.';
}

final _textoTecnico = RegExp(r'DioException|SocketException|TypeError|Null check|XMLHttpRequest|ClientException|FormatException|StackTrace|status code', caseSensitive: false);

/// Mensagem para falha ao carregar dados de um lote: acesso negado ou lote de
/// outra conta (403/404) vira um aviso claro; o resto usa a [padrao] da tela.
String mensagemAoCarregar(Object? erro, String padrao) {
  if (erro is ServerException && (erro.statusCode == 403 || erro.statusCode == 404)) {
    return 'Você não tem acesso a este lote.';
  }
  return padrao;
}
