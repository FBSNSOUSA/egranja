/// Payload para criacao de um novo lote.
class NovoLotePayload {
  final String galpaoId;
  final String dataAlojamento;
  final String dataPrevistaAbate;
  final int quantidade;
  final String tipo;
  final String? linhagem;
  final double pesoInicialG;

  /// Justificativa para alojar antes do fim do vazio sanitário (I1).
  final String? vazioJustificativa;

  /// Identificação na integradora (D102). Sem cama, o servidor usa a do lote
  /// anterior do galpão + 1.
  final String? codigoIntegradora;
  final int? camaCiclo;
  final String? tecnicoId;

  const NovoLotePayload({
    this.vazioJustificativa,
    required this.galpaoId,
    required this.dataAlojamento,
    required this.dataPrevistaAbate,
    required this.quantidade,
    required this.tipo,
    this.linhagem,
    required this.pesoInicialG,
    this.codigoIntegradora,
    this.camaCiclo,
    this.tecnicoId,
  });

  /// Converte para JSON para envio a API.
  Map<String, dynamic> toJson() {
    final codigo = codigoIntegradora?.trim();
    return {
      'galpao_id': galpaoId,
      'data_alojamento': dataAlojamento,
      'data_prevista_abate': dataPrevistaAbate,
      'quantidade': quantidade,
      'tipo': tipo,
      'linhagem': ?linhagem,
      'peso_inicial_g': pesoInicialG,
      'vazio_justificativa': ?vazioJustificativa,
      if (codigo != null && codigo.isNotEmpty) 'codigo_integradora': codigo,
      'cama_ciclo': ?camaCiclo,
      'tecnico_id': ?tecnicoId,
    };
  }
}
