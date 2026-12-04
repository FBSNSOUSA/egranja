/// Item da central de notificações (D42). Vem de `GET /notificacoes` e,
/// ao vivo, do WebSocket `/ws/usuario`.
class Notificacao {
  final String id;
  final String tipo;
  final String prioridade; // baixa | normal | alta | critica
  final String titulo;
  final String corpo;
  final Map<String, dynamic> dados;
  final DateTime createdAt;
  final DateTime? lidaEm;

  const Notificacao({
    required this.id,
    required this.tipo,
    required this.prioridade,
    required this.titulo,
    required this.corpo,
    required this.createdAt,
    this.dados = const {},
    this.lidaEm,
  });

  bool get lida => lidaEm != null;

  /// Caminho do app aberto ao tocar (ex.: `/chat/<lote>`), se houver.
  String? get rota {
    final r = dados['rota'];
    return r is String && r.startsWith('/') ? r : null;
  }

  factory Notificacao.fromJson(Map<String, dynamic> json) => Notificacao(
        id: json['id'] as String,
        tipo: json['tipo'] as String? ?? 'sistema',
        prioridade: json['prioridade'] as String? ?? 'normal',
        titulo: json['titulo'] as String? ?? '',
        corpo: json['corpo'] as String? ?? '',
        dados: json['dados'] is Map<String, dynamic>
            ? json['dados'] as Map<String, dynamic>
            : const {},
        createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
        lidaEm: json['lida_em'] != null
            ? DateTime.parse(json['lida_em'] as String).toLocal()
            : null,
      );

  Notificacao marcarLida(DateTime quando) => Notificacao(
        id: id,
        tipo: tipo,
        prioridade: prioridade,
        titulo: titulo,
        corpo: corpo,
        dados: dados,
        createdAt: createdAt,
        lidaEm: lidaEm ?? quando,
      );
}

/// Escolha de canais para um tipo de notificação.
class PreferenciaNotificacao {
  final String tipo;
  final String rotulo;
  final bool push;
  final bool email;

  const PreferenciaNotificacao({
    required this.tipo,
    required this.rotulo,
    required this.push,
    required this.email,
  });

  factory PreferenciaNotificacao.fromJson(Map<String, dynamic> json) =>
      PreferenciaNotificacao(
        tipo: json['tipo'] as String,
        rotulo: json['rotulo'] as String? ?? json['tipo'] as String,
        push: json['push'] as bool? ?? false,
        email: json['email'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {'tipo': tipo, 'push': push, 'email': email};

  PreferenciaNotificacao copyWith({bool? push, bool? email}) =>
      PreferenciaNotificacao(
        tipo: tipo,
        rotulo: rotulo,
        push: push ?? this.push,
        email: email ?? this.email,
      );
}

/// Credenciais para assinar o próprio tópico no ntfy (deny-all).
class AssinaturaPush {
  final String servidorUrl;
  final String topico;
  final String token;
  final DateTime expiraEm;

  const AssinaturaPush({
    required this.servidorUrl,
    required this.topico,
    required this.token,
    required this.expiraEm,
  });

  factory AssinaturaPush.fromJson(Map<String, dynamic> json) => AssinaturaPush(
        servidorUrl: json['servidor_url'] as String? ?? '',
        topico: json['topico'] as String,
        token: json['token'] as String,
        expiraEm: DateTime.parse(json['expira_em'] as String),
      );
}
