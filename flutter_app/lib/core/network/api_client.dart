import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../auth/auth_interceptor.dart';
import '../auth/auth_service.dart';
import '../auth/secure_storage.dart';
import '../constants/api_constants.dart';
import '../error/exceptions.dart';
import 'api_response.dart';
import 'cobranca_avisos.dart';

/// Cliente HTTP da API eGranja.
///
/// - Base URL de [ApiConstants] (`--dart-define=API_BASE_URL`).
/// - [AuthInterceptor]: JWT em toda requisição e refresh rotativo no 401.
/// - Erros convertidos a partir do envelope v2
///   `{"error": {"code", "message", "details"}}` em [ServerException],
///   [AuthException] ou [NetworkException].
///
/// Não existe fila offline aqui: uma mutação sem rede lança
/// [NetworkException] e quem chamou deve avisar que **não** salvou. A fila
/// real é do módulo de sync (P2-B). [SYNC-001]
class ApiClient {
  late final Dio _dio;

  ApiClient({
    required AuthService authService,
    required SecureStorage storage,
    Dio? dio,
  }) {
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

    _dio.interceptors.add(
      AuthInterceptor(storage: storage, authService: authService, dio: _dio),
    );

    if (kDebugMode) {
      // Sem corpo das requisições/respostas: evita tokens e dados pessoais
      // no log.
      _dio.interceptors.add(
        LogInterceptor(
          requestHeader: false,
          requestBody: false,
          responseHeader: false,
          responseBody: false,
          logPrint: (obj) => debugPrint('[HTTP] $obj'),
        ),
      );
    }
  }

  /// Acesso direto ao Dio (casos excepcionais, ex.: download de arquivo).
  Dio get dio => _dio;

  // ==========================================
  // HELPERS TIPADOS
  // ==========================================

  Future<SuccessResponse<T>> apiGet<T>(
    String path, {
    Map<String, dynamic>? queryParams,
    required T Function(dynamic json) fromJson,
  }) {
    return _send(
      () => _dio.get<dynamic>(path, queryParameters: queryParams),
      fromJson,
    );
  }

  /// [receiveTimeout] sobrepõe o tempo padrão de resposta (ex.: IA, D141).
  Future<SuccessResponse<T>> apiPost<T>(
    String path, {
    dynamic data,
    required T Function(dynamic json) fromJson,
    Duration? receiveTimeout,
  }) {
    return _send(
      () => _dio.post<dynamic>(
        path,
        data: data,
        options: receiveTimeout == null ? null : Options(receiveTimeout: receiveTimeout),
      ),
      fromJson,
    );
  }

  Future<SuccessResponse<T>> apiPatch<T>(
    String path, {
    dynamic data,
    required T Function(dynamic json) fromJson,
  }) {
    return _send(() => _dio.patch<dynamic>(path, data: data), fromJson);
  }

  Future<SuccessResponse<T>> apiPut<T>(
    String path, {
    dynamic data,
    required T Function(dynamic json) fromJson,
  }) {
    return _send(() => _dio.put<dynamic>(path, data: data), fromJson);
  }

  Future<SuccessResponse<T>> apiDelete<T>(
    String path, {
    Map<String, dynamic>? queryParams,
    required T Function(dynamic json) fromJson,
  }) {
    return _send(
      () => _dio.delete<dynamic>(path, queryParameters: queryParams),
      fromJson,
    );
  }

  /// DELETE com corpo JSON (ex.: exclusão de conta com reautenticação).
  Future<SuccessResponse<T>> apiDeleteWithBody<T>(
    String path, {
    required dynamic data,
    required T Function(dynamic json) fromJson,
  }) {
    return _send(() => _dio.delete<dynamic>(path, data: data), fromJson);
  }

  /// Upload multipart de um arquivo local (foto/áudio). Não funciona na web:
  /// prefira [apiUploadBytes].
  ///
  /// [fields] vai junto no formulário. O backend exige `lote_id` e
  /// `contexto` (chat, mortalidade, checklist, ia_campo). [SEC-016]
  Future<SuccessResponse<Map<String, dynamic>>> apiUpload(
    String filePath,
    String type,
    String name, {
    Map<String, String> fields = const {},
  }) async {
    final file = await MultipartFile.fromFile(
      filePath,
      filename: name,
      contentType: DioMediaType.parse(type),
    );
    return _upload(file, fields);
  }

