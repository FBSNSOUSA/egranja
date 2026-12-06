import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/auth/secure_storage.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/network/cobranca_avisos.dart';
import 'package:egranja_flutter/features/conta/data/conta_api.dart';
import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';

import 'conta_fixtures.dart';

class MockSecureStorage extends Mock implements SecureStorage {}

class MockAuthService extends Mock implements AuthService {}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final ResponseBody Function(RequestOptions o) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  late MockSecureStorage storage;
  late MockAuthService auth;

  setUp(() {
    storage = MockSecureStorage();
    auth = MockAuthService();
    when(() => storage.getAccessToken()).thenAnswer((_) async => 'tok');
  });

  (ContaApi, _Adapter) build(ResponseBody Function(RequestOptions o) h) {
    final adapter = _Adapter(h);
    final dio = Dio(BaseOptions(baseUrl: 'http://api.test/api/v1'))..httpClientAdapter = adapter;
    return (ContaApi(ApiClient(authService: auth, storage: storage, dio: dio)), adapter);
  }

  test('registrar envia perfil e as duas versoes de aceite', () async {
    final (api, ad) = build((_) => _json(201, {
          'data': {'message': 'Conta criada!'}
        }));
    final msg = await api.registrar(
      nome: 'Maria',
      email: 'm@x.com',
      telefone: '49999990000',
      senha: 'senha-forte',
      perfil: 'tecnico',
      aceitePrivacidadeVersao: 'v-aviso',
      aceiteTermoUsoVersao: 'v-termo',
    );
    expect(msg, 'Conta criada!');
    final body = ad.requests.single.data as Map;
    expect(ad.requests.single.path, '/auth/register');
    expect(body['perfil'], 'tecnico');
    expect(body['aceite_privacidade_versao'], 'v-aviso');
    expect(body['aceite_termo_uso_versao'], 'v-termo');
    expect(body.containsKey('plano_id'), isFalse);
  });

  test('estadoConta le situacao, uso de galpoes, plano e planos disponiveis', () async {
    final (api, ad) = build((_) => _json(200, {'data': estadoJson(situacao: 'trial', emUso: 4, comFatura: true)}));
    final e = await api.estadoConta();
    expect(ad.requests.single.path, '/conta/plano');
    expect(e.situacao, 'trial');
    expect(e.galpoesEmUso, 4);
    expect(e.limiteGalpoes, 5);
    expect(e.plano?.nome, 'Familiar');
    expect(e.planosDisponiveis, hasLength(4));
    expect(e.planosDisponiveis.last.maxGalpoes, isNull);
    expect(e.faturaEmAberto?.emAberto, isTrue);
    expect(e.diasTrialRestantes(DateTime(2026, 12, 18)), 2);
  });

  test('assinar envia plano, forma e documento', () async {
    final (api, ad) = build((_) => _json(200, {'data': estadoJson()}));
    await api.assinar(planoId: 'pl-familiar', formaPagamento: 'boleto', cpfCnpj: '529.982.247-25');
    final r = ad.requests.single;
    expect(r.method, 'POST');
    expect(r.path, '/conta/plano/assinar');
    final body = r.data as Map;
    expect(body['plano_id'], 'pl-familiar');
    expect(body['forma_pagamento'], 'boleto');
    expect(body['cpf_cnpj'], isNotNull);
  });

  test('criarCooperado devolve o cooperado e o link do convite', () async {
    final (api, ad) = build((_) => _json(201, {
          'data': {'cooperado': cooperadosJson[1], 'convite': conviteLinkJson}
        }));
    final r = await api.criarCooperado(const NovoCooperado(
      nome: 'Rosa Lima',
      email: 'rosa@x.com',
      telefone: '49998880002',
      granjaNome: 'Granja Lima',
      cidade: 'Seara',
      estado: 'SC',
      galpoes: [(nome: 'Galpão 1', capacidade: 12000)],
    ));
    expect(r.cooperado.convidado, isTrue);
    expect(r.convite.link, contains('/convite/'));
    expect(r.convite.emailEnviado, isTrue);
    final body = ad.requests.single.data as Map;
    expect(body['declaracao_autorizacao'], isTrue);
    expect((body['galpoes'] as List).single, {'nome': 'Galpão 1', 'capacidade': 12000});
  });

  test('402 ESCRITA_BLOQUEADA vira ServerException e e publicado para o aviso global', () async {
    final (api, _) = build((_) => _json(402, {
          'error': {'code': 'ESCRITA_BLOQUEADA', 'message': 'Assinatura bloqueada.'}
        }));
    final avisos = <ServerException>[];
    final sub = CobrancaAvisos.stream.listen(avisos.add);
    addTearDown(sub.cancel);

    await expectLater(
      api.cancelar(),
      throwsA(isA<ServerException>().having((e) => e.code, 'code', 'ESCRITA_BLOQUEADA')),
    );
    await Future<void>.delayed(Duration.zero);
    expect(avisos.single.code, 'ESCRITA_BLOQUEADA');
  });

  test('mensagemConta traduz os codigos de negocio', () {
    expect(
      mensagemConta(const ServerException(code: 'PLANO_INSUFICIENTE', message: 'x', statusCode: 422)),
      contains('galpões'),
    );
    expect(mensagemConta(const ServerException(code: 'ULTIMO_GESTOR', message: 'x')), contains('gestor'));
    expect(mensagemConta(const ServerException(code: 'OUTRO', message: 'Mensagem do servidor')), 'Mensagem do servidor');
  });
}
