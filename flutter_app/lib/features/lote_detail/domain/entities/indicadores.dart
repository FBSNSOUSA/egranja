/// Indicadores consolidados de um lote.
///
/// Todos os indices sao calculados no backend (DOM-020): o app so exibe.
/// GPD, desvio, CA (ICA) e IEP sao da data da ultima pesagem (D21); o peso de
/// hoje aparece apenas na [projecaoPeso]. Pesos em gramas.
///
/// Campos mapeados do DTO LoteIndicadoresResponse do backend Go.
class Indicadores {
  /// ID do lote.
  final String? loteId;

  /// Fuso da granja usado no calculo de "hoje" e da idade (D27).
  final String? timezone;

  /// Idade do lote em dias (alojamento = dia 0).
  final int diasDeVida;

  /// Semana de vida (dias 1-7 = semana 1).
  final int semanaDeVida;

  /// Quantidade de aves vivas no momento.
  final int avesVivas;

  /// Quantidade original de aves alojadas (campo `aves_alojadas`).
  final int avesAlojadas;

  /// Baixas acumuladas: mortes + eliminacoes (D25).
  final int mortalidadeTotal;

  /// Eliminacoes (refugo/descarte) contidas em [mortalidadeTotal].
  final int eliminacoes;

  /// Baixas de hoje.
  final int mortesHoje;

  /// Percentual de mortalidade acumulada (campo `mortalidade_pct`).
  final double mortalidadePct;

  /// Mortalidade acumulada aceitavel na semana atual (tabela 5.6).
  final double? mortalidadeAceitavelPct;

  /// Viabilidade do lote (percentual).
  final double viabilidade;

  // ── Pesagem de referencia ────────────────────────────────────────

  /// Data da ultima pesagem (AAAA-MM-DD...).
  final String? dataPesagem;

  /// Idade do lote na data da ultima pesagem.
  final int? idadePesagem;

  /// Dias desde a ultima pesagem.
  final int? diasDesdePesagem;

  /// Peso medio da ultima pesagem em gramas (campo `ultimo_peso_medio`).
  final double? ultimoPesoMedio;

  /// Peso padrao da linhagem na idade da pesagem (campo `peso_padrao_g`).
  final double? pesoPadraoG;

  /// Desvio percentual do peso em relacao ao padrao (campo `desvio_peso_pct`).
  final double? desvioPesoPct;

  /// `ave_a_ave` ou `grupo` (D24).
  final String? metodoPesagem;

  /// Coeficiente de variacao (%), so na pesagem ave a ave.
  final double? cvPct;

  /// Uniformidade (% de aves em +-10% da media), so na pesagem ave a ave.
  final double? uniformidadePct;

  /// Rotulo da curva usada, ex.: "Cobb 500 - curva mista" (D23).
  final String? curvaReferencia;

  /// Situacao da fonte da curva, ex.: "a validar".
  final String? curvaStatus;

  // ── Indices zootecnicos ──────────────────────────────────────────

  /// Ganho de peso diario em g/dia.
  final double? gpd;

  /// Conversao alimentar (racao / peso vivo total, D20).
  final double? ica;

  /// Eficiencia alimentar (1 / CA).
  final double? iea;

  /// Indice de eficiencia produtiva.
  final double? iep;

  /// Classificacao do IEP calculada no backend: Ruim, Regular, Bom, Excelente.
  final String? classificacaoIep;

  // ── Racao ─────────────────────────────────────────────────────────

  final double? consumoTotalRacaoKg;
  final double? recebidoTotalRacaoKg;
  final double? sobraRacaoKg;
  final double? saldoRacaoKg;

  /// Media de consumo dos ultimos 3 dias (D28).
  final double? consumoMedioRecenteKg;

  /// Dias de estoque pelo consumo recente (D28).
  final double? diasEstoqueRacao;

  /// Consumo de racao por ave em kg.
  final double? consumoRacaoPorAve;

