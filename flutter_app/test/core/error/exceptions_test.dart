import 'package:flutter_test/flutter_test.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';

void main() {
  mensagemDoErroTests();
  mensagemAoCarregarTests();
  group('Exceptions', () {
    group('ServerException', () {
      test('toString inclui code e message', () {
        const exception = ServerException(
          code: 'SERVER_ERROR',
          message: 'Erro interno',
        );
        expect(
          exception.toString(),
          'ServerException(SERVER_ERROR: Erro interno)',
        );
      });

      test('valores padrao funcionam corretamente', () {
        const exception = ServerException();
        expect(exception.code, 'SERVER_ERROR');
        expect(exception.message, contains('Erro interno'));
      });
    });

    group('CacheException', () {
      test('toString inclui code e message', () {
        const exception = CacheException(
          code: 'CACHE_MISS',
          message: 'Dados nao encontrados',
        );
        expect(
          exception.toString(),
          'CacheException(CACHE_MISS: Dados nao encontrados)',
        );
      });

      test('valores padrao funcionam corretamente', () {
        const exception = CacheException();
        expect(exception.code, 'CACHE_ERROR');
        expect(exception.message, contains('dados locais'));
      });
    });

    group('NetworkException', () {
      test('toString inclui code e message', () {
        const exception = NetworkException(
          code: 'TIMEOUT',
          message: 'Conexao expirou',
        );
        expect(
          exception.toString(),
          'NetworkException(TIMEOUT: Conexao expirou)',
        );
      });

      test('valores padrao funcionam corretamente', () {
        const exception = NetworkException();
        expect(exception.code, 'NETWORK_ERROR');
        expect(exception.message, contains('conexão'));
      });
    });

    group('AuthException', () {
      test('toString inclui code e message', () {
        const exception = AuthException(
          code: 'INVALID_CREDENTIALS',
          message: 'Credenciais invalidas',
        );
        expect(
          exception.toString(),
          'AuthException(INVALID_CREDENTIALS: Credenciais invalidas)',
        );
      });

      test('valores padrao funcionam corretamente', () {
        const exception = AuthException();
        expect(exception.code, 'AUTH_ERROR');
        expect(exception.message, contains('autenticação'));
      });
    });
  });
}

void mensagemDoErroTests() {
  group('mensagemDoErro', () {
    test('usa a mensagem das excecoes do app', () {
      expect(mensagemDoErro(const ServerException(message: 'Sem permissão.')), 'Sem permissão.');
      expect(mensagemDoErro(const NetworkException()), contains('Sem conexão'));
    });

    test('Exception simples com mensagem em pt-BR e mantida; com texto tecnico nao', () {
      expect(mensagemDoErro(Exception('Lote nao encontrado.')), 'Lote nao encontrado.');
      expect(mensagemDoErro(Exception('DioException [connection error]')), 'Ocorreu um erro inesperado. Tente novamente.');
    });

    test('nunca expoe o texto tecnico de excecoes desconhecidas', () {
      final msg = mensagemDoErro(StateError('Null check operator used on a null value'));
      expect(msg, isNot(contains('Null check')));
      expect(msg, isNot(contains('StateError')));
      expect(msg, 'Ocorreu um erro inesperado. Tente novamente.');
    });
  });
}

void mensagemAoCarregarTests() {
  group('mensagemAoCarregar', () {
    test('403 e 404 viram aviso de acesso', () {
      expect(mensagemAoCarregar(ServerException(message: 'x', statusCode: 404), 'padrao'), 'Você não tem acesso a este lote.');
      expect(mensagemAoCarregar(ServerException(message: 'x', statusCode: 403), 'padrao'), 'Você não tem acesso a este lote.');
    });
    test('outros erros mantem a mensagem da tela', () {
      expect(mensagemAoCarregar(ServerException(message: 'x', statusCode: 500), 'padrao'), 'padrao');
      expect(mensagemAoCarregar(Exception('x'), 'padrao'), 'padrao');
    });
  });
}
