import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/core/websocket/websocket_message.dart';
import 'package:egranja_flutter/features/clima/domain/entities/previsao.dart';
import 'package:egranja_flutter/features/clima/presentation/providers/clima_provider.dart';
import 'package:egranja_flutter/features/iot/presentation/providers/iot_dashboard_provider.dart';

class MockApi extends Mock implements ApiClient {}

const previsaoJson = {
  'galpao_id': 'g1',
  'horaria': [
    {'hora': '2026-12-03T12:00', 'temperatura': 27.5, 'umidade': 60, 'probabilidade_precipitacao': 10, 'precipitacao_mm': 0, 'vento_kmh': 5, 'vento_direcao': 90}
  ],
  'diaria': [
    {'data': '2026-12-03', 'temperatura_max': 30, 'temperatura_min': 18, 'precipitacao_mm': 0, 'vento_max_kmh': 10}
  ],
  'updated_at': '2026-12-03T12:00:00Z',
  'stale': false,
};

void main() {
  group('MET-001: clima nunca mostra previsao inventada', () {
    test('sem dado real, mostra erro e nenhuma previsao', () async {
      final api = MockApi();
      when(() => api.apiGet<PrevisaoResponse>(any(), fromJson: any(named: 'fromJson')))
          .thenThrow(const ServerException(statusCode: 503, message: 'x'));
      when(() => api.apiGet<List<AlertaClimatico>>(any(), fromJson: any(named: 'fromJson')))
          .thenAnswer((_) async => const SuccessResponse(data: <AlertaClimatico>[]));
      final n = ClimaNotifier(api: api, galpaoId: 'g1');
      await n.fetch();
      expect(n.state.previsao, isNull);
      expect(n.state.errorMessage, isNotNull);
    });

    test('falha depois de um dado real: mantem o real marcado como antigo', () async {
      final api = MockApi();
      final real = PrevisaoResponse.fromJson(Map<String, dynamic>.from(previsaoJson));
      expect(real.atualizadoEm, isNotNull);
      when(() => api.apiGet<PrevisaoResponse>(any(), fromJson: any(named: 'fromJson')))
          .thenAnswer((_) async => SuccessResponse(data: real));
      when(() => api.apiGet<List<AlertaClimatico>>(any(), fromJson: any(named: 'fromJson')))
          .thenAnswer((_) async => const SuccessResponse(data: <AlertaClimatico>[]));
      final n = ClimaNotifier(api: api, galpaoId: 'g1');
      await n.fetch();
      expect(n.state.previsao!.stale, isFalse);

      when(() => api.apiGet<PrevisaoResponse>(any(), fromJson: any(named: 'fromJson')))
          .thenThrow(const NetworkException());
      await n.fetch();
      expect(n.state.previsao!.stale, isTrue);
      expect(n.state.previsao!.atual.temperatura, 27.5, reason: 'o valor e o real, nao simulado');
    });
  });

  group('IoT ao vivo (D45, REQ-008)', () {
    test('leitura do WebSocket atualiza o sensor e acumula historico; alerta abre e fecha', () {
      final n = IoTDashboardNotifier(api: MockApi(), galpaoId: 'g1');
      n.aplicarFrame(const WSMessage(type: WSTipo.iotLeitura, data: {
        'galpao_id': 'g1',
        'leituras': [
          {'sensor_tipo': 'temperatura', 'valor': 26.0, 'unidade': '°C', 'timestamp': '2026-12-03T12:00:00Z'}
        ],
      }));
      n.aplicarFrame(const WSMessage(type: WSTipo.iotLeitura, data: {
        'leituras': [
          {'sensor_tipo': 'temperatura', 'valor': 34.0, 'unidade': '°C', 'timestamp': '2026-12-03T12:05:00Z'}
        ],
      }));
      final t = n.state.sensores.single;
      expect(t.valor, 34.0);
      expect(t.historico24h, [26.0, 34.0]);
      expect(n.state.ultimaLeitura, DateTime.parse('2026-12-03T12:05:00Z'));

      n.aplicarFrame(const WSMessage(type: WSTipo.iotAlerta,
          data: {'sensor_tipo': 'temperatura', 'aberto': true, 'mensagem': 'Temperatura alta'}));
      expect(n.state.alertas['temperatura'], 'Temperatura alta');
      n.aplicarFrame(const WSMessage(type: WSTipo.iotAlerta, data: {'sensor_tipo': 'temperatura', 'aberto': false}));
      expect(n.state.alertas, isEmpty);
    });
  });

  group('upload por bytes (IA-004, SEC-016)', () {
    test('envia lote e contexto e devolve o id da midia', () async {
      final api = MockApi();
      when(() => api.apiUploadBytes(any(), any(), any(), fields: any(named: 'fields'))).thenAnswer((_) async =>
          const SuccessResponse(data: {'id': 'm1', 'url': 'http://s/x', 'content_type': 'image/png', 'tamanho': 3}));
      final m = await MediaUploadHelper(apiClient: api)
          .enviarBytes(bytes: [1, 2, 3], contentType: 'image/png', fileName: 'f.png', loteId: 'l1');
      expect(m.id, 'm1');
      verify(() => api.apiUploadBytes([1, 2, 3], 'image/png', 'f.png', fields: {'lote_id': 'l1', 'contexto': 'chat'})).called(1);
      expect(MediaUploadHelper.tipoPorNome('a.M4A'), 'audio/mp4');
      expect(MediaUploadHelper.tipoPorNome('a.webm'), 'audio/webm');
    });
  });
}
