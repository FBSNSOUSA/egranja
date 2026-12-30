/// Registro de mortalidade diaria de um lote.
///
/// Campos mapeados a partir do endpoint GET /lotes/{id}/mortalidades.
/// Backend retorna: id, lote_id, data, quantidade, causa, tipo_baixa, grupo_ficha, observacao?, created_at.
class Mortalidade {
  final String id;
  final String loteId;
  final String data;

  /// Quantidade de aves mortas.
  final int quantidade;

  /// Causa da mortalidade.
  final String causa;

  bool get eliminado => tipoBaixa == 'eliminado';

  /// Tipo de baixa: `natural` ou `eliminado` (D110).
  final String tipoBaixa;

  /// Linha da ficha (natural, locomotor, refugo_caquetico, outros), quando
  /// o servidor já classificou.
  final String? grupoFicha;

  /// Observacao adicional (opcional).
  final String? observacao;

  final String createdAt;

  const Mortalidade({
    required this.id,
    required this.loteId,
    required this.data,
    required this.quantidade,
    required this.causa,
    this.tipoBaixa = 'natural',
    this.grupoFicha,
    this.observacao,
    required this.createdAt,
  });

  factory Mortalidade.fromJson(Map<String, dynamic> json) {
    return Mortalidade(
      id: json['id'] as String,
      loteId: json['lote_id'] as String,
      data: json['data'] as String,
      quantidade: (json['quantidade'] as num).toInt(),
      causa: json['causa'] as String? ?? 'Indefinida',
      tipoBaixa: json['tipo_baixa'] as String? ?? 'natural',
      grupoFicha: json['grupo_ficha'] as String?,
      observacao: json['observacao'] as String?,
      createdAt: json['created_at'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'lote_id': loteId,
      'data': data,
      'quantidade': quantidade,
      'causa': causa,
      'tipo_baixa': tipoBaixa,
      if (grupoFicha != null) 'grupo_ficha': grupoFicha,
      if (observacao != null) 'observacao': observacao,
      'created_at': createdAt,
    };
  }
}
