// Protocolo WebSocket do eGranja (igual ao backend, internal/websocket).
//
// Todo frame carrega exatamente um JSON {"type": "...", "data": {...}}
// (IOT-004). Tipos recebidos:
//   message      mensagem do chat (MensagemResponse)
//   typing/read  indicadores do chat
//   error        erro so para quem enviou ({"code","message"})
//   notificacao  item da central de notificacoes (sala /ws/usuario)
//   iot_leitura  leituras ao vivo do galpao (sala /ws/galpoes/:id)
//   iot_alerta   alerta de sensor aberto/fechado
//   iot_sensor   sensor online/offline

/// Tipos de frame conhecidos.
abstract final class WSTipo {
  static const message = 'message';
  static const typing = 'typing';
  static const read = 'read';
  static const heartbeat = 'heartbeat';
  static const error = 'error';
  static const notificacao = 'notificacao';
  static const iotLeitura = 'iot_leitura';
  static const iotAlerta = 'iot_alerta';
  static const iotSensor = 'iot_sensor';
}

/// Um frame do WebSocket.
class WSMessage {
  final String type;
  final Map<String, dynamic> data;

  const WSMessage({required this.type, this.data = const {}});

  /// Converte um frame recebido. Lança [FormatException] se não for o envelope.
  factory WSMessage.fromJson(Map<String, dynamic> json) {
    final type = json['type'];
    if (type is! String || type.isEmpty) {
      throw const FormatException('frame sem "type"');
    }
    final data = json['data'];
    return WSMessage(
      type: type,
      data: data is Map<String, dynamic> ? data : const {},
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        if (data.isNotEmpty) 'data': data,
      };

  /// Mensagem de chat de texto (cliente -> servidor).
  factory WSMessage.texto(String conteudo) => WSMessage(
        type: WSTipo.message,
        data: {'tipo': 'texto', 'conteudo': conteudo},
      );

  /// Mensagem de chat com mídia já enviada por /upload.
  factory WSMessage.midia({required String tipo, required String midiaId}) =>
      WSMessage(type: WSTipo.message, data: {'tipo': tipo, 'midia_id': midiaId});

  @override
  String toString() => 'WSMessage($type)';
}
