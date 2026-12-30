/// Medicamento terapêutico aplicado em um lote (D121): os campos da ficha
/// da integradora (produto, quantidade + unidade, partida, validade,
/// veterinário com CRMV e prescrição), sincronizado (entidade `medicamento`).
///
/// A carência (D26) e o alerta de validade são calculados no aparelho com a
/// mesma regra do servidor (`model.Medicamento.LiberacaoEm` e
/// `ValidadeVencida`).
class Medicamento {
  final String id;
  final String loteId;
  final String dataInicio;
  final String? dataFim;
  final String medicamento;
  final String? dosagem;
  final String? via;
  final int? periodoCarenciaDias;
  final String? responsavel;
  final String? observacao;
  final double? quantidade;
  final String? unidade;
  final String? partida;
  final String? validade;
  final String? veterinarioNome;
  final String? veterinarioCrmv;
  final String? prescricao;
  final String createdAt;
  final String? syncStatus;

  const Medicamento({
    required this.id,
    required this.loteId,
    required this.dataInicio,
    this.dataFim,
    required this.medicamento,
    this.dosagem,
    this.via,
    this.periodoCarenciaDias,
    this.responsavel,
    this.observacao,
    this.quantidade,
    this.unidade,
    this.partida,
    this.validade,
    this.veterinarioNome,
    this.veterinarioCrmv,
    this.prescricao,
    this.createdAt = '',
    this.syncStatus,
  });

  static String? _dia(dynamic v) {
    final s = v as String?;
    if (s == null || s.isEmpty) return null;
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  static DateTime? _data(String? s) {
    final d = s == null ? null : DateTime.tryParse(s);
    return d == null ? null : DateTime.utc(d.year, d.month, d.day);
  }

  factory Medicamento.fromJson(Map<String, dynamic> json) {
    return Medicamento(
      id: json['id'] as String,
      loteId: json['lote_id'] as String? ?? '',
      dataInicio: _dia(json['data_inicio']) ?? '',
      dataFim: _dia(json['data_fim']),
      medicamento: json['medicamento'] as String? ?? '',
      dosagem: json['dosagem'] as String?,
      via: json['via'] as String?,
      periodoCarenciaDias: (json['periodo_carencia_dias'] as num?)?.toInt(),
      responsavel: json['responsavel'] as String?,
      observacao: json['observacao'] as String?,
      quantidade: (json['quantidade'] as num?)?.toDouble(),
      unidade: json['unidade'] as String?,
      partida: json['partida'] as String?,
      validade: _dia(json['validade']),
      veterinarioNome: json['veterinario_nome'] as String?,
      veterinarioCrmv: json['veterinario_crmv'] as String?,
      prescricao: json['prescricao'] as String?,
      createdAt: json['created_at'] as String? ?? '',
      syncStatus: json['sync_status'] as String?,
    );
  }

  /// Corpo do push (`MedicamentoInput` no servidor).
  Map<String, dynamic> toPayload() => {
        'lote_id': loteId,
        'data_inicio': dataInicio,
        'data_fim': ?dataFim,
        'medicamento': medicamento,
        'dosagem': ?dosagem,
        'via': ?via,
        'periodo_carencia_dias': ?periodoCarenciaDias,
        'responsavel': ?responsavel,
        'observacao': ?observacao,
        'quantidade': ?quantidade,
        'unidade': ?unidade,
        'partida': ?partida,
        'validade': ?validade,
        'veterinario_nome': ?veterinarioNome,
        'veterinario_crmv': ?veterinarioCrmv,
        'prescricao': ?prescricao,
      };

  Map<String, dynamic> toJson() => {'id': id, ...toPayload(), 'created_at': createdAt};

  /// Tratamento sem data de término.
  bool get emTratamento => dataFim == null;

  bool get temCarencia => (periodoCarenciaDias ?? 0) > 0;

  /// Data de liberação da carência: término + carência (nula em tratamento
  /// ou sem carência).
  DateTime? get liberacaoEm {
    final fim = _data(dataFim);
    if (fim == null || !temCarencia) return null;
    return fim.add(Duration(days: periodoCarenciaDias!));
  }

  /// Em carência na data [hoje]: tratamento com carência ainda sem término,
  /// ou liberação depois de [hoje].
  bool emCarenciaEm(DateTime hoje) {
    if (!temCarencia) return false;
    final lib = liberacaoEm;
    if (lib == null) return true;
    return lib.isAfter(DateTime.utc(hoje.year, hoje.month, hoje.day));
  }

  bool get emCarencia => emCarenciaEm(DateTime.now());

  /// O produto venceu antes do último dia de administração (D121).
  bool get validadeVencida {
    final v = _data(validade);
    final ref = _data(dataFim) ?? _data(dataInicio);
    if (v == null || ref == null) return false;
    return v.isBefore(ref);
  }

  /// "1,5 L", "200 dose" ou nulo.
  String? get quantidadeTexto {
    if (quantidade == null) return null;
    final q = quantidade! == quantidade!.roundToDouble()
        ? quantidade!.toStringAsFixed(0)
        : quantidade!.toString().replaceAll('.', ',');
    return unidade == null ? q : '$q $unidade';
  }

  /// "Dr. Fulano (CRMV-GO 1234)" ou nulo.
  String? get veterinarioTexto {
    final n = (veterinarioNome ?? '').trim();
    final c = (veterinarioCrmv ?? '').trim();
    if (n.isEmpty && c.isEmpty) return null;
    if (c.isEmpty) return n;
    return n.isEmpty ? 'CRMV $c' : '$n (CRMV $c)';
  }
}
