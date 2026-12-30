/// Movimentos de ração da ficha (D112).
abstract final class MovimentoRacao {
  static const recebimentoFabrica = 'recebimento_fabrica';
  static const sobraLoteAnterior = 'sobra_lote_anterior';
  static const recebidoCriador = 'recebido_criador';
  static const transferidoCriador = 'transferido_criador';
  static const sobraFinal = 'sobra_final';

  /// Movimentos que o formulário oferece (a sobra final é lançada na
  /// finalização do lote).
  static const formulario = [recebimentoFabrica, recebidoCriador, transferidoCriador, sobraLoteAnterior];

  static String rotulo(String m) => switch (m) {
        recebimentoFabrica => 'Recebida da fábrica',
        sobraLoteAnterior => 'Sobra do lote anterior',
        recebidoCriador => 'Recebida de outro criador',
        transferidoCriador => 'Transferida a outro criador',
        sobraFinal => 'Sobra final',
        _ => m,
      };

  /// O tipo de ração é obrigatório (servidor: TIPO_RACAO_OBRIGATORIO).
  static bool exigeTipo(String m) => m == recebimentoFabrica || m == recebidoCriador;

  /// Movimento entre criadores (pede o nome do parceiro).
  static bool entreCriadores(String m) => m == recebidoCriador || m == transferidoCriador;
}

/// Registro de movimento de ração (recebimento, sobra, entre criadores).
///
/// Campos mapeados a partir do endpoint GET /lotes/{id}/feed_receipts
/// e do DTO FeedReceiptResponse do backend Go.
class RecebimentoRacao {
  final String id;
  final String loteId;
  final String dataRecebimento;

  /// Quantidade recebida em kg.
  final double quantidadeKg;

  /// ID do tipo de racao (opcional).
  final String? tipoRacaoId;

  /// Nome do tipo de racao (opcional, retornado pelo backend via join).
  final String? tipoRacaoNome;

  /// Fornecedor da racao (opcional).
  final String? fornecedor;

  /// Numero do lote da racao (opcional).
  final String? loteRacao;

  /// Movimento de ração (D112): recebimento_fabrica, sobra_lote_anterior,
  /// recebido_criador, transferido_criador ou sobra_final.
  final String movimento;

  /// Nota fiscal digitada ou da NF-e confirmada.
  final String? nfNumero;
  final String? nfSerie;

  /// Outro criador (recebido ou transferido entre criadores).
  final String? contraparteNome;
  final String? contraparteCodigo;
  final String? observacao;

  /// Entrada no estoque do lote (a transferência a outro criador e a sobra
  /// final saem).
  bool get entrada => movimento != MovimentoRacao.transferidoCriador && movimento != MovimentoRacao.sobraFinal;

  final String createdAt;

  const RecebimentoRacao({
    required this.id,
    required this.loteId,
    required this.dataRecebimento,
    required this.quantidadeKg,
    this.tipoRacaoId,
    this.tipoRacaoNome,
    this.fornecedor,
    this.loteRacao,
    required this.movimento,
    this.nfNumero,
    this.nfSerie,
    this.contraparteNome,
    this.contraparteCodigo,
    this.observacao,
    required this.createdAt,
  });

  factory RecebimentoRacao.fromJson(Map<String, dynamic> json) {
    return RecebimentoRacao(
      id: json['id'] as String,
      loteId: json['lote_id'] as String,
      dataRecebimento: json['data_recebimento'] as String,
      quantidadeKg: (json['quantidade_kg'] as num).toDouble(),
      tipoRacaoId: json['tipo_racao_id'] as String?,
      tipoRacaoNome: json['tipo_racao_nome'] as String?,
      fornecedor: json['fornecedor'] as String?,
      loteRacao: json['lote_racao'] as String?,
      movimento: json['movimento'] as String? ?? MovimentoRacao.recebimentoFabrica,
      nfNumero: json['nf_numero'] as String?,
      nfSerie: json['nf_serie'] as String?,
      contraparteNome: json['contraparte_nome'] as String?,
      contraparteCodigo: json['contraparte_codigo'] as String?,
      observacao: json['observacao'] as String?,
      createdAt: json['created_at'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'lote_id': loteId,
      'data_recebimento': dataRecebimento,
      'quantidade_kg': quantidadeKg,
      if (tipoRacaoId != null) 'tipo_racao_id': tipoRacaoId,
      if (tipoRacaoNome != null) 'tipo_racao_nome': tipoRacaoNome,
      if (fornecedor != null) 'fornecedor': fornecedor,
      if (loteRacao != null) 'lote_racao': loteRacao,
      'movimento': movimento,
      if (nfNumero != null) 'nf_numero': nfNumero,
      if (nfSerie != null) 'nf_serie': nfSerie,
      if (contraparteNome != null) 'contraparte_nome': contraparteNome,
      if (contraparteCodigo != null) 'contraparte_codigo': contraparteCodigo,
      if (observacao != null) 'observacao': observacao,
      'created_at': createdAt,
    };
  }
}

/// Registro de consumo diario de racao de um lote.
///
/// Campos mapeados a partir do endpoint GET /lotes/{id}/feed_consumptions
/// e do DTO FeedConsumptionResponse do backend Go.
class ConsumoRacao {
  final String id;
  final String loteId;
  final String data;

  /// Quantidade consumida em kg.
  final double quantidadeKg;

  /// Tipo de ração consumido (opcional, D112).
  final String? tipoRacaoId;

  final String createdAt;

  const ConsumoRacao({
    required this.id,
    required this.loteId,
    required this.data,
    required this.quantidadeKg,
    this.tipoRacaoId,
    required this.createdAt,
  });

  factory ConsumoRacao.fromJson(Map<String, dynamic> json) {
    return ConsumoRacao(
      id: json['id'] as String,
      loteId: json['lote_id'] as String,
      data: json['data'] as String,
      quantidadeKg: (json['quantidade_kg'] as num).toDouble(),
      tipoRacaoId: json['tipo_racao_id'] as String?,
      createdAt: json['created_at'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'lote_id': loteId,
      'data': data,
      'quantidade_kg': quantidadeKg,
      if (tipoRacaoId != null) 'tipo_racao_id': tipoRacaoId,
      'created_at': createdAt,
    };
  }
}

/// Nome do tipo de ração para exibir: os dados de referência do banco não têm
/// acento ("Pre-Inicial", "Finalizacao"; D96 não muda as migrations).
String nomeTipoRacao(String nome) {
  switch (nome.trim().toLowerCase()) {
    case 'pre-inicial':
      return 'Pré-inicial';
    case 'inicial':
      return 'Inicial';
    case 'crescimento':
      return 'Crescimento';
    case 'finalizacao':
      return 'Finalização';
    default:
      return nome;
  }
}
