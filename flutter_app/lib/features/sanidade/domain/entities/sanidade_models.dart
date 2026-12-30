// Modelos de sanidade do P2-E: GTA, carencia, biosseguridade e vacinas
// programadas (REQ-006, DOM-013).

DateTime? _data(dynamic v) => v == null ? null : DateTime.tryParse(v as String);

/// Medicamento que impede o abate na data prevista (carencia, D26).
class MedicamentoCarencia {
  final String id;
  final String nome;
  final int carenciaDias;
  final DateTime? liberacaoEm;
  final bool emTratamento;

  const MedicamentoCarencia({
    required this.id,
    required this.nome,
    required this.carenciaDias,
    required this.liberacaoEm,
    required this.emTratamento,
  });

  factory MedicamentoCarencia.fromJson(Map<String, dynamic> json) {
    return MedicamentoCarencia(
      id: json['id'] as String? ?? '',
      nome: json['medicamento'] as String? ?? '',
      carenciaDias: (json['periodo_carencia_dias'] as num?)?.toInt() ?? 0,
      liberacaoEm: _data(json['liberacao_em']),
      emTratamento: json['em_tratamento'] as bool? ?? false,
    );
  }

  /// Texto curto: "Enrofloxacina: libera em 12/03" ou "em tratamento".
  String get resumo {
    if (emTratamento || liberacaoEm == null) {
      return '$nome: ainda em tratamento ($carenciaDias dias de carência)';
    }
    final d = liberacaoEm!;
    final dia = d.day.toString().padLeft(2, '0');
    final mes = d.month.toString().padLeft(2, '0');
    return '$nome: liberado em $dia/$mes/${d.year}';
  }
}

/// GTA registrada no lote (o Granjex registra; quem emite é o órgão estadual).
class Gta {
  final String id;

  /// `entrada` (pintos chegando) ou `saida` (aves para o abate) (D106).
  final String direcao;
  final String? numero;
  final String procedenciaNome;
  final String destinoNome;
  final String finalidade;
  final int quantidade;
  final int? machos;
  final int? femeas;
  final DateTime? dataEmissao;
  final DateTime? validade;
  final DateTime? dataAbate;
  final String? placa;
  final String? certificadoSanitario;
  final String? justificativaCarencia;

  const Gta({
    required this.id,
    this.direcao = 'saida',
    required this.numero,
    required this.procedenciaNome,
    required this.destinoNome,
    required this.finalidade,
    required this.quantidade,
    this.machos,
    this.femeas,
    required this.dataEmissao,
    this.validade,
    required this.dataAbate,
    this.placa,
    required this.certificadoSanitario,
    required this.justificativaCarencia,
  });

  factory Gta.fromJson(Map<String, dynamic> json) => Gta(
        id: json['id'] as String,
        direcao: json['direcao'] as String? ?? 'saida',
        numero: json['numero'] as String?,
        procedenciaNome: json['procedencia_nome'] as String? ?? '',
        destinoNome: json['destino_nome'] as String? ?? '',
        finalidade: json['finalidade'] as String? ?? '',
        quantidade: (json['quantidade'] as num?)?.toInt() ?? 0,
        machos: (json['machos'] as num?)?.toInt(),
        femeas: (json['femeas'] as num?)?.toInt(),
        dataEmissao: _data(json['data_emissao']),
        validade: _data(json['validade']),
        dataAbate: _data(json['data_abate']),
        placa: json['placa'] as String?,
        certificadoSanitario: json['certificado_sanitario'] as String?,
        justificativaCarencia: json['justificativa_carencia'] as String?,
      );

  bool get entrada => direcao == 'entrada';

  bool get emitidaEmCarencia =>
      justificativaCarencia != null && justificativaCarencia!.isNotEmpty;
}

/// Resumo do lote para a GTA (`GET /lotes/:id/gta`).
class GtaResumo {
  final String galpao;
  final DateTime? dataPrevistaAbate;
  final int avesAlojadas;
  final int avesVivas;
  final bool emCarencia;
  final List<MedicamentoCarencia> carencia;
  final List<Gta> gtas;

