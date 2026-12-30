/// Registro de pesagem de um lote.
///
/// Cada pesagem contem um ou mais [PesagemItem]: uma ave (quantidade 1, na
/// pesagem ave a ave, que permite CV e uniformidade) ou um grupo de aves
/// pesadas juntas (D24). Todos os pesos estao em **gramas** (DOM-018).
///
/// Campos mapeados do DTO PesagemResponse do backend Go.
class Pesagem {
  final String id;
  final String loteId;
  final String data;
  final int quantidadeTotal;

  /// Peso total em gramas (campo `peso_total_g`).
  final double pesoTotal;

  /// Peso medio em gramas (campo `peso_medio_g`).
  final double pesoMedio;

  /// Idade do lote na data da pesagem.
  final int? idadeDias;

  /// Idade programada da ficha (D115), quando a pesagem é do plano.
  final int? idadeProgramada;

  /// `ave_a_ave` ou `grupo`.
  final String metodo;

  /// Coeficiente de variacao (%), so na pesagem ave a ave.
  final double? cvPct;

  /// Uniformidade (% em +-10% da media), so na pesagem ave a ave.
  final double? uniformidadePct;

  /// Peso padrao da linhagem na idade da pesagem (g).
  final double? pesoPadraoG;

  /// Desvio em relacao ao padrao (%).
  final double? desvioPct;

  /// Itens individuais da pesagem (campo `items` do backend).
  final List<PesagemItem> items;

  final String createdAt;

  const Pesagem({
    required this.id,
    required this.loteId,
    required this.data,
    required this.quantidadeTotal,
    required this.pesoTotal,
    required this.pesoMedio,
    this.idadeDias,
    this.idadeProgramada,
    this.metodo = 'grupo',
    this.cvPct,
    this.uniformidadePct,
    this.pesoPadraoG,
    this.desvioPct,
    required this.items,
    required this.createdAt,
  });

  factory Pesagem.fromJson(Map<String, dynamic> json) {
    return Pesagem(
      id: json['id'] as String,
      loteId: json['lote_id'] as String,
      data: json['data'] as String,
      quantidadeTotal: (json['quantidade_total'] as num).toInt(),
      pesoTotal: (json['peso_total_g'] as num).toDouble(),
      pesoMedio: (json['peso_medio_g'] as num).toDouble(),
      idadeDias: (json['idade_dias'] as num?)?.toInt(),
      idadeProgramada: (json['idade_programada'] as num?)?.toInt(),
      metodo: json['metodo'] as String? ?? 'grupo',
      cvPct: (json['cv_pct'] as num?)?.toDouble(),
      uniformidadePct: (json['uniformidade_pct'] as num?)?.toDouble(),
      pesoPadraoG: (json['peso_padrao_g'] as num?)?.toDouble(),
      desvioPct: (json['desvio_pct'] as num?)?.toDouble(),
      items: (json['items'] as List<dynamic>?)
              ?.map(
                (e) => PesagemItem.fromJson(e as Map<String, dynamic>),
              )
              .toList() ??
          const [],
      createdAt: json['created_at'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'lote_id': loteId,
      'data': data,
      'quantidade_total': quantidadeTotal,
      'peso_total_g': pesoTotal,
      'peso_medio_g': pesoMedio,
      if (idadeDias != null) 'idade_dias': idadeDias,
      if (idadeProgramada != null) 'idade_programada': idadeProgramada,
      'metodo': metodo,
      if (cvPct != null) 'cv_pct': cvPct,
      if (uniformidadePct != null) 'uniformidade_pct': uniformidadePct,
      if (pesoPadraoG != null) 'peso_padrao_g': pesoPadraoG,
      if (desvioPct != null) 'desvio_pct': desvioPct,
      'items': items.map((e) => e.toJson()).toList(),
      'created_at': createdAt,
    };
  }
}

/// Item de uma pesagem: quantidade de aves e peso total em gramas.
class PesagemItem {
  final String id;

  /// Quantidade de aves nesta amostra (1 na pesagem ave a ave).
  final int quantidade;

  /// Peso total desta amostra em gramas (campo `peso_g`).
  final double peso;

  /// Peso medio desta amostra em gramas (campo `peso_medio_g`).
  final double pesoMedio;

  const PesagemItem({
    required this.id,
    required this.quantidade,
    required this.peso,
    required this.pesoMedio,
  });

  factory PesagemItem.fromJson(Map<String, dynamic> json) {
    return PesagemItem(
      id: json['id'] as String,
      quantidade: (json['quantidade'] as num).toInt(),
      peso: (json['peso_g'] as num).toDouble(),
      pesoMedio: (json['peso_medio_g'] as num).toDouble(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'quantidade': quantidade,
      'peso_g': peso,
      'peso_medio_g': pesoMedio,
    };
  }
}
