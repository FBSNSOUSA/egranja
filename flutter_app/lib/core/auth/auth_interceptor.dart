import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../error/exceptions.dart';
import 'auth_service.dart';
import 'secure_storage.dart';

/// Interceptor Dio de autenticação JWT (D12). [FLT-002, FLT-003, FLT-010]
///
/// - **onRequest**: põe `Authorization: Bearer <access>` em toda requisição.
/// - **onError (401)**:
///   1. Se outro fluxo já renovou o token (o token salvo é diferente do que
///      foi usado na requisição), só repete com o token atual.
///   2. Senão, pede [AuthService.refresh] (single-flight: requisições
///      simultâneas compartilham a mesma renovação).
///   3. Sucesso → repete a requisição uma única vez (`_retry`).
///      Refresh recusado → rejeita com `AuthException(SESSION_EXPIRED)`; o
///      [AuthService] emite [AuthEvent.sessionExpired] e o app volta ao
///      login. Servidor inacessível → rejeita com [NetworkException] e
///      **mantém** a sessão.
class AuthInterceptor extends Interceptor {
  final SecureStorage _storage;
  final AuthService _authService;
  final Dio _dio;

  static const sessionExpired = AuthException(
    code: 'SESSION_EXPIRED',
    message: 'Sua sessão expirou. Entre novamente.',
  );

  AuthInterceptor({
    required SecureStorage storage,
    required AuthService authService,
    required Dio dio,
  })  : _storage = storage,
        _authService = authService,
        _dio = dio;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      final token = await _storage.getAccessToken();
      if (token != null) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    } catch (e) {
      // Sem token: o servidor responde 401 e o onError trata.
      debugPrint('[API] Falha ao ler o token: $e');
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    if (err.response?.statusCode != 401 ||
        options.extra['_retry'] == true ||
        _isAuthRoute(options.path)) {
      return handler.next(err);
    }

    final usedHeader = options.headers['Authorization'];
    final usedToken = usedHeader is String && usedHeader.startsWith('Bearer ')
        ? usedHeader.substring(7)
        : null;

    String? token;
    try {
      final current = await _storage.getAccessToken();
      if (current != null && usedToken != null && current != usedToken) {
        token = current;
      } else {
        final result = await _authService.refresh();
        switch (result.status) {
          case RefreshStatus.success:
            token = result.accessToken;
          case RefreshStatus.invalid:
            return handler.reject(_wrap(options, err, sessionExpired));
          case RefreshStatus.unavailable:
            return handler.reject(_wrap(
              options,
              err,
              const NetworkException(),
              type: DioExceptionType.connectionError,
            ));
        }
      }
    } catch (e) {
      debugPrint('[API] Erro inesperado ao renovar a sessão: $e');
      return handler.next(err);
    }

    options.extra['_retry'] = true;
    options.headers['Authorization'] = 'Bearer $token';
    try {
      final response = await _dio.fetch<dynamic>(options);
      return handler.resolve(response);
    } on DioException catch (e) {
      return handler.reject(e);
    }
  }

  static bool _isAuthRoute(String path) =>
      path.contains('/auth/login') ||
      path.contains('/auth/refresh') ||
      path.contains('/auth/logout');

  static DioException _wrap(
    RequestOptions options,
    DioException original,
    Exception error, {
    DioExceptionType type = DioExceptionType.unknown,
  }) {
    return DioException(
      requestOptions: options,
      // A resposta 401 só é mantida quando a sessão expirou; para falha de
      // rede o ApiClient precisa enxergar "sem resposta".
      response: type == DioExceptionType.connectionError
          ? null
          : original.response,
      error: error,
      type: type,
    );
  }
}
