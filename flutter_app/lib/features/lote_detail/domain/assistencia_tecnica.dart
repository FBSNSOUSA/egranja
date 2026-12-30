/// Assistência técnica (Onda C1, D126 a D133): a página 4 da Ficha de
/// Acompanhamento do Lote. Cópia do catálogo do servidor
/// (`backend/internal/operacional/visita_catalogo.go`) para a tela da visita
/// funcionar sem sinal; a matriz de visitas e as orientações são montadas com
/// os registros do aparelho.
library;

/// Modelo padrão: PLAN_AGR_9014 rev. 12.
const kModeloVisitaPadrao = 'PLAN_AGR_9014_r12';

/// Item da avaliação técnica.
class ItemAvaliacao {
  final String codigo;
  final String rotulo;

  const ItemAvaliacao(this.codigo, this.rotulo);
}

/// Os 19 itens da ficha, na ordem e com os rótulos do papel.
const kItensAvaliacao = <ItemAvaliacao>[
  ItemAvaliacao('pinteira_alojamento', 'Condição na pinteira no alojamento'),
  ItemAvaliacao('papel_recebimento', 'Uso de papel no recebimento'),
  ItemAvaliacao('conforto_termico', 'Conforto térmico'),
  ItemAvaliacao('sistema_aquecimento', 'Sistema de aquecimento'),
  ItemAvaliacao('cloracao_agua', 'Cloração da água'),
  ItemAvaliacao('qualidade_cama', 'Qualidade da cama'),
  ItemAvaliacao('organizacao', 'Organização interna e externa'),
  ItemAvaliacao('ventilacao_minima', 'Ventilação mínima'),
  ItemAvaliacao('iluminacao', 'Iluminação'),
  ItemAvaliacao('comedouros', 'Comedouros'),
  ItemAvaliacao('bebedouros', 'Bebedouros'),
  ItemAvaliacao('ventiladores_exaustores', 'Ventiladores/exaustores'),
  ItemAvaliacao('nebulizacao', 'Nebulização'),
  ItemAvaliacao('limpeza_caixa_agua', "Limpeza da caixa d'água"),
  ItemAvaliacao('silo', 'Limpeza e condições do silo'),
  ItemAvaliacao('controle_cascudinho', 'Controle de cascudinho'),
  ItemAvaliacao('controle_roedores', 'Controle de roedores'),
  ItemAvaliacao('gas_amonia', 'Gás amônia'),
  ItemAvaliacao('compostagem', 'Compostagem'),
];

/// Rótulo do item (o próprio código se for de outro modelo).
String rotuloItem(String codigo) {
  for (final i in kItensAvaliacao) {
    if (i.codigo == codigo) return i.rotulo;
  }
  return codigo;
}

/// Resultado de um item.
enum ResultadoAvaliacao {
  ok('ok', 'OK', 'OK'),
  atencao('atencao', 'Atenção', 'Atenção'),
  naoConforme('nao_conforme', 'Não conforme', 'NC'),
  na('na', 'N.A.', 'N.A.');

  const ResultadoAvaliacao(this.valor, this.rotulo, this.curto);

  /// Valor no protocolo.
  final String valor;
  final String rotulo;

  /// Rótulo curto (célula da matriz).
  final String curto;

  static ResultadoAvaliacao? de(String? v) {
    for (final r in values) {
      if (r.valor == v) return r;
    }
    return null;
  }
}

/// Avaliação de um item na visita.
class AvaliacaoItem {
  final String itemCodigo;
  final ResultadoAvaliacao resultado;
  final String? observacao;
  final List<String> midiaIds;

  const AvaliacaoItem({required this.itemCodigo, required this.resultado, this.observacao, this.midiaIds = const []});

  Map<String, dynamic> toJson() => {
        'item_codigo': itemCodigo,
        'resultado': resultado.valor,
        if (observacao != null && observacao!.trim().isNotEmpty) 'observacao': observacao!.trim(),
        'midia_ids': midiaIds,
      };
}

