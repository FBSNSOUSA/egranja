// Modelos de privacidade (D60, D61): aviso versionado, consentimentos e status.

/// Uma secao do aviso de privacidade.
class SecaoAviso {
  final String titulo;
  final String texto;

  const SecaoAviso({required this.titulo, required this.texto});

  factory SecaoAviso.fromJson(Map<String, dynamic> json) => SecaoAviso(
        titulo: json['titulo'] as String? ?? '',
        texto: json['texto'] as String? ?? '',
      );
}

/// Aviso de privacidade vigente (`GET /privacidade/aviso`, publico).
class AvisoPrivacidade {
  final String versao;
  final String titulo;
  final List<SecaoAviso> secoes;
  final String encarregadoEmail;

  const AvisoPrivacidade({
    required this.versao,
    required this.titulo,
    required this.secoes,
    required this.encarregadoEmail,
  });

  factory AvisoPrivacidade.fromJson(Map<String, dynamic> json) {
    return AvisoPrivacidade(
      versao: json['versao'] as String,
      titulo: json['titulo'] as String? ?? 'Aviso de Privacidade',
      secoes: ((json['secoes'] as List<dynamic>?) ?? const [])
          .map((e) => SecaoAviso.fromJson(e as Map<String, dynamic>))
          .toList(),
      encarregadoEmail: json['encarregado_email'] as String? ?? '',
    );
  }
}

/// Tipos de consentimento aceitos pelo backend.
class TipoConsentimento {
  TipoConsentimento._();

  static const iaExterna = 'ia_externa';
  static const audioImagem = 'audio_imagem';
  static const whatsapp = 'whatsapp';

  /// Rotulo curto de cada tipo.
  static String rotulo(String tipo) {
    switch (tipo) {
      case iaExterna:
        return 'IA externa';
      case audioImagem:
        return 'Áudio e imagem';
      case whatsapp:
        return 'WhatsApp';
    }
    return tipo;
  }
}

/// Estado de um consentimento do usuario.
class Consentimento {
  final String tipo;
  final String descricao;
  final bool concedido;

  const Consentimento({
    required this.tipo,
    required this.descricao,
    required this.concedido,
  });

  factory Consentimento.fromJson(Map<String, dynamic> json) => Consentimento(
        tipo: json['tipo'] as String,
        descricao: json['descricao'] as String? ?? '',
        concedido: json['concedido'] as bool? ?? false,
      );
}

/// Situacao de privacidade do usuario (`GET /privacidade/status`).
class PrivacidadeStatus {
  final String versaoAtual;
  final String? versaoAceita;
  final bool aceiteVigente;
  final List<Consentimento> consentimentos;

  const PrivacidadeStatus({
    required this.versaoAtual,
    required this.versaoAceita,
    required this.aceiteVigente,
    required this.consentimentos,
  });

  factory PrivacidadeStatus.fromJson(Map<String, dynamic> json) {
    return PrivacidadeStatus(
      versaoAtual: json['versao_atual'] as String,
      versaoAceita: json['versao_aceita'] as String?,
      aceiteVigente: json['aceite_vigente'] as bool? ?? false,
      consentimentos: ((json['consentimentos'] as List<dynamic>?) ?? const [])
          .map((e) => Consentimento.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
