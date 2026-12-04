import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../constants/api_constants.dart';
import '../error/exceptions.dart';
import '../network/api_response.dart';
import 'secure_storage.dart';

/// Dados do usuário autenticado.
class User {
  final String id;
  final String login;
  final String nome;
  final String tipo; // 'produtor', 'tecnico' ou 'admin'
  final bool ativo;
  final String email;
  final String telefone;
  final String fotoUrl;

  const User({
    required this.id,
    this.login = '',
    required this.nome,
    required this.tipo,
    this.ativo = true,
    this.email = '',
    this.telefone = '',
    this.fotoUrl = '',
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String,
      login: (json['login'] as String?) ?? '',
      nome: (json['nome'] as String?) ?? '',
      tipo: (json['tipo'] as String?) ?? '',
      ativo: (json['ativo'] as bool?) ?? true,
      email: (json['email'] as String?) ?? '',
      telefone: (json['telefone'] as String?) ?? '',
      fotoUrl: (json['foto_url'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'login': login,
      'nome': nome,
      'tipo': tipo,
      'ativo': ativo,
      'email': email,
      'telefone': telefone,
      'foto_url': fotoUrl,
    };
  }

  User copyWith({
    String? id,
    String? login,
    String? nome,
    String? tipo,
    bool? ativo,
    String? email,
    String? telefone,
    String? fotoUrl,
  }) {
    return User(
      id: id ?? this.id,
      login: login ?? this.login,
      nome: nome ?? this.nome,
      tipo: tipo ?? this.tipo,
      ativo: ativo ?? this.ativo,
      email: email ?? this.email,
      telefone: telefone ?? this.telefone,
      fotoUrl: fotoUrl ?? this.fotoUrl,
    );
  }

  @override
  String toString() => 'User(id: $id, login: $login, nome: $nome, tipo: $tipo)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is User && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

/// Eventos de sessão emitidos pelo [AuthService].
enum AuthEvent {
  /// O servidor recusou o refresh token: a sessão acabou. [FLT-002]
  sessionExpired,
}

/// Resultado de uma tentativa de renovar o access token.
enum RefreshStatus {
  /// Novo access token obtido (e refresh token rotacionado, se enviado).
  success,

  /// O servidor recusou o refresh token (ou não há refresh token).
  /// Os tokens foram apagados.
  invalid,

  /// Não foi possível falar com o servidor (sem rede, timeout ou 5xx).
  /// Os tokens são mantidos para tentar de novo. [FLT-003]
  unavailable,
}

class RefreshResult {
  final RefreshStatus status;
  final String? accessToken;

  const RefreshResult(this.status, [this.accessToken]);
}

/// Payload decodificado do JWT (somente leitura local, sem verificar
/// assinatura; a validação real é do servidor).
class _JWTPayload {
  final String? sub;
  final int? exp;
  final String? tipo;

  const _JWTPayload({this.sub, this.exp, this.tipo});

  factory _JWTPayload.fromJson(Map<String, dynamic> json) {
    return _JWTPayload(
      sub: (json['sub'] ?? json['user_id']) as String?,
      exp: (json['exp'] as num?)?.toInt(),
      tipo: json['tipo'] as String?,
    );
  }
}

/// Serviço de autenticação do eGranja (D12).
///
/// - Access token de 30 min, enviado em toda requisição.
/// - Refresh token de 30 dias, **rotativo**: cada `/auth/refresh` pode
///   devolver um refresh novo, que substitui o anterior.
/// - Logout no servidor: `POST /auth/logout` revoga o refresh token.
/// - Os tokens só são apagados quando o servidor os recusa (401/403) ou no
///   logout. Sem rede, a sessão continua ("offline autenticado"). [FLT-003]
/// - Só uma renovação acontece por vez (single-flight), o que evita gastar
///   duas vezes o mesmo refresh token rotativo. [FLT-010]
class AuthService {
  final SecureStorage _storage;

  /// Dio dedicado às chamadas de auth (sem o AuthInterceptor, para não
  /// entrar em loop).
  final Dio _dio;

  final StreamController<AuthEvent> _events =
      StreamController<AuthEvent>.broadcast();

  Future<RefreshResult>? _inFlightRefresh;

  AuthService({
    required SecureStorage storage,
    Dio? dio,
  })  : _storage = storage,
        _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: ApiConstants.baseUrl,
                connectTimeout: ApiConstants.connectTimeout,
                receiveTimeout: ApiConstants.receiveTimeout,
                headers: {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            );

  /// Eventos de sessão (ex.: [AuthEvent.sessionExpired]).
  Stream<AuthEvent> get events => _events.stream;

  static const _authTimeout = Duration(seconds: 15);

  // ==========================================
  // LOGIN / CADASTRO / SENHA
  // ==========================================

  /// Realiza login. Lança [AuthException] (credenciais, rate limit),
  /// [NetworkException] ou [ServerException].
  Future<User> login(String username, String password) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: {'login': username, 'senha': password},
        options: Options(
          sendTimeout: _authTimeout,
          receiveTimeout: _authTimeout,
        ),
      );

      final data = _unwrapData(response.data);
      final accessToken = data?['access_token'];
      final refreshTokenValue = data?['refresh_token'];
      final userJson = data?['usuario'] ?? data?['user'];
      if (accessToken is! String ||
          refreshTokenValue is! String ||
          userJson is! Map<String, dynamic>) {
        throw const ServerException(
          code: 'INVALID_RESPONSE',
          message: 'Resposta inesperada do servidor. Tente novamente.',
        );
      }

      final user = User.fromJson(userJson);
      try {
        await Future.wait([
          _storage.saveAccessToken(accessToken),
          _storage.saveRefreshToken(refreshTokenValue),
          _storage.saveUser(jsonEncode(user.toJson())),
        ]);
      } catch (storageError) {
        // Sem persistência = sem auto-login na próxima abertura, mas o
        // login atual segue válido.
        debugPrint('[Auth] Falha ao salvar a sessão: $storageError');
      }
      return user;
    } on DioException catch (e) {
      throw _mapAuthDioError(e, onUnauthorized: (apiError) {
        return AuthException(
          code: apiError?.code ?? 'INVALID_CREDENTIALS',
          message: apiError?.message ?? 'Usuário ou senha incorretos.',
        );
      });
    }
  }

