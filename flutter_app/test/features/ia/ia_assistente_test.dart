import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/features/ia/domain/entities/ia_mensagem.dart';
import 'package:egranja_flutter/features/ia/presentation/providers/ia_assistente_provider.dart';
import 'package:egranja_flutter/features/ia/presentation/widgets/texto_ia.dart';

class _Api extends Mock implements ApiClient {}

void main() {
  setUpAll(() => registerFallbackValue(Duration.zero));

  group('histórico do assistente (D141)', () {
    test('vira conversa em ordem cronológica, com hora local', () {
      // O backend devolve a interação mais recente primeiro.
      final msgs = IAMensagem.conversaDoHistorico([
        {'id': '2', 'pergunta': 'E o peso?', 'resposta': 'R2', 'tipo': 'chat_assistente', 'created_at': '2027-01-02T13:00:00Z'},
        {'id': '1', 'pergunta': 'Como está?', 'resposta': 'R1', 'tipo': 'chat_assistente', 'created_at': '2027-01-02T12:00:00Z'},
      ]);
      expect(msgs.map((m) => m.texto), ['Como está?', 'R1', 'E o peso?', 'R2']);
      expect(msgs.first.remetente, 'usuario');
      expect(msgs.first.timestamp.isUtc, isFalse);
    });

    test('análise proativa aparece como "Análise do lote"', () {
      final msgs = IAMensagem.conversaDoHistorico([
        {'id': '1', 'pergunta': 'Analise proativa de indicadores', 'resposta': 'R', 'tipo': 'analise', 'created_at': '2027-01-02T12:00:00Z'},
      ]);
      expect(msgs.first.texto, 'Análise do lote');
    });
  });

  group('mensagens de erro claras', () {
    test('tempo esgotado, sem internet e consentimento', () {
      expect(mensagemErroIA(const NetworkException(code: 'TIMEOUT', message: 'x')).texto, contains('demorou demais'));
      expect(mensagemErroIA(const NetworkException()).texto, contains('Sem conexão'));
      final c = mensagemErroIA(const ServerException(code: 'CONSENTIMENTO_NECESSARIO', message: 'x', statusCode: 428));
      expect(c.consentimento, isTrue);
      expect(c.texto, contains('permissão'));
    });

    test('IA não configurada usa o texto do servidor', () {
      const m = 'O assistente de IA ainda não está configurado. Fale com o suporte do Granjex.';
      expect(mensagemErroIA(const ServerException(code: 'IA_INDISPONIVEL', message: m, statusCode: 503)).texto, m);
    });
  });

  group('envio', () {
    late _Api api;
    setUp(() => api = _Api());

    test('resposta traz provedor e ressalva separados do texto', () async {
      when(() => api.apiPost<Map<String, dynamic>>(any(),
              data: any(named: 'data'), fromJson: any(named: 'fromJson'), receiveTimeout: any(named: 'receiveTimeout')))
          .thenAnswer((_) async => const SuccessResponse(data: {
                'resposta': 'O lote está bem.',
                'provedor': 'Google Gemini',
                'ressalva': 'Confira com o técnico.',
              }));
      final n = IAAssistenteNotifier(api: api, loteId: 'l1');
      await n.enviarMensagem('Como está o lote?');
      expect(n.state.mensagens, hasLength(2));
      final r = n.state.mensagens.last;
      expect(r.texto, 'O lote está bem.');
      expect(r.provedor, 'Google Gemini');
      expect(r.ressalva, 'Confira com o técnico.');
      final args = verify(() => api.apiPost<Map<String, dynamic>>(any(),
          data: any(named: 'data'), fromJson: any(named: 'fromJson'), receiveTimeout: captureAny(named: 'receiveTimeout'))).captured;
      expect(args.single, tempoLimiteIA);
    });

    test('falha vira bolha de erro e "tentar de novo" reenvia sem duplicar a pergunta', () async {
      var chamadas = 0;
      when(() => api.apiPost<Map<String, dynamic>>(any(),
              data: any(named: 'data'), fromJson: any(named: 'fromJson'), receiveTimeout: any(named: 'receiveTimeout')))
          .thenAnswer((_) async {
        chamadas++;
        if (chamadas == 1) throw const NetworkException(code: 'TIMEOUT', message: 'x');
        return const SuccessResponse(data: {'resposta': 'Agora sim.'});
      });
      final n = IAAssistenteNotifier(api: api, loteId: 'l1');
      await n.enviarMensagem('Como está o lote?');
      expect(n.state.mensagens.last.erro, isTrue);
      expect(n.state.perguntaPendente, 'Como está o lote?');

      await n.tentarDeNovo();
      expect(n.state.mensagens.map((m) => m.texto), ['Como está o lote?', 'Agora sim.']);
      expect(n.state.perguntaPendente, isNull);
    });
  });

  testWidgets('TextoIA não mostra símbolos de markdown crus', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: TextoIA('## Situação geral\n\n*   Ventilação **forte** agora\n1. Confira a *água*\nTexto normal.', cor: Colors.black),
      ),
    ));
    final textos = tester.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join('\n');
    expect(textos, contains('Situação geral'));
    expect(textos, contains('Ventilação forte agora'));
    expect(textos, contains('Confira a água'));
    expect(textos, isNot(contains('#')));
    expect(textos, isNot(contains('**')));
    expect(textos, isNot(contains('*')));
  });
}
