import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/auth/secure_storage.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';

class MockSecureStorage extends Mock implements SecureStorage {}

class MockAuthService extends Mock implements AuthService {}

/// Adaptador HTTP falso: cada requisição chama [handler].
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonBody(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  late MockSecureStorage storage;
  late MockAuthService authService;
  late String currentToken;

  ApiClient buildClient(FakeAdapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test/api/v1'))
      ..httpClientAdapter = adapter;
    return ApiClient(authService: authService, storage: storage, dio: dio);
  }

  setUp(() {
    storage = MockSecureStorage();
    authService = MockAuthService();
    currentToken = 'access-velho';
    when(() => storage.getAccessToken()).thenAnswer((_) async => currentToken);
  });

  group('envelope de sucesso', () {
    test('le data e meta (page, page_size, total)', () async {
      final client = buildClient(FakeAdapter((_) => jsonBody(200, {
            'data': [
              {'id': '1'}
            ],
            'meta': {'page': 1, 'page_size': 20, 'total': 1},
          })));

      final res = await client.apiGet<List<dynamic>>('/lotes',
          fromJson: (j) => j as List<dynamic>);

      expect(res.data.length, 1);
      expect(res.meta!.pageSize, 20);
    });

    test('envia o Bearer token salvo', () async {
      final adapter = FakeAdapter((_) => jsonBody(200, {'data': null}));
      await buildClient(adapter)
          .apiGet<dynamic>('/x', fromJson: (j) => j);

      expect(adapter.requests.single.headers['Authorization'],
          'Bearer access-velho');
    });
  });

  group('envelope de erro {"error": {code, message, details}}', () {
    test('422 vira ServerException com code, message, status e details',
        () async {
      final client = buildClient(FakeAdapter((_) => jsonBody(422, {
            'error': {
              'code': 'VALIDATION_ERROR',
              'message': 'Quantidade deve ser maior que zero.',
              'details': {
                'fields': {'quantidade': 'Deve ser maior que zero'}
              },
            }
          })));

      await expectLater(
        client.apiPost<dynamic>('/lotes/1/mortalidades',
            data: {}, fromJson: (j) => j),
        throwsA(isA<ServerException>()
            .having((e) => e.code, 'code', 'VALIDATION_ERROR')
            .having((e) => e.message, 'message',
                'Quantidade deve ser maior que zero.')
            .having((e) => e.statusCode, 'status', 422)
            .having((e) => e.details['fields'], 'details', isA<Map>())),
      );
    });

    test('403 sem corpo usa mensagem padrao em pt-BR', () async {
      final client = buildClient(
          FakeAdapter((_) => ResponseBody.fromString('', 403)));

      await expectLater(
        client.apiGet<dynamic>('/x', fromJson: (j) => j),
        throwsA(isA<ServerException>()
            .having((e) => e.code, 'code', 'HTTP_403')
            .having((e) => e.message, 'message', contains('permissão'))),
      );
    });

    test('sem conexao vira NetworkException', () {
      final dioError = DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.connectionError,
      );
      final e = ApiClient.mapDioError(dioError);
      expect(e, isA<NetworkException>());
      expect((e as NetworkException).code, 'NETWORK_ERROR');
    });

    test('timeout de resposta vira NetworkException TIMEOUT', () {
      final e = ApiClient.mapDioError(DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.receiveTimeout,
      ));
      expect((e as NetworkException).code, 'TIMEOUT');
    });
  });

  group('AuthInterceptor: 401 e refresh', () {
    test('401 → refresh → repete com o token novo', () async {
      final adapter = FakeAdapter((options) {
        final auth = options.headers['Authorization'];
        if (auth == 'Bearer access-novo') {
          return jsonBody(200, {'data': 'ok'});
        }
        return jsonBody(401, {
          'error': {'code': 'TOKEN_EXPIRED', 'message': 'Expirado'}
        });
      });
      when(() => authService.refresh()).thenAnswer((_) async {
        currentToken = 'access-novo';
        return const RefreshResult(RefreshStatus.success, 'access-novo');
      });

      final res = await buildClient(adapter)
          .apiGet<String>('/lotes', fromJson: (j) => j as String);

      expect(res.data, 'ok');
      expect(adapter.requests.length, 2);
      verify(() => authService.refresh()).called(1);
    });

    test('refresh recusado → AuthException SESSION_EXPIRED [FLT-002]',
        () async {
      final adapter = FakeAdapter((_) => jsonBody(401, {
            'error': {'code': 'TOKEN_EXPIRED', 'message': 'Expirado'}
          }));
      when(() => authService.refresh())
          .thenAnswer((_) async => const RefreshResult(RefreshStatus.invalid));

      await expectLater(
        buildClient(adapter).apiGet<dynamic>('/lotes', fromJson: (j) => j),
        throwsA(isA<AuthException>()
            .having((e) => e.code, 'code', 'SESSION_EXPIRED')),
      );
      expect(adapter.requests.length, 1);
    });

    test('refresh sem rede → NetworkException, sessao mantida [FLT-003]',
        () async {
      final adapter = FakeAdapter((_) => jsonBody(401, {
            'error': {'code': 'TOKEN_EXPIRED', 'message': 'Expirado'}
          }));
      when(() => authService.refresh()).thenAnswer(
          (_) async => const RefreshResult(RefreshStatus.unavailable));

      await expectLater(
        buildClient(adapter).apiGet<dynamic>('/lotes', fromJson: (j) => j),
        throwsA(isA<NetworkException>()),
      );
    });

    test('token ja renovado por outra requisicao: repete sem novo refresh',
        () async {
      var first = true;
      final adapter = FakeAdapter((options) {
        if (first) {
          first = false;
          // Enquanto esta requisição estava no ar, outra renovou o token.
          currentToken = 'access-novo';
          return jsonBody(401, {
            'error': {'code': 'TOKEN_EXPIRED', 'message': 'Expirado'}
          });
        }
        return jsonBody(200, {'data': 'ok'});
      });

      final res = await buildClient(adapter)
          .apiGet<String>('/lotes', fromJson: (j) => j as String);

      expect(res.data, 'ok');
      expect(adapter.requests.last.headers['Authorization'],
          'Bearer access-novo');
      verifyNever(() => authService.refresh());
    });

    test('segundo 401 apos o retry nao entra em loop', () async {
      final adapter = FakeAdapter((_) => jsonBody(401, {
            'error': {'code': 'FORBIDDEN_TOKEN', 'message': 'Recusado'}
          }));
      when(() => authService.refresh()).thenAnswer((_) async {
        currentToken = 'access-novo';
        return const RefreshResult(RefreshStatus.success, 'access-novo');
      });

      await expectLater(
        buildClient(adapter).apiGet<dynamic>('/lotes', fromJson: (j) => j),
        throwsA(isA<AuthException>()),
      );
      expect(adapter.requests.length, 2);
    });
  });
}
