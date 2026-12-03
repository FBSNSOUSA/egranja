import 'package:flutter_test/flutter_test.dart';
import 'package:egranja_flutter/core/network/api_response.dart';

void main() {
  group('PaginationMeta (page, page_size, total)', () {
    test('fromJson le o formato v2', () {
      final meta = PaginationMeta.fromJson(
          {'page': 1, 'page_size': 20, 'total': 50});

      expect(meta.page, 1);
      expect(meta.pageSize, 20);
      expect(meta.total, 50);
      expect(meta.totalPages, 3);
      expect(meta.hasMore, isTrue);
    });

    test('fromJson aceita o formato legado (per_page/total_pages)', () {
      final meta = PaginationMeta.fromJson(
          {'page': 2, 'per_page': 10, 'total': 30, 'total_pages': 3});

      expect(meta.pageSize, 10);
      expect(meta.totalPages, 3);
    });

    test('ultima pagina nao tem mais', () {
      const meta = PaginationMeta(page: 3, pageSize: 10, total: 25);
      expect(meta.totalPages, 3);
      expect(meta.hasMore, isFalse);
    });

    test('lista vazia tem zero paginas', () {
      const meta = PaginationMeta(page: 1, pageSize: 20, total: 0);
      expect(meta.totalPages, 0);
      expect(meta.hasMore, isFalse);
    });

    test('toJson/fromJson round-trip', () {
      const original = PaginationMeta(page: 1, pageSize: 15, total: 100);
      final back = PaginationMeta.fromJson(original.toJson());
      expect(back.page, 1);
      expect(back.pageSize, 15);
      expect(back.total, 100);
      expect(original.toJson().containsKey('page_size'), isTrue);
    });
  });

  group('SuccessResponse', () {
    test('fromJson sem meta e sem campo success', () {
      final response = SuccessResponse<Map<String, dynamic>>.fromJson(
        {'data': {'nome': 'Teste'}},
        (data) => data as Map<String, dynamic>,
      );

      expect(response.data['nome'], 'Teste');
      expect(response.meta, isNull);
    });

    test('fromJson com meta de paginacao', () {
      final response = SuccessResponse<List<dynamic>>.fromJson(
        {
          'data': [
            {'id': '1'},
            {'id': '2'},
          ],
          'meta': {'page': 1, 'page_size': 10, 'total': 2},
        },
        (data) => data as List<dynamic>,
      );

      expect(response.data.length, 2);
      expect(response.meta!.total, 2);
    });
  });

  group('ApiError (formato {code, message, details})', () {
    test('fromJson sem details', () {
      final error = ApiError.fromJson(
          {'code': 'NOT_FOUND', 'message': 'Recurso nao encontrado'});

      expect(error.code, 'NOT_FOUND');
      expect(error.message, 'Recurso nao encontrado');
      expect(error.details, isEmpty);
      expect(error.fieldErrors, isEmpty);
    });

    test('details como objeto com fields', () {
      final error = ApiError.fromJson({
        'code': 'VALIDATION_ERROR',
        'message': 'Dados invalidos',
        'details': {
          'fields': {'email': 'E-mail invalido', 'senha': 'Muito curta'},
        },
      });

      expect(error.details['fields'], isA<Map>());
      expect(error.fieldErrors.map((e) => e.field),
          containsAll(['email', 'senha']));
    });

    test('details como objeto campo -> mensagem', () {
      final error = ApiError.fromJson({
        'code': 'VALIDATION_ERROR',
        'message': 'Dados invalidos',
        'details': {'quantidade': 'Deve ser maior que zero', 'limite': 10},
      });

      expect(error.fieldErrors.single.field, 'quantidade');
      expect(error.details['limite'], 10);
    });

    test('details legado como lista de {field, message}', () {
      final error = ApiError.fromJson({
        'code': 'VALIDATION_ERROR',
        'message': 'Erro de validacao',
        'details': [
          {'field': 'email', 'message': 'E-mail invalido'},
          {'field': 'senha', 'message': 'Muito curta'},
        ],
      });

      expect(error.fieldErrors.length, 2);
      expect(error.fieldErrors.first.field, 'email');
    });

    test('toJson omite details vazio', () {
      const error = ApiError(code: 'SERVER_ERROR', message: 'Erro interno');
      expect(error.toJson().containsKey('details'), isFalse);
    });

    test('tryParse reconhece {"error": {...}} e ignora outros corpos', () {
      expect(
        ApiError.tryParse({
          'error': {'code': 'FORBIDDEN', 'message': 'Sem permissao'}
        })!
            .code,
        'FORBIDDEN',
      );
      expect(ApiError.tryParse('texto'), isNull);
      expect(ApiError.tryParse({'data': 1}), isNull);
      expect(ApiError.tryParse({'error': 'string'}), isNull);
    });
  });

  group('ErrorResponse', () {
    test('fromJson le o envelope de erro', () {
      final response = ErrorResponse.fromJson({
        'error': {'code': 'AUTH_ERROR', 'message': 'Nao autorizado'},
      });

      expect(response.error.code, 'AUTH_ERROR');
      expect(response.toJson()['error']['code'], 'AUTH_ERROR');
    });
  });
}