  // ── Agua (ultimo dia registrado) ────────────────────────────────

  final String? dataAgua;
  final double? consumoAguaDiaL;
  final double? consumoAguaMlAve;

  /// Relacao agua/racao do dia (DOM-010).
  final double? relacaoAguaRacao;
  final double? relacaoAguaRacaoAcumulada;

  // ── Densidade ────────────────────────────────────────────────────

  final double? densidadeAvesM2;
  final double? densidadeKgM2;

  // ── Projecao e fechamento ────────────────────────────────────────

  /// Projecao de peso ate o abate (REQ-003).
  final ProjecaoPeso? projecaoPeso;

  /// Indicadores oficiais do fechamento (D22), so em lote finalizado.
  final FechamentoOficial? fechamento;

  const Indicadores({
    this.loteId,
    this.timezone,
    required this.diasDeVida,
    this.semanaDeVida = 0,
    required this.avesVivas,
    required this.avesAlojadas,
    required this.mortalidadeTotal,
    this.eliminacoes = 0,
    this.mortesHoje = 0,
    required this.mortalidadePct,
    this.mortalidadeAceitavelPct,
    required this.viabilidade,
    this.dataPesagem,
    this.idadePesagem,
    this.diasDesdePesagem,
    this.ultimoPesoMedio,
    this.pesoPadraoG,
    this.desvioPesoPct,
    this.metodoPesagem,
    this.cvPct,
    this.uniformidadePct,
    this.curvaReferencia,
    this.curvaStatus,
    this.gpd,
    this.ica,
    this.iea,
    this.iep,
    this.classificacaoIep,
    this.consumoTotalRacaoKg,
    this.recebidoTotalRacaoKg,
    this.sobraRacaoKg,
    this.saldoRacaoKg,
    this.consumoMedioRecenteKg,
    this.diasEstoqueRacao,
    this.consumoRacaoPorAve,
    this.dataAgua,
    this.consumoAguaDiaL,
    this.consumoAguaMlAve,
    this.relacaoAguaRacao,
    this.relacaoAguaRacaoAcumulada,
    this.densidadeAvesM2,
    this.densidadeKgM2,
    this.projecaoPeso,
    this.fechamento,
  });

  static double? _d(dynamic v) => (v as num?)?.toDouble();
  static int? _i(dynamic v) => (v as num?)?.toInt();

