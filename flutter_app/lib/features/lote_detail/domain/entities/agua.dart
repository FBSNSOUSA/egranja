/// Registro de consumo diário de água de um lote.
///
/// O consumo vem em litros ou da leitura do hidrômetro (D118): com leitura,
/// o servidor deriva `quantidade_litros` da leitura anterior; a primeira
/// leitura do lote (e a primeira depois de uma troca) não tem consumo.
class ConsumoAgua {
  final String id;
  final String loteId;
  final String data;

  /// Quantidade consumida em litros (nula na primeira leitura do hidrômetro).
  final double? quantidadeLitros;

  /// Leitura acumulada do hidrômetro (m³), quando o registro é uma leitura.
  final double? leituraHidrometroM3;

  /// Quando a leitura foi feita (ISO 8601).
  final String? lidoEm;
  final bool trocaHidrometro;

  final String createdAt;

  const ConsumoAgua({
    required this.id,
    required this.loteId,
    required this.data,
    required this.quantidadeLitros,
    required this.createdAt,
    this.leituraHidrometroM3,
    this.lidoEm,
    this.trocaHidrometro = false,
  });

  bool get ehLeitura => leituraHidrometroM3 != null;

  factory ConsumoAgua.fromJson(Map<String, dynamic> json) {
    return ConsumoAgua(
      id: json['id'] as String,
      loteId: json['lote_id'] as String,
      data: json['data'] as String,
      quantidadeLitros: (json['quantidade_litros'] as num?)?.toDouble(),
      leituraHidrometroM3: (json['leitura_hidrometro_m3'] as num?)?.toDouble(),
      lidoEm: json['lido_em'] as String?,
      trocaHidrometro: json['troca_hidrometro'] as bool? ?? false,
      createdAt: json['created_at'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'lote_id': loteId,
      'data': data,
      'quantidade_litros': quantidadeLitros,
      if (leituraHidrometroM3 != null) 'leitura_hidrometro_m3': leituraHidrometroM3,
      if (lidoEm != null) 'lido_em': lidoEm,
      if (trocaHidrometro) 'troca_hidrometro': true,
      'created_at': createdAt,
    };
  }
}
