import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/auth/secure_storage.dart';
import 'package:egranja_flutter/core/constants/api_constants.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';

/// Operador que pode entrar no terminal (tem PIN).
class OperadorTerminal {
  final String usuarioId;
  final String nome;

  const OperadorTerminal({required this.usuarioId, required this.nome});

  factory OperadorTerminal.fromJson(Map<String, dynamic> j) =>
      OperadorTerminal(usuarioId: '${j['usuario_id']}', nome: '${j['nome'] ?? ''}');
}

/// Resposta do login por PIN.
class LoginTerminal {
  final String accessToken;
  final User usuario;
  final String galpaoId;
  final String granjaId;

  const LoginTerminal({required this.accessToken, required this.usuario, required this.galpaoId, required this.granjaId});
}

/// Rotas públicas do terminal (chave do dispositivo em `X-Terminal-Key`, sem
/// JWT). O PIN é conferido no servidor, então o login exige rede; o registro
/// diário depois dele funciona offline pelo Drift e pelo sync.
class TerminalApi {
  final Dio _dio;
  final SecureStorage _storage;

  TerminalApi({required SecureStorage storage, Dio? dio})
      : _storage = storage,
        _dio = dio ??
            Dio(BaseOptions(
              baseUrl: ApiConstants.baseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 15),
              headers: {'Accept': 'application/json'},
            ));

  static const _headerChave = 'X-Terminal-Key';

  Never _falha(DioException e, String padrao) {
    final corpo = e.response?.data;
    if (corpo is Map && corpo['error'] is Map) {
      final err = (corpo['error'] as Map).cast<String, dynamic>();
      throw ServerException(
        code: '${err['code'] ?? 'SERVER_ERROR'}',
        message: '${err['message'] ?? padrao}',
        statusCode: e.response?.statusCode,
        details: ((err['details'] as Map?) ?? const {}).cast<String, dynamic>(),
      );
    }
    if (e.response == null) throw const NetworkException();
    throw ServerException(message: padrao, statusCode: e.response?.statusCode);
  }

  Future<List<OperadorTerminal>> operadores(String chave) async {
    try {
      final r = await _dio.get<dynamic>('/terminal/operadores', options: Options(headers: {_headerChave: chave}));
      // A resposta traz `{terminal: {...}, operadores: [...]}`.
      final raiz = ((r.data as Map)['data'] as Map).cast<String, dynamic>();
      final data = (raiz['operadores'] as List?) ?? const [];
      return [for (final o in data) OperadorTerminal.fromJson((o as Map).cast<String, dynamic>())];
    } on DioException catch (e) {
      _falha(e, 'Não foi possível carregar os operadores.');
    }
  }

  /// Entra com o PIN. Grava o token curto (sem refresh) e o usuário.
  Future<LoginTerminal> login(String chave, String usuarioId, String pin) async {
    try {
      final r = await _dio.post<dynamic>(
        '/terminal/login',
        data: {'usuario_id': usuarioId, 'pin': pin},
        options: Options(headers: {_headerChave: chave}),
      );
      final d = ((r.data as Map)['data'] as Map).cast<String, dynamic>();
      final u = (d['usuario'] as Map).cast<String, dynamic>();
      // tipo 'terminal' marca a sessão: o roteador a mantém na tela do terminal.
      final usuario = User(id: '${u['id']}', nome: '${u['nome'] ?? ''}', tipo: 'terminal');
      final token = '${d['access_token']}';
      await _storage.saveAccessToken(token);
      await _storage.saveUser(jsonEncode(usuario.toJson()));
      return LoginTerminal(accessToken: token, usuario: usuario, galpaoId: '${d['galpao_id']}', granjaId: '${d['granja_id']}');
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw const AuthException(code: 'PIN_INVALIDO', message: 'Operador ou PIN inválido.');
      }
      _falha(e, 'Não foi possível entrar.');
    }
  }
}
