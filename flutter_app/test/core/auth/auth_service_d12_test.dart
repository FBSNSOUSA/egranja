import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/auth/secure_storage.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';

class MockSecureStorage extends Mock implements SecureStorage {}

class MockDio extends Mock implements Dio {}

String _jwt(int expOffsetSeconds) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256","typ":"JWT"}'));
  final payload = base64Url.encode(utf8.encode(jsonEncode({
    'user_id': 'user-123',
    'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + expOffsetSeconds,
    'tipo': 'produtor',
    'typ': 'access',
  })));
  return '$header.$payload.sig';
}

final _userJson = {
  'id': 'user-123',
  'login': 'produtor1',
  'nome': 'Joao da Silva',
  'tipo': 'produtor',
  'ativo': true,
};

DioException _dioError(String path, int? status) {
  final req = RequestOptions(path: path);
  return DioException(
    requestOptions: req,
    type: status == null
        ? DioExceptionType.connectionError
        : DioExceptionType.badResponse,
    response: status == null
        ? null
        : Response(statusCode: status, requestOptions: req, data: {
            'error': {
              'code': 'INVALID_REFRESH_TOKEN',
              'message': 'Refresh token inválido.',
              'details': <String, dynamic>{},
            }
          }),
  );
}

void main() {
  late MockSecureStorage storage;
  late MockDio dio;
  late AuthService auth;

  void stubPost<T>(Future<Response<T>> Function() answer) {
    when(() => dio.post<T>(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        )).thenAnswer((_) => answer());
  }

  void stubPostThrows<T>(Object error) {
    when(() => dio.post<T>(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        )).thenThrow(error);
  }

  setUp(() {
    storage = MockSecureStorage();
    dio = MockDio();
    auth = AuthService(storage: storage, dio: dio);

    when(() => storage.saveAccessToken(any())).thenAnswer((_) async {});
    when(() => storage.saveRefreshToken(any())).thenAnswer((_) async {});
    when(() => storage.saveUser(any())).thenAnswer((_) async {});
    when(() => storage.clearTokens()).thenAnswer((_) async {});
    when(() => storage.getUser()).thenAnswer((_) async => null);
    when(() => storage.getAccessToken()).thenAnswer((_) async => null);
    when(() => storage.getRefreshToken()).thenAnswer((_) async => null);
  });

  group('login (envelope v2)', () {
    test('aceita resposta sem o campo success e salva o usuario', () async {
      stubPost<Map<String, dynamic>>(() async => Response(
            data: {
              'data': {
                'access_token': _jwt(1800),
                'refresh_token': 'opaco-123',
                'usuario': _userJson,
              },
            },
            statusCode: 200,
            requestOptions: RequestOptions(path: '/auth/login'),
          ));

      final user = await auth.login('produtor1', 'senha123');

      expect(user.nome, 'Joao da Silva');
      verify(() => storage.saveRefreshToken('opaco-123')).called(1);
      verify(() => storage.saveUser(any())).called(1);
    });

    test('401 usa code e message do envelope de erro', () async {
      final req = RequestOptions(path: '/auth/login');
      stubPostThrows<Map<String, dynamic>>(DioException(
        requestOptions: req,
        type: DioExceptionType.badResponse,
        response: Response(statusCode: 401, requestOptions: req, data: {
          'error': {
            'code': 'INVALID_CREDENTIALS',
            'message': 'Usuário ou senha incorretos.',
            'details': <String, dynamic>{},
          }
        }),
      ));

      await expectLater(
        auth.login('x', 'y'),
        throwsA(isA<AuthException>()
            .having((e) => e.code, 'code', 'INVALID_CREDENTIALS')
            .having((e) => e.message, 'message', 'Usuário ou senha incorretos.')),
      );
    });

    test('resposta sem tokens vira ServerException, nao crash de tipo',
        () async {
      stubPost<Map<String, dynamic>>(() async => Response(
            data: {'data': <String, dynamic>{}},
            statusCode: 200,
            requestOptions: RequestOptions(path: '/auth/login'),
          ));

      await expectLater(
          auth.login('x', 'y'), throwsA(isA<ServerException>()));
    });
  });

  group('refresh rotativo (D12)', () {
    test('salva o access e o refresh token rotacionado', () async {
      when(() => storage.getRefreshToken())
          .thenAnswer((_) async => 'refresh-antigo');
      stubPost<Map<String, dynamic>>(() async => Response(
            data: {
              'data': {
                'access_token': 'access-novo',
                'refresh_token': 'refresh-novo',
              },
            },
            statusCode: 200,
            requestOptions: RequestOptions(path: '/auth/refresh'),
          ));

      final result = await auth.refresh();

      expect(result.status, RefreshStatus.success);
      expect(result.accessToken, 'access-novo');
      verify(() => storage.saveAccessToken('access-novo')).called(1);
      verify(() => storage.saveRefreshToken('refresh-novo')).called(1);
    });

    test('recusado (401): apaga tokens e emite sessionExpired [FLT-002]',
        () async {
      when(() => storage.getRefreshToken())
          .thenAnswer((_) async => 'refresh-revogado');
      stubPostThrows<Map<String, dynamic>>(_dioError('/auth/refresh', 401));

      final events = <AuthEvent>[];
      final sub = auth.events.listen(events.add);

      final result = await auth.refresh();
      await Future<void>.delayed(Duration.zero);

      expect(result.status, RefreshStatus.invalid);
      verify(() => storage.clearTokens()).called(1);
      expect(events, [AuthEvent.sessionExpired]);
      await sub.cancel();
    });

    test('sem rede: mantem os tokens [FLT-003]', () async {
      when(() => storage.getRefreshToken()).thenAnswer((_) async => _jwt(3600));
      stubPostThrows<Map<String, dynamic>>(_dioError('/auth/refresh', null));

      final result = await auth.refresh();

      expect(result.status, RefreshStatus.unavailable);
      verifyNever(() => storage.clearTokens());
    });

    test('servidor 503: mantem os tokens', () async {
      when(() => storage.getRefreshToken()).thenAnswer((_) async => _jwt(3600));
      stubPostThrows<Map<String, dynamic>>(_dioError('/auth/refresh', 503));

      final result = await auth.refresh();

      expect(result.status, RefreshStatus.unavailable);
      verifyNever(() => storage.clearTokens());
    });

    test('chamadas simultaneas fazem um unico POST [FLT-010]', () async {
      when(() => storage.getRefreshToken())
          .thenAnswer((_) async => 'refresh-1');
      stubPost<Map<String, dynamic>>(() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return Response(
          data: {
            'data': {'access_token': 'a2', 'refresh_token': 'r2'}
          },
          statusCode: 200,
          requestOptions: RequestOptions(path: '/auth/refresh'),
        );
      });

      final results = await Future.wait([auth.refresh(), auth.refresh()]);

      expect(results.every((r) => r.status == RefreshStatus.success), isTrue);
      verify(() => dio.post<Map<String, dynamic>>(
            '/auth/refresh',
            data: any(named: 'data'),
            options: any(named: 'options'),
          )).called(1);
    });
  });

  group('isAuthenticated', () {
    test('access vencido e sem rede: continua logado (offline) [FLT-003]',
        () async {
      when(() => storage.getAccessToken()).thenAnswer((_) async => _jwt(-60));
      when(() => storage.getRefreshToken()).thenAnswer((_) async => _jwt(3600));
      stubPostThrows<Map<String, dynamic>>(_dioError('/auth/refresh', null));

      expect(await auth.isAuthenticated(), isTrue);
      verifyNever(() => storage.clearTokens());
    });

    test('refresh recusado: false', () async {
      when(() => storage.getAccessToken()).thenAnswer((_) async => _jwt(-60));
      when(() => storage.getRefreshToken())
          .thenAnswer((_) async => 'refresh-revogado');
      stubPostThrows<Map<String, dynamic>>(_dioError('/auth/refresh', 401));

      expect(await auth.isAuthenticated(), isFalse);
    });
  });

  group('logout no servidor (D12)', () {
    test('POST /auth/logout com o refresh token e limpa a sessao', () async {
      when(() => storage.getRefreshToken())
          .thenAnswer((_) async => 'refresh-1');
      when(() => storage.getAccessToken()).thenAnswer((_) async => 'access-1');
      stubPost<dynamic>(() async => Response(
            statusCode: 204,
            requestOptions: RequestOptions(path: '/auth/logout'),
          ));

      await auth.logout();

      final captured = verify(() => dio.post<dynamic>(
            '/auth/logout',
            data: captureAny(named: 'data'),
            options: any(named: 'options'),
          )).captured;
      expect(captured.single, {'refresh_token': 'refresh-1'});
      verify(() => storage.clearTokens()).called(1);
    });

    test('sem rede ainda limpa a sessao local', () async {
      when(() => storage.getRefreshToken())
          .thenAnswer((_) async => 'refresh-1');
      stubPostThrows<dynamic>(_dioError('/auth/logout', null));

      await auth.logout();

      verify(() => storage.clearTokens()).called(1);
    });
  });

  group('getUserFromToken', () {
    test('prefere o usuario salvo no login (funciona offline)', () async {
      when(() => storage.getUser())
          .thenAnswer((_) async => jsonEncode(_userJson));

      final user = await auth.getUserFromToken();
      expect(user!.nome, 'Joao da Silva');
    });

    test('sem usuario salvo, usa user_id e tipo do JWT', () async {
      when(() => storage.getAccessToken()).thenAnswer((_) async => _jwt(1800));

      final user = await auth.getUserFromToken();
      expect(user!.id, 'user-123');
      expect(user.tipo, 'produtor');
    });
  });
}