  /// Upload multipart a partir de bytes (funciona também na web). [IA-004]
  Future<SuccessResponse<Map<String, dynamic>>> apiUploadBytes(
    List<int> bytes,
    String type,
    String name, {
    Map<String, String> fields = const {},
  }) {
    return _upload(
      MultipartFile.fromBytes(
        bytes,
        filename: name,
        contentType: DioMediaType.parse(type),
      ),
      fields,
    );
  }

  Future<SuccessResponse<Map<String, dynamic>>> _upload(
    MultipartFile file,
    Map<String, String> fields,
  ) {
    return _send(
      () => _dio.post<dynamic>(
        '/upload',
        data: FormData.fromMap({...fields, 'file': file}),
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: ApiConstants.uploadTimeout,
          receiveTimeout: ApiConstants.uploadTimeout,
        ),
      ),
      (json) => json as Map<String, dynamic>,
    );
  }

  // ==========================================
  // PRIVADOS
  // ==========================================

  Future<SuccessResponse<T>> _send<T>(
    Future<Response<dynamic>> Function() request,
    T Function(dynamic json) fromJson,
  ) async {
    final Response<dynamic> response;
    try {
      response = await request();
    } on DioException catch (e) {
      throw mapDioError(e);
    }

    final body = response.data;
    if (body is Map<String, dynamic>) {
      return SuccessResponse<T>.fromJson(body, fromJson);
    }
    // 204 No Content ou corpo vazio.
    return SuccessResponse<T>(data: fromJson(null));
  }

  /// Converte [DioException] em exceção do eGranja.
  @visibleForTesting
  static Exception mapDioError(DioException error) {
    // Erros já tipados pelo AuthInterceptor.
    final inner = error.error;
    if (inner is AuthException) return inner;
    if (inner is NetworkException) return inner;

    final response = error.response;
    if (response == null) {
      if (error.type == DioExceptionType.receiveTimeout) {
        return const NetworkException(
          code: 'TIMEOUT',
          message:
              'O servidor demorou a responder. Confira se o registro já aparece antes de tentar de novo.',
        );
      }
      return const NetworkException();
    }

    final status = response.statusCode ?? 0;
    final apiError = ApiError.tryParse(response.data);

    if (status == 401) {
      return AuthException(
        code: apiError?.code ?? 'UNAUTHORIZED',
        message: apiError?.message ?? AuthInterceptor.sessionExpired.message,
      );
    }

    final erro = ServerException(
      code: apiError?.code ?? 'HTTP_$status',
      message: apiError?.message ?? defaultErrorMessage(status),
      statusCode: status,
      details: apiError?.details ?? const {},
    );
    // Bloqueio de cobrança (402): o shell avisa e oferece "Ver meu plano".
    if (status == 402) CobrancaAvisos.publicar(erro);
    return erro;
  }

  /// Mensagem padrão por status HTTP, quando o corpo não traz `error`.
  @visibleForTesting
  static String defaultErrorMessage(int status) {
    const messages = {
      400: 'Dados inválidos. Verifique os campos e tente novamente.',
      403: 'Você não tem permissão para realizar esta ação.',
      404: 'Recurso não encontrado.',
      402: 'Sua assinatura não permite esta ação agora. Veja Meu plano. Seus dados continuam disponíveis para consulta e exportação.',
      409: 'Conflito de dados. Atualize a tela e tente novamente.',
      422: 'Dados inválidos. Verifique os campos e tente novamente.',
      429: 'Muitas requisições. Aguarde um momento e tente novamente.',
      500: 'Erro interno do servidor. Tente novamente mais tarde.',
      502: 'Servidor indisponível. Tente novamente mais tarde.',
      503: 'Serviço temporariamente indisponível. Tente novamente mais tarde.',
    };
    return messages[status] ?? 'Ocorreu um erro inesperado. Tente novamente.';
  }
}
