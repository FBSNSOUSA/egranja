/// Modelos do dashboard, do comparativo (REQ-005) e da análise do lote
/// (predição de peso e anomalias, REQ-007). Os números vêm prontos do
/// backend (IndicadoresService.Calcular): o app só exibe, nunca recalcula.
library;

double? _d(dynamic v) => (v as num?)?.toDouble();
int _i(dynamic v) => (v as num?)?.toInt() ?? 0;

/// Resumo de um lote no painel. Pesos em gramas.
class PainelLote {
  const PainelLote({
    required this.loteId,
    required this.granjaId,
    required this.granjaNome,
    required this.galpaoId,
    required this.galpaoNome,
    required this.status,
    required this.diasDeVida,
    required this.avesAlojadas,
    required this.avesVivas,
    required this.mortalidadePct,
    required this.viabilidade,
    this.ica,
    this.iep,
    this.classificacaoIep,
    this.gpd,
    this.pesoMedioG,
    this.pesoPadraoG,
    this.desvioPesoPct,
    this.rankingIep,
  });

  final String loteId;
  final String granjaId;
  final String granjaNome;
  final String galpaoId;
  final String galpaoNome;
  final String status;
  final int diasDeVida;
  final int avesAlojadas;
  final int avesVivas;
  final double mortalidadePct;
  final double viabilidade;
  final double? ica;
  final double? iep;
  final String? classificacaoIep;
  final double? gpd;
  final double? pesoMedioG;
  final double? pesoPadraoG;
  final double? desvioPesoPct;
  final int? rankingIep;

  bool get ativo => status == 'ativo';

  factory PainelLote.fromJson(Map<String, dynamic> j) => PainelLote(
        loteId: j['lote_id'] as String,
        granjaId: j['granja_id'] as String? ?? '',
        granjaNome: j['granja_nome'] as String? ?? '',
        galpaoId: j['galpao_id'] as String? ?? '',
        galpaoNome: j['galpao_nome'] as String? ?? '',
        status: j['status'] as String? ?? 'ativo',
        diasDeVida: _i(j['dias_de_vida']),
        avesAlojadas: _i(j['aves_alojadas']),
        avesVivas: _i(j['aves_vivas']),
        mortalidadePct: _d(j['mortalidade_pct']) ?? 0,
        viabilidade: _d(j['viabilidade']) ?? 0,
        ica: _d(j['ica']),
        iep: _d(j['iep']),
        classificacaoIep: j['classificacao_iep'] as String?,
        gpd: _d(j['gpd']),
        pesoMedioG: _d(j['peso_medio_g']),
        pesoPadraoG: _d(j['peso_padrao_g']),
        desvioPesoPct: _d(j['desvio_peso_pct']),
        rankingIep: (j['ranking_iep'] as num?)?.toInt(),
      );
}

/// Agregado de uma granja (médias dos lotes que têm o indicador).
class PainelGranja {
  const PainelGranja({
    required this.id,
    required this.nome,
    required this.totalGalpoes,
    required this.totalLotes,
    required this.totalLotesAtivos,
    required this.totalAves,
    required this.totalAvesVivas,
    required this.mortalidadePct,
    required this.lotes,
    this.latitude,
    this.longitude,
    this.icaMedio,
    this.iepMedio,
    this.gpdMedio,
    this.desvioPesoMedioPct,
    this.rankingIep,
  });

  final String id;
  final String nome;
  final double? latitude;
  final double? longitude;
  final int totalGalpoes;
  final int totalLotes;
  final int totalLotesAtivos;
  final int totalAves;
  final int totalAvesVivas;
  final double mortalidadePct;
  final double? icaMedio;
  final double? iepMedio;
  final double? gpdMedio;
  final double? desvioPesoMedioPct;
  final int? rankingIep;
  final List<PainelLote> lotes;