  const GtaResumo({
    required this.galpao,
    required this.dataPrevistaAbate,
    required this.avesAlojadas,
    required this.avesVivas,
    required this.emCarencia,
    required this.carencia,
    required this.gtas,
  });

  factory GtaResumo.fromJson(Map<String, dynamic> json) => GtaResumo(
        galpao: json['galpao'] as String? ?? '',
        dataPrevistaAbate: _data(json['data_prevista_abate']),
        avesAlojadas: (json['aves_alojadas'] as num?)?.toInt() ?? 0,
        avesVivas: (json['aves_vivas'] as num?)?.toInt() ?? 0,
        emCarencia: json['em_carencia'] as bool? ?? false,
        carencia: ((json['carencia'] as List<dynamic>?) ?? const [])
            .map((e) => MedicamentoCarencia.fromJson(e as Map<String, dynamic>))
            .toList(),
        gtas: ((json['gtas'] as List<dynamic>?) ?? const [])
            .map((e) => Gta.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Item do catalogo de biosseguridade.
class ItemBiosseguranca {
  final String codigo;
  final String descricao;

  const ItemBiosseguranca({required this.codigo, required this.descricao});

  factory ItemBiosseguranca.fromJson(Map<String, dynamic> json) =>
      ItemBiosseguranca(
        codigo: json['codigo'] as String,
        descricao: json['descricao'] as String? ?? '',
      );
}

/// Checklist de biosseguridade ja registrado.
class ChecklistBiosseguranca {
  final String id;
  final DateTime? data;
  final int conformes;
  final int total;
  final double score;

  const ChecklistBiosseguranca({
    required this.id,
    required this.data,
    required this.conformes,
    required this.total,
    required this.score,
  });

  factory ChecklistBiosseguranca.fromJson(Map<String, dynamic> json) =>
      ChecklistBiosseguranca(
        id: json['id'] as String,
        data: _data(json['data']),
        conformes: (json['conformes'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
        score: (json['score'] as num?)?.toDouble() ?? 0,
      );
}

/// Vacina agendada no calendario do lote.
class VacinaProgramada {
  final String id;
  final String vacina;
  final DateTime dataPrevista;
  final String status; // pendente | aplicada | cancelada
  final bool atrasada;

  const VacinaProgramada({
    required this.id,
    required this.vacina,
    required this.dataPrevista,
    required this.status,
    required this.atrasada,
  });

  factory VacinaProgramada.fromJson(Map<String, dynamic> json) =>
      VacinaProgramada(
        id: json['id'] as String,
        vacina: json['vacina'] as String? ?? '',
        dataPrevista: DateTime.parse(json['data_prevista'] as String),
        status: json['status'] as String? ?? 'pendente',
        atrasada: json['atrasada'] as bool? ?? false,
      );

  bool get pendente => status == 'pendente';
}

/// Causa da lista unica de mortalidade (D25). `eliminacao` = refugo/descarte.
class CausaMortalidade {
  final String codigo;
  final String nome;
  /// Linha da ficha quando a baixa é eliminação: natural, locomotor,
  /// refugo_caquetico ou outros (D110).
  final String grupoFicha;

  /// Tipos de baixa aceitos: natural, eliminado ou ambos (D110).
  final String tiposAceitos;

  const CausaMortalidade({
    required this.codigo,
    required this.nome,
    this.grupoFicha = 'natural',
    this.tiposAceitos = 'natural',
  });

  factory CausaMortalidade.fromJson(Map<String, dynamic> json) =>
      CausaMortalidade(
        codigo: json['codigo'] as String,
        nome: json['nome'] as String? ?? json['codigo'] as String,
        grupoFicha: json['grupo_ficha'] as String? ?? 'natural',
        tiposAceitos: json['tipos_aceitos'] as String? ?? 'natural',
      );

  /// Só aceita eliminação (refugo, descarte...).
  bool get eliminacao => tiposAceitos == 'eliminado';

  /// A causa aceita o tipo de baixa [tipo] (natural ou eliminado).
  bool aceita(String tipo) => tiposAceitos == 'ambos' || tiposAceitos == tipo;
}
