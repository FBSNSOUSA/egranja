/// Payload para finalizar um lote (D22, D26).
///
/// Enviado via PATCH /lotes/{id}/finalizar. Pesos em gramas (DOM-018): a tela
/// pede o peso entregue em kg e converte com [kgParaGramas].
///
/// Campos mapeados do DTO FinalizarLoteRequest do backend Go.
class FinalizarLotePayload {
  /// Data de finalizacao no formato YYYY-MM-DD.
  final String dataFinalizacao;

  /// Quantidade de aves entregues ao abate.
  final int avesEntregues;

  /// Peso total entregue em gramas (campo `peso_entregue_g`).
  final int pesoEntregueG;

  /// Sobra de racao em kg, se houver (campo `sobra_racao_kg`).
  final double? sobraRacaoKg;

  /// Lanca a sobra como "sobra_lote_anterior" no proximo lote do galpao (D112).
  final bool transferirSobra;

  /// Justificativa para abater com medicamento em carencia (D26).
  final String? carenciaJustificativa;

  const FinalizarLotePayload({
    required this.dataFinalizacao,
    required this.avesEntregues,
    required this.pesoEntregueG,
    this.sobraRacaoKg,
    this.transferirSobra = false,
    this.carenciaJustificativa,
  });

  /// Converte kg (com casas decimais) em gramas inteiras.
  static int kgParaGramas(double kg) => (kg * 1000).round();

  FinalizarLotePayload comJustificativa(String justificativa) => FinalizarLotePayload(
        dataFinalizacao: dataFinalizacao,
        avesEntregues: avesEntregues,
        pesoEntregueG: pesoEntregueG,
        sobraRacaoKg: sobraRacaoKg,
        transferirSobra: transferirSobra,
        carenciaJustificativa: justificativa,
      );

  Map<String, dynamic> toJson() {
    return {
      'data_finalizacao': dataFinalizacao,
      'aves_entregues': avesEntregues,
      'peso_entregue_g': pesoEntregueG,
      if (sobraRacaoKg != null) 'sobra_racao_kg': sobraRacaoKg,
      if (transferirSobra) 'transferir_sobra': true,
      if (carenciaJustificativa != null) 'justificativa_carencia': carenciaJustificativa,
    };
  }
}

/// Resultado da finalizacao.
sealed class ResultadoFinalizacao {
  const ResultadoFinalizacao();
}

/// Lote finalizado; [fechamento] traz os indicadores oficiais (JSON do backend).
class FinalizacaoOk extends ResultadoFinalizacao {
  final Map<String, dynamic>? fechamento;
  const FinalizacaoOk(this.fechamento);
}

/// Bloqueado por medicamento em carencia (409 LOTE_EM_CARENCIA): precisa de
/// justificativa. [medicamentos] traz os nomes e a data de liberacao.
class FinalizacaoEmCarencia extends ResultadoFinalizacao {
  final List<String> medicamentos;
  const FinalizacaoEmCarencia(this.medicamentos);
}

/// Erro com mensagem para o usuario.
class FinalizacaoErro extends ResultadoFinalizacao {
  final String mensagem;
  const FinalizacaoErro(this.mensagem);
}