  factory PainelGranja.fromJson(Map<String, dynamic> j) => PainelGranja(
        id: j['id'] as String,
        nome: j['nome'] as String? ?? '',
        latitude: _d(j['latitude']),
        longitude: _d(j['longitude']),
        totalGalpoes: _i(j['total_galpaos'] ?? j['total_galpoes']),
        totalLotes: _i(j['total_lotes']),
        totalLotesAtivos: _i(j['total_lotes_ativos']),
        totalAves: _i(j['total_aves']),
        totalAvesVivas: _i(j['total_aves_vivas']),
        mortalidadePct: _d(j['mortalidade_pct']) ?? 0,
        icaMedio: _d(j['ica_medio']),
        iepMedio: _d(j['iep_medio']),
        gpdMedio: _d(j['gpd_medio']),
        desvioPesoMedioPct: _d(j['desvio_peso_medio_pct']),
        rankingIep: (j['ranking_iep'] as num?)?.toInt(),
        lotes: ((j['lotes'] as List?) ?? const [])
            .map((e) => PainelLote.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// `GET /granjas/dashboard`.
class PainelDashboard {
  const PainelDashboard({
    required this.totalGranjas,
    required this.totalGalpoes,
    required this.totalLotesAtivos,
    required this.totalAves,
    required this.totalAvesVivas,
    required this.mortalidadeMedia,
    required this.granjas,
    this.icaMedio,
    this.iepMedio,
    this.gpdMedio,
  });

  final int totalGranjas;
  final int totalGalpoes;
  final int totalLotesAtivos;
  final int totalAves;
  final int totalAvesVivas;
  final double mortalidadeMedia;
  final double? icaMedio;
  final double? iepMedio;
  final double? gpdMedio;
  final List<PainelGranja> granjas;

  factory PainelDashboard.fromJson(Map<String, dynamic> j) => PainelDashboard(
        totalGranjas: _i(j['total_granjas']),
        totalGalpoes: _i(j['total_galpaos'] ?? j['total_galpoes']),
        totalLotesAtivos: _i(j['total_lotes_ativos']),
        totalAves: _i(j['total_aves']),
        totalAvesVivas: _i(j['total_aves_vivas']),
        mortalidadeMedia: _d(j['mortalidade_media']) ?? 0,
        icaMedio: _d(j['ica_medio']),
        iepMedio: _d(j['iep_medio']),
        gpdMedio: _d(j['gpd_medio']),
        granjas: ((j['granjas'] as List?) ?? const [])
            .map((e) => PainelGranja.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// `GET /granjas/comparativo`.
class PainelComparativo {
  const PainelComparativo({required this.granjas, required this.lotes});

  final List<PainelGranja> granjas;
  final List<PainelLote> lotes;

  factory PainelComparativo.fromJson(Map<String, dynamic> j) =>
      PainelComparativo(
        granjas: ((j['granjas'] as List?) ?? const [])
            .map((e) => PainelGranja.fromJson(e as Map<String, dynamic>))
            .toList(),
        lotes: ((j['lotes'] as List?) ?? const [])
            .map((e) => PainelLote.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Texto opcional da IA; sem provedor, [indisponivel] diz o motivo.
class ExplicacaoIa {
  const ExplicacaoIa({this.texto, this.provedor, this.externo = false, this.ressalva, this.indisponivel});

  final String? texto;
  final String? provedor;
  final bool externo;
  final String? ressalva;
  final String? indisponivel;

  bool get temTexto => texto != null && texto!.isNotEmpty;

  factory ExplicacaoIa.fromJson(Map<String, dynamic> j) => ExplicacaoIa(
        texto: j['texto'] as String?,
        provedor: j['provedor'] as String?,
        externo: j['externo'] as bool? ?? false,
        ressalva: j['ressalva'] as String?,
        indisponivel: j['indisponivel'] as String?,
      );

  /// Mensagem pt-BR para o motivo de não haver texto.
  String? get mensagemIndisponivel {
    switch (indisponivel) {
      case null:
      case '':
        return null;
      case 'sem_provedor':
        return 'Nenhum provedor de IA configurado. Os números acima continuam válidos.';
      case 'limite_diario':
        return 'Limite diário de consultas à IA atingido.';
      case 'consentimento':
        return 'Para usar IA externa, aceite o envio de dados em Privacidade.';
      default:
        return 'A explicação da IA não está disponível agora.';
    }
  }
}

class PontoCurvaPeso {
  const PontoCurvaPeso({required this.idade, required this.pesoG, this.padraoG, required this.observado});
  final int idade;
  final double pesoG;
  final double? padraoG;
  final bool observado;

  factory PontoCurvaPeso.fromJson(Map<String, dynamic> j) => PontoCurvaPeso(
        idade: _i(j['idade']),
        pesoG: _d(j['peso_g']) ?? 0,
        padraoG: _d(j['padrao_g']),
        observado: j['observado'] as bool? ?? false,
      );
}

/// Predição de peso (gramas).
class PredicaoPeso {
  const PredicaoPeso({
    required this.idadeAlvo,
    required this.pesoPrevistoG,
    required this.bandaMinG,
    required this.bandaMaxG,
    required this.fatorAjuste,
    required this.confianca,
    required this.confiancaPct,
    required this.pesagensUsadas,
    required this.curva,
    this.pesoPadraoG,
    this.desvioPadraoPct,
  });

  final int idadeAlvo;
  final double pesoPrevistoG;
  final double bandaMinG;
  final double bandaMaxG;
  final double? pesoPadraoG;
  final double? desvioPadraoPct;
  final double fatorAjuste;
  final String confianca; // alta, media, baixa
  final int confiancaPct;
  final int pesagensUsadas;
  final List<PontoCurvaPeso> curva;

  String get confiancaRotulo => switch (confianca) {
        'alta' => 'alta',
        'media' => 'média',
        _ => 'baixa',
      };

  factory PredicaoPeso.fromJson(Map<String, dynamic> j) => PredicaoPeso(
        idadeAlvo: _i(j['idade_alvo']),
        pesoPrevistoG: _d(j['peso_previsto_g']) ?? 0,
        bandaMinG: _d(j['banda_min_g']) ?? 0,
        bandaMaxG: _d(j['banda_max_g']) ?? 0,
        pesoPadraoG: _d(j['peso_padrao_g']),
        desvioPadraoPct: _d(j['desvio_padrao_pct']),
        fatorAjuste: _d(j['fator_ajuste']) ?? 1,
        confianca: j['confianca'] as String? ?? 'baixa',
        confiancaPct: _i(j['confianca_pct']),
        pesagensUsadas: _i(j['pesagens_usadas']),
        curva: ((j['curva'] as List?) ?? const [])
            .map((e) => PontoCurvaPeso.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class PredicaoResposta {
  const PredicaoResposta({this.predicao, this.motivo, this.explicacao});
  final PredicaoPeso? predicao;
  final String? motivo;
  final ExplicacaoIa? explicacao;

  factory PredicaoResposta.fromJson(Map<String, dynamic> j) => PredicaoResposta(
        predicao: j['predicao'] == null
            ? null
            : PredicaoPeso.fromJson(j['predicao'] as Map<String, dynamic>),
        motivo: j['motivo'] as String?,
        explicacao: j['explicacao'] == null
            ? null
            : ExplicacaoIa.fromJson(j['explicacao'] as Map<String, dynamic>),
      );
}

class AnomaliaLote {
  const AnomaliaLote({
    required this.tipo,
    required this.severidade,
    required this.data,
    required this.valor,
    required this.referencia,
    required this.variacaoPct,
    required this.unidade,
    required this.mensagem,
  });

  final String tipo; // agua_queda, racao_queda, mortalidade_alta
  final String severidade; // atencao, critica
  final DateTime? data;
  final double valor;
  final double referencia;
  final double variacaoPct;
  final String unidade;
  final String mensagem;

  bool get critica => severidade == 'critica';

  String get titulo => switch (tipo) {
        'agua_queda' => 'Queda no consumo de água',
        'racao_queda' => 'Queda no consumo de ração',
        'mortalidade_alta' => 'Mortalidade acima do normal',
        _ => 'Anomalia',
      };

  factory AnomaliaLote.fromJson(Map<String, dynamic> j) => AnomaliaLote(
        tipo: j['tipo'] as String? ?? '',
        severidade: j['severidade'] as String? ?? 'atencao',
        data: DateTime.tryParse(j['data'] as String? ?? ''),
        valor: _d(j['valor']) ?? 0,
        referencia: _d(j['referencia']) ?? 0,
        variacaoPct: _d(j['variacao_pct']) ?? 0,
        unidade: j['unidade'] as String? ?? '',
        mensagem: j['mensagem'] as String? ?? '',
      );
}

class AnomaliasResposta {
  const AnomaliasResposta({required this.anomalias, this.explicacao});
  final List<AnomaliaLote> anomalias;
  final ExplicacaoIa? explicacao;

  factory AnomaliasResposta.fromJson(Map<String, dynamic> j) => AnomaliasResposta(
        anomalias: ((j['anomalias'] as List?) ?? const [])
            .map((e) => AnomaliaLote.fromJson(e as Map<String, dynamic>))
            .toList(),
        explicacao: j['explicacao'] == null
            ? null
            : ExplicacaoIa.fromJson(j['explicacao'] as Map<String, dynamic>),
      );
}