  /// Cadastro público (cria produtor, D10). Retorna a mensagem do servidor.
  Future<String> register({
    required String nome,
    required String email,
    required String telefone,
    required String senha,
    required String tipo,
    required String aceitePrivacidadeVersao,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/auth/register',
        data: {
          'nome': nome,
          'email': email,
          'telefone': telefone,
          'senha': senha,
          'tipo': tipo,
          'aceite_privacidade_versao': aceitePrivacidadeVersao,
        },
        options: Options(
          sendTimeout: _authTimeout,
          receiveTimeout: _authTimeout,
        ),
      );
      final data = _unwrapData(response.data);
      return (data?['message'] as String?) ?? 'Conta criada com sucesso!';
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 409) {
        final apiError = ApiError.tryParse(e.response?.data);
        throw ServerException(
          code: apiError?.code ?? 'EMAIL_EXISTS',
          message: apiError?.message ?? 'Este e-mail já está cadastrado.',
          statusCode: 409,
          details: apiError?.details ?? const {},
        );
      }
      throw _mapAuthDioError(e);
    }
  }

  /// Solicita redefinição de senha. Retorna a mensagem informativa.
  Future<String> forgotPassword(String email) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/auth/forgot-password',
        data: {'email': email},
        options: Options(
          sendTimeout: _authTimeout,
          receiveTimeout: _authTimeout,
        ),
      );
      final data = _unwrapData(response.data);
      return (data?['message'] as String?) ??
          'Se o e-mail estiver cadastrado, você receberá instruções para redefinir sua senha.';
    } on DioException catch (e) {
      throw _mapAuthDioError(e);
    }
  }

  /// Redefine a senha com o [token] do link do e-mail (rota publica
  /// /redefinir-senha?token=...). Token invalido ou expirado: excecao com a
  /// mensagem do servidor.
  Future<void> resetPassword(String token, String novaSenha) async {
    try {
      await _dio.post<dynamic>(
        '/auth/reset-password',
        data: {'token': token, 'nova_senha': novaSenha},
        options: Options(sendTimeout: _authTimeout, receiveTimeout: _authTimeout),
      );
    } on DioException catch (e) {
      throw _mapAuthDioError(e);
    }
  }

  // ==========================================
  // LOGOUT / REFRESH
  // ==========================================

  /// Logout: revoga o refresh token no servidor (melhor esforço) e apaga a
  /// sessão local. Nunca lança erro.
  Future<void> logout() async {
    try {
      final refresh = await _storage.getRefreshToken();
      final access = await _storage.getAccessToken();
      if (refresh != null) {
        await _dio.post<dynamic>(
          '/auth/logout',
          data: {'refresh_token': refresh},
          options: Options(
            headers: {
              if (access != null) 'Authorization': 'Bearer $access',
            },
            sendTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 5),
          ),
        );
      }
    } catch (e) {
      // Sem rede ou servidor fora: o refresh expira sozinho em 30 dias.
      debugPrint('[Auth] Logout no servidor falhou: $e');
    }
    try {
      await _storage.clearTokens();
    } catch (e) {
      debugPrint('[Auth] Erro ao limpar a sessão: $e');
    }
  }

  /// Renova o access token (single-flight: chamadas simultâneas recebem o
  /// mesmo resultado).
  Future<RefreshResult> refresh() {
    return _inFlightRefresh ??= _doRefresh().whenComplete(() {
      _inFlightRefresh = null;
    });
  }

  /// Atalho que devolve só o token novo, ou `null` se não renovou.
  Future<String?> refreshToken() async {
    final result = await refresh();
    return result.status == RefreshStatus.success ? result.accessToken : null;
  }

  Future<RefreshResult> _doRefresh() async {
    final String? currentRefresh;
    try {
      currentRefresh = await _storage.getRefreshToken();
    } catch (e) {
      debugPrint('[Auth] Falha ao ler o refresh token: $e');
      return const RefreshResult(RefreshStatus.unavailable);
    }
    if (currentRefresh == null || currentRefresh.isEmpty) {
      return const RefreshResult(RefreshStatus.invalid);
    }

    // Se o refresh for um JWT já vencido, nem chama a API. Um refresh
    // opaco (não-JWT) é decidido pelo servidor.
    final payload = _decodeJWT(currentRefresh);
    if (payload?.exp != null && _isExpired(payload!.exp!, margin: 0)) {
      await _expireSession();
      return const RefreshResult(RefreshStatus.invalid);
    }

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refresh_token': currentRefresh},
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      final data = _unwrapData(response.data);
      final accessToken = data?['access_token'];
      if (accessToken is! String || accessToken.isEmpty) {
        return const RefreshResult(RefreshStatus.unavailable);
      }
      await _storage.saveAccessToken(accessToken);
      final rotated = data?['refresh_token'];
      if (rotated is String && rotated.isNotEmpty) {
        await _storage.saveRefreshToken(rotated);
      }
      return RefreshResult(RefreshStatus.success, accessToken);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 400 || status == 401 || status == 403) {
        await _expireSession();
        return const RefreshResult(RefreshStatus.invalid);
      }
      debugPrint('[Auth] Refresh indisponível (status $status): ${e.type}');
      return const RefreshResult(RefreshStatus.unavailable);
    } catch (e) {
      debugPrint('[Auth] Erro inesperado no refresh: $e');
      return const RefreshResult(RefreshStatus.unavailable);
    }
  }

  Future<void> _expireSession() async {
    try {
      await _storage.clearTokens();
    } catch (_) {}
    if (!_events.isClosed) _events.add(AuthEvent.sessionExpired);
  }

  // ==========================================
  // CONSULTAS
  // ==========================================

  /// Access token salvo, ou `null`.
  Future<String?> getToken() => _storage.getAccessToken();

  /// Verifica se há sessão utilizável.
  ///
  /// - Access token válido → `true`.
  /// - Senão, tenta renovar: sucesso → `true`; servidor inacessível →
  ///   `true` (offline autenticado, renova quando a rede voltar);
  ///   refresh recusado ou ausente → `false`.
  Future<bool> isAuthenticated() async {
    try {
      final accessToken = await _storage.getAccessToken();
      if (accessToken != null) {
        final exp = _decodeJWT(accessToken)?.exp;
        if (exp != null && !_isExpired(exp)) return true;
      }

      final refreshTokenValue = await _storage.getRefreshToken();
      if (refreshTokenValue == null || refreshTokenValue.isEmpty) {
        return false;
      }
      final result = await refresh();
      return result.status != RefreshStatus.invalid;
    } catch (e) {
      debugPrint('[Auth] Erro ao verificar autenticação: $e');
      return false;
    }
  }

  /// Usuário da sessão atual: o salvo no login ou, na falta dele, os dados
  /// mínimos do JWT. Funciona sem rede.
  Future<User?> getUserFromToken() async {
    try {
      final stored = await _storage.getUser();
      if (stored != null && stored.isNotEmpty) {
        final json = jsonDecode(stored);
        if (json is Map<String, dynamic>) return User.fromJson(json);
      }
    } catch (e) {
      debugPrint('[Auth] Usuário salvo inválido: $e');
    }

    try {
      final token = await _storage.getAccessToken();
      if (token == null) return null;
      final payload = _decodeJWT(token);
      if (payload?.sub == null) return null;
      return User(id: payload!.sub!, nome: '', tipo: payload.tipo ?? '');
    } catch (e) {
      debugPrint('[Auth] Erro ao extrair dados do token: $e');
      return null;
    }
  }

  // ==========================================
  // PRIVADOS
  // ==========================================

  /// Extrai `data` do envelope `{data: ...}` (com ou sem `success`).
  Map<String, dynamic>? _unwrapData(Map<String, dynamic>? body) {
    final data = body?['data'];
    return data is Map<String, dynamic> ? data : null;
  }

  /// Converte erros do Dio das rotas de auth em exceções do app.
  Exception _mapAuthDioError(
    DioException e, {
    AuthException Function(ApiError? apiError)? onUnauthorized,
  }) {
    final response = e.response;
    if (response == null) {
      if (e.type == DioExceptionType.receiveTimeout) {
        return const NetworkException(
          code: 'TIMEOUT',
          message: 'O servidor demorou a responder. Tente novamente.',
        );
      }
      return const NetworkException();
    }

    final status = response.statusCode ?? 0;
    final apiError = ApiError.tryParse(response.data);

    if (status == 401 && onUnauthorized != null) {
      return onUnauthorized(apiError);
    }
    if (status == 429) {
      return AuthException(
        code: 'RATE_LIMITED',
        message: apiError?.message ??
            'Muitas tentativas. Aguarde um momento e tente novamente.',
      );
    }
    if (status >= 500) {
      return ServerException(
        code: apiError?.code ?? 'SERVER_ERROR',
        message: 'Servidor indisponível. Tente novamente mais tarde.',
        statusCode: status,
      );
    }
    return ServerException(
      code: apiError?.code ?? 'HTTP_$status',
      message: apiError?.message ??
          'Verifique os dados informados e tente novamente.',
      statusCode: status,
      details: apiError?.details ?? const {},
    );
  }

  _JWTPayload? _decodeJWT(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      if (json is! Map<String, dynamic>) return null;
      return _JWTPayload.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  /// Expirado se faltam menos de [margin] segundos.
  bool _isExpired(int exp, {int margin = 30}) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return exp <= now + margin;
  }
}
