// Modelos da trilha de auditoria do lote (D17).

DateTime? _data(dynamic v) => v == null ? null : DateTime.tryParse(v as String);

/// Falha de integridade encontrada na verificacao.
class ProblemaTrilha {
  final int seq;
  final String evento;
  final String codigo;
  final String mensagem;

  const ProblemaTrilha({
    required this.seq,
    required this.evento,
    required this.codigo,
    required this.mensagem,
  });

  factory ProblemaTrilha.fromJson(Map<String, dynamic> json) => ProblemaTrilha(
        seq: (json['seq'] as num?)?.toInt() ?? 0,
        evento: json['evento'] as String? ?? '',
        codigo: json['codigo'] as String? ?? '',
        mensagem: json['mensagem'] as String? ?? '',
      );
}

/// Elo da trilha.
class EloTrilha {
  final int seq;
  final String evento;
  final String hashAtual;
  final DateTime? criadoEm;

  const EloTrilha({
    required this.seq,
    required this.evento,
    required this.hashAtual,
    required this.criadoEm,
  });

  factory EloTrilha.fromJson(Map<String, dynamic> json) => EloTrilha(
        seq: (json['seq'] as num?)?.toInt() ?? 0,
        evento: json['evento'] as String? ?? '',
        hashAtual: json['hash_atual'] as String? ?? '',
        criadoEm: _data(json['created_at']),
      );

  /// Primeiros 12 caracteres do hash, para exibir.
  String get hashCurto =>
      hashAtual.length <= 12 ? hashAtual : '${hashAtual.substring(0, 12)}...';
}

/// Trilha completa com o resultado da verificacao feita pelo servidor.
class TrilhaCadeia {
  final bool integra;
  final int totalElos;
  final List<EloTrilha> cadeia;

  const TrilhaCadeia({
    required this.integra,
    required this.totalElos,
    required this.cadeia,
  });

  factory TrilhaCadeia.fromJson(Map<String, dynamic> json) => TrilhaCadeia(
        integra: json['integra'] as bool? ?? false,
        totalElos: (json['total_elos'] as num?)?.toInt() ?? 0,
        cadeia: ((json['cadeia'] as List<dynamic>?) ?? const [])
            .map((e) => EloTrilha.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Resultado de `GET /rastreabilidade/verificar`.
class TrilhaVerificacao {
  final bool integra;
  final int totalElos;
  final DateTime? verificadoEm;
  final List<ProblemaTrilha> problemas;

  const TrilhaVerificacao({
    required this.integra,
    required this.totalElos,
    required this.verificadoEm,
    required this.problemas,
  });

  factory TrilhaVerificacao.fromJson(Map<String, dynamic> json) =>
      TrilhaVerificacao(
        integra: json['integra'] as bool? ?? false,
        totalElos: (json['total_elos'] as num?)?.toInt() ?? 0,
        verificadoEm: _data(json['verificado_em']),
        problemas: ((json['problemas'] as List<dynamic>?) ?? const [])
            .map((e) => ProblemaTrilha.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Certificado da trilha: o que garante e o que nao garante.
class CertificadoTrilha {
  final bool integra;
  final int totalEventos;
  final String hashRaiz;
  final String hashFinal;
  final bool ancoraExterna;
  final Map<String, int> resumo;
  final List<String> garantias;
  final List<String> limitacoes;

  const CertificadoTrilha({
    required this.integra,
    required this.totalEventos,
    required this.hashRaiz,
    required this.hashFinal,
    required this.ancoraExterna,
    required this.resumo,
    required this.garantias,
    required this.limitacoes,
  });

  factory CertificadoTrilha.fromJson(Map<String, dynamic> json) {
    List<String> lista(dynamic v) =>
        ((v as List<dynamic>?) ?? const []).map((e) => e as String).toList();
    return CertificadoTrilha(
      integra: json['integra'] as bool? ?? false,
      totalEventos: (json['total_eventos'] as num?)?.toInt() ?? 0,
      hashRaiz: json['hash_raiz'] as String? ?? '',
      hashFinal: json['hash_final'] as String? ?? '',
      ancoraExterna: json['ancora_externa'] as bool? ?? false,
      resumo: {
        for (final e in ((json['resumo'] as Map<String, dynamic>?) ?? const {}).entries)
          e.key: (e.value as num).toInt(),
      },
      garantias: lista(json['garantias']),
      limitacoes: lista(json['limitacoes']),
    );
  }
}