List<String> _ids(dynamic v) => (v as List<dynamic>? ?? const []).map((e) => e.toString()).toList();

/// Visita técnica (uma coluna da página 4).
class VisitaTecnica {
  final String id;
  final String loteId;
  final DateTime realizadaEm;
  final int? idadeDias;
  final String? tecnicoNome;
  final String? observacoes;
  final DateTime? retiradaRacaoEm;
  final DateTime? vistoEm;
  final Map<String, AvaliacaoItem> avaliacoes;
  final List<String> midiaIds;
  final bool pendente;

  const VisitaTecnica({
    required this.id,
    required this.loteId,
    required this.realizadaEm,
    this.idadeDias,
    this.tecnicoNome,
    this.observacoes,
    this.retiradaRacaoEm,
    this.vistoEm,
    this.avaliacoes = const {},
    this.midiaIds = const [],
    this.pendente = false,
  });

  bool get temVisto => vistoEm != null;

  factory VisitaTecnica.fromJson(Map<String, dynamic> j) {
    final av = <String, AvaliacaoItem>{};
    for (final a in (j['avaliacoes'] as List<dynamic>? ?? const [])) {
      final m = a as Map<String, dynamic>;
      final r = ResultadoAvaliacao.de(m['resultado'] as String?);
      final c = m['item_codigo'] as String?;
      if (r == null || c == null) continue;
      av[c] = AvaliacaoItem(itemCodigo: c, resultado: r, observacao: m['observacao'] as String?, midiaIds: _ids(m['midia_ids']));
    }
    return VisitaTecnica(
      id: j['id'] as String,
      loteId: j['lote_id'] as String? ?? '',
      realizadaEm: DateTime.tryParse(j['realizada_em'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      idadeDias: (j['idade_dias'] as num?)?.toInt(),
      tecnicoNome: j['tecnico_nome'] as String?,
      observacoes: j['observacoes'] as String?,
      retiradaRacaoEm: DateTime.tryParse(j['retirada_racao_em'] as String? ?? '')?.toLocal(),
      vistoEm: DateTime.tryParse(j['visto_em'] as String? ?? '')?.toLocal(),
      avaliacoes: av,
      midiaIds: _ids(j['midia_ids']),
      pendente: (j['sync_status'] as String? ?? 'synced') != 'synced',
    );
  }

  /// Contagem por resultado.
  Map<ResultadoAvaliacao, int> get contagem {
    final c = <ResultadoAvaliacao, int>{};
    for (final a in avaliacoes.values) {
      c[a.resultado] = (c[a.resultado] ?? 0) + 1;
    }
    return c;
  }
}

/// Idade do lote (dias) no dia local de [quando], como o servidor grava.
int idadeNoDia(DateTime alojamento, DateTime quando) {
  final a = DateTime.utc(alojamento.year, alojamento.month, alojamento.day);
  final l = quando.toLocal();
  final d = DateTime.utc(l.year, l.month, l.day);
  return d.difference(a).inDays;
}

/// Orientação técnica por data.
class OrientacaoTecnica {
  final String id;
  final String loteId;
  final String? visitaId;
  final String data;
  final String texto;
  final String? tarefaId;
  final String? prazoTarefa;
  final DateTime? cienteEm;
  final bool pendente;

  const OrientacaoTecnica({
    required this.id,
    required this.loteId,
    required this.data,
    required this.texto,
    this.visitaId,
    this.tarefaId,
    this.prazoTarefa,
    this.cienteEm,
    this.pendente = false,
  });

  bool get ciente => cienteEm != null;

  factory OrientacaoTecnica.fromJson(Map<String, dynamic> j) => OrientacaoTecnica(
        id: j['id'] as String,
        loteId: j['lote_id'] as String? ?? '',
        visitaId: j['visita_id'] as String?,
        data: (j['data'] as String? ?? '').split('T').first,
        texto: j['texto'] as String? ?? '',
        tarefaId: j['tarefa_id'] as String?,
        prazoTarefa: (j['prazo_tarefa'] as String?)?.split('T').first,
        cienteEm: DateTime.tryParse(j['ciente_em'] as String? ?? '')?.toLocal(),
        pendente: (j['sync_status'] as String? ?? 'synced') != 'synced',
      );
}

/// Orientações agrupadas por data (mais antiga primeiro, como no papel).
List<MapEntry<String, List<OrientacaoTecnica>>> orientacoesPorData(List<OrientacaoTecnica> lista) {
  final m = <String, List<OrientacaoTecnica>>{};
  for (final o in lista) {
    (m[o.data] ??= []).add(o);
  }
  final chaves = m.keys.toList()..sort();
  return [for (final k in chaves) MapEntry(k, m[k]!)];
}

/// Ciência do fechamento (D133).
class CienciaFechamento {
  final String papel;
  final String nome;
  final String? crmv;
  final DateTime cienteEm;
  final bool vigente;

  const CienciaFechamento({required this.papel, required this.nome, required this.cienteEm, this.crmv, this.vigente = true});

  factory CienciaFechamento.fromJson(Map<String, dynamic> j) => CienciaFechamento(
        papel: j['papel'] as String? ?? '',
        nome: j['nome'] as String? ?? '',
        crmv: j['crmv'] as String?,
        cienteEm: DateTime.tryParse(j['ciente_em'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        vigente: j['vigente'] as bool? ?? true,
      );
}

/// Estado da ficha do lote (D132) e as ciências.
class DossieLote {
  final String estado;
  final String hashAtual;
  final String? hashDocumento;
  final bool documentoAlterado;
  final String? dataFechamento;
  final String? comprovanteMidiaId;
  final DateTime? entregueEm;
  final List<CienciaFechamento> ciencias;
  final List<String> pendentes;

  const DossieLote({
    required this.estado,
    required this.hashAtual,
    this.hashDocumento,
    this.documentoAlterado = false,
    this.dataFechamento,
    this.comprovanteMidiaId,
    this.entregueEm,
    this.ciencias = const [],
    this.pendentes = const [],
  });

  factory DossieLote.fromJson(Map<String, dynamic> j) => DossieLote(
        estado: j['estado'] as String? ?? 'rascunho',
        hashAtual: j['hash_atual'] as String? ?? '',
        hashDocumento: j['hash_documento'] as String?,
        documentoAlterado: j['documento_alterado'] as bool? ?? false,
        dataFechamento: j['data_fechamento'] as String?,
        comprovanteMidiaId: j['comprovante_midia_id'] as String?,
        entregueEm: DateTime.tryParse(j['entregue_em'] as String? ?? '')?.toLocal(),
        ciencias: [
          for (final c in (j['ciencias'] as List<dynamic>? ?? const [])) CienciaFechamento.fromJson(c as Map<String, dynamic>)
        ],
        pendentes: [for (final p in (j['pendentes'] as List<dynamic>? ?? const [])) p.toString()],
      );

  CienciaFechamento? ciencia(String papel) {
    for (final c in ciencias) {
      if (c.papel == papel) return c;
    }
    return null;
  }
}

/// Rótulos do estado da ficha.
String rotuloEstadoFicha(String estado) => switch (estado) {
      'pronto' => 'Pronta para enviar',
      'entregue' => 'Entregue à integradora',
      _ => 'Rascunho',
    };

/// Rótulo do papel na ciência.
String rotuloPapelCiencia(String papel) => switch (papel) {
      'tecnico' => 'Técnico',
      'parceiro' => 'Parceiro',
      'veterinario' => 'Médico veterinário',
      _ => papel,
    };

/// Texto do aviso do primeiro romaneio (D132).
const kAvisoFichaPrimeiroCaminhao =
    'Primeiro caminhão do lote: envie a Ficha de Acompanhamento do Lote neste caminhão.';
