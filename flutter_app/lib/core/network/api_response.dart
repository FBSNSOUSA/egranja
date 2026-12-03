// Tipos de resposta padronizados da API eGranja (convenção v2, seção 2 do
// prompt de execução e D12).
//
// - Sucesso:   `{ "data": T, "meta"?: { "page", "page_size", "total" } }`
// - Erro:      `{ "error": { "code": "SNAKE_CASE", "message": "pt-BR",
//                            "details": { ... } } }`
//
// O parser também aceita o formato legado do backend (`success`, `per_page`,
// `total_pages` e `details` como lista de `{field, message}`), porque a
// migração do backend (P1-A) acontece em paralelo.

/// Metadados de paginação (`?page=&page_size=`).
class PaginationMeta {
  final int page;
  final int pageSize;
  final int total;

  const PaginationMeta({
    required this.page,
    required this.pageSize,
    required this.total,
  });

  /// Total de páginas, calculado a partir de [total] e [pageSize].
  int get totalPages {
    if (pageSize <= 0) return total > 0 ? 1 : 0;
    return (total + pageSize - 1) ~/ pageSize;
  }

  /// Indica se existe uma próxima página.
  bool get hasMore => page < totalPages;

  factory PaginationMeta.fromJson(Map<String, dynamic> json) {
    final page = (json['page'] as num?)?.toInt() ?? 1;
    final pageSize =
        ((json['page_size'] ?? json['per_page']) as num?)?.toInt() ?? 0;
    var total = (json['total'] as num?)?.toInt() ?? 0;
    // Formato legado sem `total` confiável: deriva de total_pages.
    final legacyTotalPages = (json['total_pages'] as num?)?.toInt();
    if (json['total'] == null && legacyTotalPages != null) {
      total = legacyTotalPages * pageSize;
    }
    return PaginationMeta(page: page, pageSize: pageSize, total: total);
  }

  Map<String, dynamic> toJson() => {
        'page': page,
        'page_size': pageSize,
        'total': total,
      };
}

/// Resposta de sucesso da API.
class SuccessResponse<T> {
  final T data;
  final PaginationMeta? meta;

  const SuccessResponse({
    required this.data,
    this.meta,
  });

  factory SuccessResponse.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic json) fromJsonT,
  ) {
    final meta = json['meta'];
    return SuccessResponse<T>(
      data: fromJsonT(json['data']),
      meta: meta is Map<String, dynamic> ? PaginationMeta.fromJson(meta) : null,
    );
  }
}

/// Erro de validação de um campo.
class FieldError {
  final String field;
  final String message;

  const FieldError({
    required this.field,
    required this.message,
  });

  factory FieldError.fromJson(Map<String, dynamic> json) {
    return FieldError(
      field: json['field'] as String,
      message: json['message'] as String,
    );
  }

  Map<String, dynamic> toJson() => {'field': field, 'message': message};
}

/// Corpo de erro da API: `{code, message, details}`.
class ApiError {
  final String code;
  final String message;

  /// Detalhes livres enviados pelo backend (objeto JSON).
  final Map<String, dynamic> details;

  const ApiError({
    required this.code,
    required this.message,
    this.details = const {},
  });

  factory ApiError.fromJson(Map<String, dynamic> json) {
    final rawDetails = json['details'];
    Map<String, dynamic> details;
    if (rawDetails is Map<String, dynamic>) {
      details = rawDetails;
    } else if (rawDetails is List) {
      // Formato legado: lista de {field, message}.
      details = {
        'fields': {
          for (final e in rawDetails.whereType<Map<String, dynamic>>())
            if (e['field'] is String) e['field'] as String: e['message'],
        },
      };
    } else {
      details = const {};
    }
    return ApiError(
      code: (json['code'] as String?) ?? 'UNKNOWN_ERROR',
      message: (json['message'] as String?) ??
          'Ocorreu um erro inesperado. Tente novamente.',
      details: details,
    );
  }

  /// Tenta extrair um [ApiError] de um corpo de resposta qualquer.
  /// Retorna `null` se o corpo não estiver no formato `{"error": {...}}`.
  static ApiError? tryParse(dynamic body) {
    if (body is! Map<String, dynamic>) return null;
    final error = body['error'];
    if (error is! Map<String, dynamic>) return null;
    try {
      return ApiError.fromJson(error);
    } catch (_) {
      return null;
    }
  }

  /// Erros por campo (`campo → mensagem`).
  ///
  /// Aceita `details.fields` como objeto ou lista de `{field, message}`, e
  /// também `details` diretamente como `campo → mensagem`.
  List<FieldError> get fieldErrors {
    final fields = details['fields'];
    if (fields is Map) {
      return [
        for (final e in fields.entries)
          if (e.value is String)
            FieldError(field: e.key.toString(), message: e.value as String),
      ];
    }
    if (fields is List) {
      return [
        for (final e in fields.whereType<Map<String, dynamic>>())
          if (e['field'] is String && e['message'] is String)
            FieldError.fromJson(e),
      ];
    }
    return [
      for (final e in details.entries)
        if (e.value is String) FieldError(field: e.key, message: e.value as String),
    ];
  }

  Map<String, dynamic> toJson() => {
        'code': code,
        'message': message,
        if (details.isNotEmpty) 'details': details,
      };
}

/// Resposta de erro padrão da API: `{"error": {...}}`.
class ErrorResponse {
  final ApiError error;

  const ErrorResponse({required this.error});

  factory ErrorResponse.fromJson(Map<String, dynamic> json) {
    return ErrorResponse(
      error: ApiError.fromJson(json['error'] as Map<String, dynamic>),
    );
  }

  Map<String, dynamic> toJson() => {'error': error.toJson()};
}