  factory Indicadores.fromJson(Map<String, dynamic> json) {
    return Indicadores(
      loteId: json['lote_id'] as String?,
      timezone: json['timezone'] as String?,
      diasDeVida: _i(json['dias_de_vida']) ?? 0,
      semanaDeVida: _i(json['semana_de_vida']) ?? 0,
      avesVivas: _i(json['aves_vivas']) ?? 0,
      avesAlojadas: _i(json['aves_alojadas']) ?? 0,
      mortalidadeTotal: _i(json['mortalidade_total']) ?? 0,
      eliminacoes: _i(json['eliminacoes']) ?? 0,
      mortesHoje: _i(json['mortes_hoje']) ?? 0,
      mortalidadePct: _d(json['mortalidade_pct']) ?? 0.0,
      mortalidadeAceitavelPct: _d(json['mortalidade_aceitavel_pct']),
      viabilidade: _d(json['viabilidade']) ?? 0.0,
      dataPesagem: json['data_pesagem'] as String?,
      idadePesagem: _i(json['idade_pesagem']),
      diasDesdePesagem: _i(json['dias_desde_pesagem']),
      ultimoPesoMedio: _d(json['ultimo_peso_medio']),
      pesoPadraoG: _d(json['peso_padrao_g']),
      desvioPesoPct: _d(json['desvio_peso_pct']),
      metodoPesagem: json['metodo_pesagem'] as String?,
      cvPct: _d(json['cv_pct']),
      uniformidadePct: _d(json['uniformidade_pct']),
      curvaReferencia: json['curva_referencia'] as String?,
      curvaStatus: json['curva_status'] as String?,
      gpd: _d(json['gpd']),
      ica: _d(json['ica']),
      iea: _d(json['iea']),
      iep: _d(json['iep']),
      classificacaoIep: json['classificacao_iep'] as String?,
      consumoTotalRacaoKg: _d(json['consumo_total_racao_kg']),
      recebidoTotalRacaoKg: _d(json['recebido_total_racao_kg']),
      sobraRacaoKg: _d(json['sobra_racao_kg']),
      saldoRacaoKg: _d(json['saldo_racao_kg']),
      consumoMedioRecenteKg: _d(json['consumo_medio_recente_kg']),
      diasEstoqueRacao: _d(json['dias_estoque_racao']),
      consumoRacaoPorAve: _d(json['consumo_racao_por_ave']),
      dataAgua: json['data_agua'] as String?,
      consumoAguaDiaL: _d(json['consumo_agua_dia_l']),
      consumoAguaMlAve: _d(json['consumo_agua_ml_ave']),
      relacaoAguaRacao: _d(json['relacao_agua_racao']),
      relacaoAguaRacaoAcumulada: _d(json['relacao_agua_racao_acumulada']),
      densidadeAvesM2: _d(json['densidade_aves_m2']),
      densidadeKgM2: _d(json['densidade_kg_m2']),
      projecaoPeso: json['projecao_peso'] is Map<String, dynamic>
          ? ProjecaoPeso.fromJson(json['projecao_peso'] as Map<String, dynamic>)
          : null,
      fechamento: json['fechamento'] is Map<String, dynamic>
          ? FechamentoOficial.fromJson(json['fechamento'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (loteId != null) 'lote_id': loteId,
      if (timezone != null) 'timezone': timezone,
      'dias_de_vida': diasDeVida,
      'semana_de_vida': semanaDeVida,
      'aves_vivas': avesVivas,
      'aves_alojadas': avesAlojadas,
      'mortalidade_total': mortalidadeTotal,
      'eliminacoes': eliminacoes,
      'mortes_hoje': mortesHoje,
      'mortalidade_pct': mortalidadePct,
      if (mortalidadeAceitavelPct != null) 'mortalidade_aceitavel_pct': mortalidadeAceitavelPct,
      'viabilidade': viabilidade,
      if (dataPesagem != null) 'data_pesagem': dataPesagem,
      if (idadePesagem != null) 'idade_pesagem': idadePesagem,
      if (diasDesdePesagem != null) 'dias_desde_pesagem': diasDesdePesagem,
      if (ultimoPesoMedio != null) 'ultimo_peso_medio': ultimoPesoMedio,
      if (pesoPadraoG != null) 'peso_padrao_g': pesoPadraoG,
      if (desvioPesoPct != null) 'desvio_peso_pct': desvioPesoPct,
      if (metodoPesagem != null) 'metodo_pesagem': metodoPesagem,
      if (cvPct != null) 'cv_pct': cvPct,
      if (uniformidadePct != null) 'uniformidade_pct': uniformidadePct,
      if (curvaReferencia != null) 'curva_referencia': curvaReferencia,
      if (curvaStatus != null) 'curva_status': curvaStatus,
      if (gpd != null) 'gpd': gpd,
      if (ica != null) 'ica': ica,
      if (iea != null) 'iea': iea,
      if (iep != null) 'iep': iep,
      if (classificacaoIep != null) 'classificacao_iep': classificacaoIep,
      if (consumoTotalRacaoKg != null) 'consumo_total_racao_kg': consumoTotalRacaoKg,
      if (recebidoTotalRacaoKg != null) 'recebido_total_racao_kg': recebidoTotalRacaoKg,
      if (sobraRacaoKg != null) 'sobra_racao_kg': sobraRacaoKg,
      if (saldoRacaoKg != null) 'saldo_racao_kg': saldoRacaoKg,
      if (consumoMedioRecenteKg != null) 'consumo_medio_recente_kg': consumoMedioRecenteKg,
      if (diasEstoqueRacao != null) 'dias_estoque_racao': diasEstoqueRacao,
      if (consumoRacaoPorAve != null) 'consumo_racao_por_ave': consumoRacaoPorAve,
      if (dataAgua != null) 'data_agua': dataAgua,
      if (consumoAguaDiaL != null) 'consumo_agua_dia_l': consumoAguaDiaL,
      if (consumoAguaMlAve != null) 'consumo_agua_ml_ave': consumoAguaMlAve,
      if (relacaoAguaRacao != null) 'relacao_agua_racao': relacaoAguaRacao,
      if (relacaoAguaRacaoAcumulada != null) 'relacao_agua_racao_acumulada': relacaoAguaRacaoAcumulada,
      if (densidadeAvesM2 != null) 'densidade_aves_m2': densidadeAvesM2,
      if (densidadeKgM2 != null) 'densidade_kg_m2': densidadeKgM2,
      if (projecaoPeso != null) 'projecao_peso': projecaoPeso!.toJson(),
      if (fechamento != null) 'fechamento': fechamento!.toJson(),
    };
  }
}

/// Projecao de peso do lote ate a data prevista de abate (REQ-003).
///
/// Campos mapeados do DTO ProjecaoPesoDTO do backend Go.
class ProjecaoPeso {
  /// Peso estimado na data prevista de abate (g).
  final double pesoEstimadoG;
  final String dataEstimada;
  final int? diasRestantes;

  /// Ritmo usado na projecao (g/dia).
  final double gpdG;

  /// `ritmo_entre_pesagens` ou `gpd_desde_alojamento`.
  final String? baseCalculo;

  /// Peso estimado para hoje (g), quando a pesagem nao e de hoje.
  final double? pesoHojeG;

  /// Peso padrao da linhagem na data prevista de abate (g).
  final double? pesoPadraoAbateG;

  /// Frase pronta em pt-BR ("Ao ritmo atual (GPD X g)...").
  final String mensagem;

  const ProjecaoPeso({
    required this.pesoEstimadoG,
    required this.dataEstimada,
    this.diasRestantes,
    required this.gpdG,
    this.baseCalculo,
    this.pesoHojeG,
    this.pesoPadraoAbateG,
    required this.mensagem,
  });

  factory ProjecaoPeso.fromJson(Map<String, dynamic> json) {
    return ProjecaoPeso(
      pesoEstimadoG: (json['peso_estimado_g'] as num?)?.toDouble() ?? 0.0,
      dataEstimada: json['data_estimada'] as String? ?? '',
      diasRestantes: (json['dias_restantes'] as num?)?.toInt(),
      gpdG: (json['gpd_g'] as num?)?.toDouble() ?? 0.0,
      baseCalculo: json['base_calculo'] as String?,
      pesoHojeG: (json['peso_hoje_g'] as num?)?.toDouble(),
      pesoPadraoAbateG: (json['peso_padrao_abate_g'] as num?)?.toDouble(),
      mensagem: json['mensagem'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'peso_estimado_g': pesoEstimadoG,
      'data_estimada': dataEstimada,
      if (diasRestantes != null) 'dias_restantes': diasRestantes,
      'gpd_g': gpdG,
      if (baseCalculo != null) 'base_calculo': baseCalculo,
      if (pesoHojeG != null) 'peso_hoje_g': pesoHojeG,
      if (pesoPadraoAbateG != null) 'peso_padrao_abate_g': pesoPadraoAbateG,
      'mensagem': mensagem,
    };
  }

  /// Diferenca (%) entre o peso projetado e o padrao no abate.
  double? get desvioPadraoAbatePct {
    final p = pesoPadraoAbateG;
    if (p == null || p <= 0) return null;
    return (pesoEstimadoG - p) / p * 100;
  }
}

/// Indicadores oficiais do abate (snapshot do fechamento, D22).
class FechamentoOficial {
  final String dataFechamento;
  final int idadeDias;
  final int avesAlojadas;
  final int avesEntregues;
  final int mortalidadeRegistrada;
  final int pesoEntregueG;
  final double pesoMedioEntregueG;
  final double racaoRecebidaKg;
  final double sobraRacaoKg;
  final double consumoLiquidoKg;
  final double viabilidadePct;
  final double mortalidadePct;
  final double? gpdG;
  final double? ca;
  final double? iea;
  final double? iep;
  final String? classificacaoIep;
  final double? densidadeKgM2;
  final String? carenciaJustificativa;

  const FechamentoOficial({
    required this.dataFechamento,
    required this.idadeDias,
    required this.avesAlojadas,
    required this.avesEntregues,
    required this.mortalidadeRegistrada,
    required this.pesoEntregueG,
    required this.pesoMedioEntregueG,
    required this.racaoRecebidaKg,
    required this.sobraRacaoKg,
    required this.consumoLiquidoKg,
    required this.viabilidadePct,
    required this.mortalidadePct,
    this.gpdG,
    this.ca,
    this.iea,
    this.iep,
    this.classificacaoIep,
    this.densidadeKgM2,
    this.carenciaJustificativa,
  });

  factory FechamentoOficial.fromJson(Map<String, dynamic> json) {
    double d(String k) => (json[k] as num?)?.toDouble() ?? 0.0;
    int i(String k) => (json[k] as num?)?.toInt() ?? 0;
    return FechamentoOficial(
      dataFechamento: json['data_fechamento'] as String? ?? '',
      idadeDias: i('idade_dias'),
      avesAlojadas: i('aves_alojadas'),
      avesEntregues: i('aves_entregues'),
      mortalidadeRegistrada: i('mortalidade_registrada'),
      pesoEntregueG: i('peso_entregue_g'),
      pesoMedioEntregueG: d('peso_medio_entregue_g'),
      racaoRecebidaKg: d('racao_recebida_kg'),
      sobraRacaoKg: d('sobra_racao_kg'),
      consumoLiquidoKg: d('consumo_liquido_kg'),
      viabilidadePct: d('viabilidade_pct'),
      mortalidadePct: d('mortalidade_pct'),
      gpdG: (json['gpd_g'] as num?)?.toDouble(),
      ca: (json['ca'] as num?)?.toDouble(),
      iea: (json['iea'] as num?)?.toDouble(),
      iep: (json['iep'] as num?)?.toDouble(),
      classificacaoIep: json['classificacao_iep'] as String?,
      densidadeKgM2: (json['densidade_kg_m2'] as num?)?.toDouble(),
      carenciaJustificativa: json['carencia_justificativa'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'data_fechamento': dataFechamento,
        'idade_dias': idadeDias,
        'aves_alojadas': avesAlojadas,
        'aves_entregues': avesEntregues,
        'mortalidade_registrada': mortalidadeRegistrada,
        'peso_entregue_g': pesoEntregueG,
        'peso_medio_entregue_g': pesoMedioEntregueG,
        'racao_recebida_kg': racaoRecebidaKg,
        'sobra_racao_kg': sobraRacaoKg,
        'consumo_liquido_kg': consumoLiquidoKg,
        'viabilidade_pct': viabilidadePct,
        'mortalidade_pct': mortalidadePct,
        if (gpdG != null) 'gpd_g': gpdG,
        if (ca != null) 'ca': ca,
        if (iea != null) 'iea': iea,
        if (iep != null) 'iep': iep,
        if (classificacaoIep != null) 'classificacao_iep': classificacaoIep,
        if (densidadeKgM2 != null) 'densidade_kg_m2': densidadeKgM2,
        if (carenciaJustificativa != null) 'carencia_justificativa': carenciaJustificativa,
      };
}
