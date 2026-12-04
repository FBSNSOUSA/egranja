/// Gateway IoT cadastrado num galpão (D45). A API key e a senha MQTT só são
/// mostradas uma vez, na criação ([CredenciaisGateway]).
class IoTGateway {
  final String id;
  final String galpaoId;
  final String nome;
  final String apiKeyPrefixo;
  final String? mqttUsuario;
  final bool ativo;
  final DateTime? ultimoContatoEm;

  const IoTGateway({
    required this.id,
    required this.galpaoId,
    required this.nome,
    required this.apiKeyPrefixo,
    required this.ativo,
    this.mqttUsuario,
    this.ultimoContatoEm,
  });

  factory IoTGateway.fromJson(Map<String, dynamic> j) => IoTGateway(
        id: j['id'] as String,
        galpaoId: j['galpao_id'] as String? ?? '',
        nome: j['nome'] as String? ?? '',
        apiKeyPrefixo: j['api_key_prefixo'] as String? ?? '',
        mqttUsuario: j['mqtt_usuario'] as String?,
        ativo: j['ativo'] as bool? ?? false,
        ultimoContatoEm: j['ultimo_contato_em'] != null
            ? DateTime.parse(j['ultimo_contato_em'] as String).toLocal()
            : null,
      );
}

/// Credenciais devolvidas uma única vez ao cadastrar o gateway.
class CredenciaisGateway {
  final IoTGateway gateway;
  final String apiKey;
  final String? mqttUsuario;
  final String? mqttSenha;
  final String mqttTopico;
  final String httpEndpoint;

  const CredenciaisGateway({
    required this.gateway,
    required this.apiKey,
    required this.mqttTopico,
    required this.httpEndpoint,
    this.mqttUsuario,
    this.mqttSenha,
  });

  factory CredenciaisGateway.fromJson(Map<String, dynamic> j) => CredenciaisGateway(
        gateway: IoTGateway.fromJson(j['gateway'] as Map<String, dynamic>),
        apiKey: j['api_key'] as String,
        mqttUsuario: j['mqtt_usuario'] as String?,
        mqttSenha: j['mqtt_senha'] as String?,
        mqttTopico: j['mqtt_topico'] as String? ?? '',
        httpEndpoint: j['http_endpoint'] as String? ?? '',
      );
}

/// Estado real de um sensor (vem do backend; nunca simulado, IOT-011).
class IoTSensorStatus {
  final String tipo;
  final String status; // online | offline | desconhecido
  final int intervaloEsperadoS;
  final DateTime? ultimaLeituraEm;
  final double? ultimoValor;
  final int? bateriaPct;

  const IoTSensorStatus({
    required this.tipo,
    required this.status,
    required this.intervaloEsperadoS,
    this.ultimaLeituraEm,
    this.ultimoValor,
    this.bateriaPct,
  });

  factory IoTSensorStatus.fromJson(Map<String, dynamic> j) => IoTSensorStatus(
        tipo: j['tipo'] as String,
        status: j['status'] as String? ?? 'desconhecido',
        intervaloEsperadoS: (j['intervalo_esperado_s'] as num?)?.toInt() ?? 300,
        ultimaLeituraEm: j['ultima_leitura_em'] != null
            ? DateTime.parse(j['ultima_leitura_em'] as String).toLocal()
            : null,
        ultimoValor: (j['ultimo_valor'] as num?)?.toDouble(),
        bateriaPct: (j['bateria_pct'] as num?)?.toInt(),
      );
}
