/// Leitura da foto de anotação (D101, D137): o que a IA leu de uma anotação a
/// mão, de uma página da Ficha de Acompanhamento do Lote ou da e-GTA, já validado pelo servidor
/// (`POST /lotes/:id/foto-anotacao/propostas`). Nada disso está gravado: a
/// tela mostra os campos editáveis e só salva depois da confirmação.
library;

/// Tipos de documento (mapeiam para as entidades de sync).
abstract final class TipoDocumento {
  static const pesagem = 'pesagem';
  static const mortalidade = 'mortalidade';
  static const recebimento = 'recebimento_racao';
  // Onda C2 (D137): páginas da ficha da integradora e e-GTA.
  static const gta = 'gta';
  static const recebimentoPintos = 'recebimento_pintos';
  static const cloroPh = 'cloro_ph';
  static const hidrometro = 'hidrometro';
  static const medicamento = 'medicamento';
  static const avaliacao = 'avaliacao_tecnica';
  static const desconhecido = 'desconhecido';

  /// Tipos conferidos pelo editor de campos da ficha.
  static const ficha = [gta, recebimentoPintos, cloroPh, hidrometro, medicamento, avaliacao];

  static const todos = [pesagem, mortalidade, recebimento, ...ficha];

  static String rotulo(String tipo) => switch (tipo) {
        pesagem => 'Pesagem',
        mortalidade => 'Mortalidade',
        recebimento => 'Nota de ração',
        gta => 'e-GTA de entrada',
        recebimentoPintos => 'Recebimento dos pintos',
        cloroPh => 'Cloro e pH',
        hidrometro => 'Hidrômetro',
        medicamento => 'Medicamento',
        avaliacao => 'Avaliação técnica',
        _ => 'Não identificado',
      };
}

List<String> _textos(dynamic v) => [for (final e in (v as List?) ?? const []) '$e'];

double _num(dynamic v) => v is num ? v.toDouble() : 0;

/// Grupo de aves pesadas juntas (quantidade e peso médio em gramas).
/// [quantidade] 0 = a folha não diz quantas aves; [pesoTotalG] é o peso do
/// grupo como escrito (com a tara, se a caixa foi pesada junto), D144.
class GrupoLido {
  const GrupoLido({required this.quantidade, required this.pesoMedioG, this.pesoTotalG = 0, this.confira = false});

  final int quantidade;
  final double pesoMedioG;
  final double pesoTotalG;
  final bool confira;

  factory GrupoLido.fromJson(Map<String, dynamic> j) => GrupoLido(
        quantidade: _num(j['quantidade']).round(),
        pesoMedioG: _num(j['peso_medio_g']),
        pesoTotalG: _num(j['peso_total_g']),
        confira: j['confira'] == true,
      );
}

/// Folha de pesagem: pesos ave a ave (g) e/ou grupos.
class PesagemLida {
  const PesagemLida({
    required this.data,
    this.pesosG = const [],
    this.pesosConfira = const {},
    this.grupos = const [],
    this.taraG = 0,
    this.avesPorGrupo = 0,
    this.confira = const {},
  });

  final String data;
  final List<double> pesosG;

  /// Tara e aves por caixa, quando escritas na folha (0 = não escritas).
  final double taraG;
  final int avesPorGrupo;

  /// Índices de [pesosG] que a IA leu com dúvida ou fora da faixa.
  final Set<int> pesosConfira;
  final List<GrupoLido> grupos;
  final Set<String> confira;

  bool get temDados => pesosG.isNotEmpty || grupos.isNotEmpty;

  factory PesagemLida.fromJson(Map<String, dynamic>? j, String dataPadrao) {
    if (j == null) return PesagemLida(data: dataPadrao);
    return PesagemLida(
      data: '${j['data'] ?? dataPadrao}',
      pesosG: [for (final p in (j['pesos_g'] as List?) ?? const []) _num(p)],
      pesosConfira: {for (final i in (j['pesos_confira'] as List?) ?? const []) _num(i).toInt()},
      grupos: [for (final g in (j['grupos'] as List?) ?? const []) GrupoLido.fromJson((g as Map).cast<String, dynamic>())],
      taraG: _num(j['tara_g']),
      avesPorGrupo: _num(j['aves_por_grupo']).round(),
      confira: _textos(j['confira']).toSet(),
    );
  }
}

/// Uma linha de mortalidade (dia, quantidade e causa da lista única).
class MortalidadeLida {
  const MortalidadeLida({
    required this.data,
    required this.quantidade,
    this.causa = 'Indefinida',
    this.causaLida,
    this.grupo,
    this.tipoBaixa,
    this.confira = const {},
  });

  final String data;
  final int quantidade;
  final String causa;

  /// Linha da ficha (D110): natural, locomotor, refugo_caquetico ou outros.
  final String? grupo;

  /// `natural` ou `eliminado` (o servidor já confere com a causa).
  final String? tipoBaixa;

  /// O que estava escrito quando a causa não bate com a lista.
  final String? causaLida;
  final Set<String> confira;

  factory MortalidadeLida.fromJson(Map<String, dynamic> j) => MortalidadeLida(
        data: '${j['data'] ?? ''}',
        quantidade: _num(j['quantidade']).round(),
        causa: '${j['causa'] ?? 'Indefinida'}',
        causaLida: (j['causa_lida'] as String?)?.trim().isEmpty ?? true ? null : j['causa_lida'] as String,
        grupo: _textoOuNulo(j['grupo']),
        tipoBaixa: _textoOuNulo(j['tipo_baixa']),
        confira: _textos(j['confira']).toSet(),
      );
}

/// Uma entrega de ração (nota fiscal, romaneio ou recibo).
class RecebimentoLido {
  const RecebimentoLido({
    required this.dataRecebimento,
    required this.quantidadeKg,
    this.tipoRacaoNome = '',
    this.fornecedor = '',
    this.loteRacao = '',
    this.numeroNota = '',
    this.confira = const {},
  });

  final String dataRecebimento;
  final double quantidadeKg;
  final String tipoRacaoNome;
  final String fornecedor;
  final String loteRacao;
  final String numeroNota;
  final Set<String> confira;

  factory RecebimentoLido.fromJson(Map<String, dynamic> j) => RecebimentoLido(
        dataRecebimento: '${j['data_recebimento'] ?? ''}',
        quantidadeKg: _num(j['quantidade_kg']),
        tipoRacaoNome: '${j['tipo_racao_nome'] ?? ''}',
        fornecedor: '${j['fornecedor'] ?? ''}',
        loteRacao: '${j['lote_racao'] ?? ''}',
        numeroNota: '${j['numero_nota'] ?? ''}',
        confira: _textos(j['confira']).toSet(),
      );
}

/// Resposta completa da leitura.
class LeituraFoto {
  const LeituraFoto({
    required this.tipo,
    required this.data,
    this.tipoConfira = false,
    this.legivel = false,
    this.textoLido = '',
    required this.pesagem,
    this.mortalidades = const [],
    this.recebimentos = const [],
    this.midiaId,
    this.aviso = '',
    this.modelo = '',
    this.paginaFicha = 0,
    this.gta,
    this.recebimentoPintos,
    this.cloroPh = const [],
    this.hidrometro = const [],
    this.medicamentos = const [],
    this.visitas = const [],
    this.orientacoes = const [],
    this.tipoEsperado,
    this.tipoDiferente = false,
  });

  /// D144: o formulário que pediu a leitura e se a foto é de outro tipo.
  final String? tipoEsperado;
  final bool tipoDiferente;

  /// `PLAN_AGR_9014` (ficha da integradora), `e-GTA` ou vazio.
  final String modelo;

  /// Página da ficha detectada pelo cabeçalho (1 a 4; 0 = não é a ficha).
  final int paginaFicha;

  // Registros das páginas da ficha e da e-GTA (D137), já no formato do sync.
  final RegistroLido? gta;
  final RegistroLido? recebimentoPintos;
  final List<RegistroLido> cloroPh;
  final List<RegistroLido> hidrometro;
  final List<RegistroLido> medicamentos;
  final List<VisitaLida> visitas;
  final List<RegistroLido> orientacoes;

  final String tipo;
  final bool tipoConfira;
  final bool legivel;
  final String textoLido;

  /// Data de referência (AAAA-MM-DD).
  final String data;
  final PesagemLida pesagem;
  final List<MortalidadeLida> mortalidades;
  final List<RecebimentoLido> recebimentos;

  /// Foto guardada como evidência pendente; confirmada ao salvar.
  final String? midiaId;
  final String aviso;

  bool get tipoConhecido => TipoDocumento.todos.contains(tipo);

  factory LeituraFoto.fromJson(Map<String, dynamic> j) {
    final data = '${j['data'] ?? ''}';
    List<RegistroLido> lista(dynamic v) =>
        [for (final e in (v as List?) ?? const []) RegistroLido.fromJson((e as Map).cast<String, dynamic>())];
    final gta = (j['gta'] as Map?)?.cast<String, dynamic>();
    final rec = (j['recebimento_pintos'] as Map?)?.cast<String, dynamic>();
    final av = (j['avaliacao_tecnica'] as Map?)?.cast<String, dynamic>() ?? const {};
    return LeituraFoto(
      modelo: '${j['modelo'] ?? ''}',
      paginaFicha: _num(j['pagina_ficha']).toInt(),
      gta: gta != null && ('${gta['numero'] ?? ''}'.isNotEmpty || _num(gta['quantidade']) > 0)
          ? RegistroLido.fromJson(gta)
          : null,
      recebimentoPintos: rec != null && rec['lido'] == true ? RegistroLido.fromJson(rec) : null,
      cloroPh: lista(j['cloro_ph']),
      hidrometro: lista(j['hidrometro']),
      medicamentos: lista(j['medicamentos']),
      visitas: [
        for (final v in (av['visitas'] as List?) ?? const []) VisitaLida.fromJson((v as Map).cast<String, dynamic>())
      ],
      orientacoes: lista(av['orientacoes']),
      tipo: '${j['tipo'] ?? TipoDocumento.desconhecido}',
      tipoConfira: j['tipo_confira'] == true,
      legivel: j['legivel'] == true,
      textoLido: '${j['texto_lido'] ?? ''}',
      data: data,
      pesagem: PesagemLida.fromJson((j['pesagem'] as Map?)?.cast<String, dynamic>(), data),
      mortalidades: [
        for (final m in (j['mortalidades'] as List?) ?? const []) MortalidadeLida.fromJson((m as Map).cast<String, dynamic>())
      ],
      recebimentos: [
        for (final r in (j['recebimentos'] as List?) ?? const []) RecebimentoLido.fromJson((r as Map).cast<String, dynamic>())
      ],
      midiaId: (j['midia_id'] as String?)?.isEmpty ?? true ? null : j['midia_id'] as String,
      aviso: '${j['aviso'] ?? ''}',
      tipoEsperado: _textoOuNulo(j['tipo_esperado']),
      tipoDiferente: j['tipo_diferente'] == true,
    );
  }
}

/// Monta as amostras da pesagem no formato de `PesagensNotifier.criar`
/// (`{quantidade, peso_g}` com o peso TOTAL da amostra em gramas inteiros):
/// cada peso individual é uma amostra de 1 ave; cada grupo é quantidade ×
/// peso médio. Valores não positivos ficam de fora.
List<Map<String, dynamic>> amostrasDaPesagem(List<double> pesosG, List<(int, double)> grupos) => [
      for (final p in pesosG)
        if (p > 0) {'quantidade': 1, 'peso_g': p.round()},
      for (final g in grupos)
        if (g.$1 > 0 && g.$2 > 0) {'quantidade': g.$1, 'peso_g': (g.$1 * g.$2).round()},
    ];

String? _textoOuNulo(dynamic v) {
  final s = v == null ? '' : '$v'.trim();
  return s.isEmpty ? null : s;
}

// ── Páginas da ficha e e-GTA (Onda C2, D137) ────────────────────────────

/// Um registro lido de uma página da ficha (ou da e-GTA), já com os nomes e
/// valores aceitos pelo sync. [confira] lista os campos lidos com dúvida.
class RegistroLido {
  const RegistroLido({required this.valores, this.confira = const {}});

  final Map<String, dynamic> valores;
  final Set<String> confira;

  factory RegistroLido.fromJson(Map<String, dynamic> j) => RegistroLido(
        valores: Map.of(j)..remove('confira'),
        confira: _textos(j['confira']).toSet(),
      );
}

/// Uma visita lida da matriz de avaliação técnica (página 4).
class VisitaLida {
  const VisitaLida({
    required this.realizadaEm,
    this.data = '',
    this.idadeDias,
    this.avaliacoes = const [],
    this.visto = false,
    this.retiradaRacaoEm,
    this.confira = const {},
  });

  /// RFC 3339, no fuso da granja (montado pelo servidor).
  final String realizadaEm;
  final String data;
  final int? idadeDias;

  /// `{item_codigo, resultado, observacao?, marca?}` por item lido.
  final List<Map<String, dynamic>> avaliacoes;
  final bool visto;
  final String? retiradaRacaoEm;
  final Set<String> confira;

  factory VisitaLida.fromJson(Map<String, dynamic> j) => VisitaLida(
        realizadaEm: '${j['realizada_em'] ?? ''}',
        data: '${j['data'] ?? ''}',
        idadeDias: j['idade_dias'] is num ? (j['idade_dias'] as num).toInt() : null,
        avaliacoes: [for (final a in (j['avaliacoes'] as List?) ?? const []) (a as Map).cast<String, dynamic>()],
        visto: j['visto'] == true,
        retiradaRacaoEm: _textoOuNulo(j['retirada_racao_em']),
        confira: _textos(j['confira']).toSet(),
      );
}

/// Tipo de um campo no editor da ficha.
enum TipoCampoFicha { texto, inteiro, decimal, data, dataHora, simNao, opcoes }

/// Um campo editável de um registro da ficha.
class CampoFicha {
  const CampoFicha(this.chave, this.rotulo, this.tipo, {this.obrigatorio = false, this.opcoes = const [], this.sufixo});

  final String chave;
  final String rotulo;
  final TipoCampoFicha tipo;
  final bool obrigatorio;
  final List<String> opcoes;
  final String? sufixo;
}

const _bomRegularRuim = ['bom', 'regular', 'ruim'];

/// Campos conferidos de cada tipo, na ordem do papel. O que não está aqui
/// (vacinações da GTA, código do estabelecimento etc.) segue como foi lido.
const camposFicha = <String, List<CampoFicha>>{
  TipoDocumento.gta: [
    CampoFicha('numero', 'Número da GTA', TipoCampoFicha.texto, obrigatorio: true),
    CampoFicha('data_emissao', 'Emissão', TipoCampoFicha.data, obrigatorio: true),
    CampoFicha('validade', 'Validade', TipoCampoFicha.data),
    CampoFicha('procedencia_nome', 'Procedência (nome)', TipoCampoFicha.texto),
    CampoFicha('procedencia_estabelecimento', 'Estabelecimento de procedência', TipoCampoFicha.texto),
    CampoFicha('procedencia_documento', 'CPF/CNPJ da procedência', TipoCampoFicha.texto),
    CampoFicha('procedencia_uf', 'UF de procedência', TipoCampoFicha.texto),
    CampoFicha('destino_nome', 'Destino (nome)', TipoCampoFicha.texto),
    CampoFicha('destino_uf', 'UF de destino', TipoCampoFicha.texto),
    CampoFicha('machos', 'Machos', TipoCampoFicha.inteiro),
    CampoFicha('femeas', 'Fêmeas', TipoCampoFicha.inteiro),
    CampoFicha('quantidade', 'Total de aves', TipoCampoFicha.inteiro),
    CampoFicha('placa', 'Placa', TipoCampoFicha.texto),
    CampoFicha('lacre', 'Lacre', TipoCampoFicha.texto),
    CampoFicha('finalidade', 'Finalidade', TipoCampoFicha.texto),
    CampoFicha('codigo_autenticidade', 'Código de autenticidade', TipoCampoFicha.texto),
    CampoFicha('observacoes', 'Observações', TipoCampoFicha.texto),
  ],
  TipoDocumento.recebimentoPintos: [
    CampoFicha('carregamento_em', 'Hora do carregamento', TipoCampoFicha.dataHora),
    CampoFicha('temp_pinteira_carregamento', 'Temperatura da pinteira no carregamento', TipoCampoFicha.decimal, sufixo: '°C'),
    CampoFicha('chegada_em', 'Hora da chegada', TipoCampoFicha.dataHora, obrigatorio: true),
    CampoFicha('temp_pinteira_chegada', 'Temperatura da pinteira na chegada', TipoCampoFicha.decimal, sufixo: '°C'),
    CampoFicha('pessoas_descarregamento', 'Pessoas no descarregamento', TipoCampoFicha.inteiro),
    CampoFicha('peso_medio_pinto_g', 'Peso médio do pinto', TipoCampoFicha.decimal, sufixo: 'g'),
    CampoFicha('temp_aviario', 'Temperatura do aviário', TipoCampoFicha.decimal, sufixo: '°C'),
    CampoFicha('mortos_chegada', 'Pintos mortos na chegada', TipoCampoFicha.inteiro),
    CampoFicha('uniformidade', 'Uniformidade', TipoCampoFicha.opcoes, opcoes: _bomRegularRuim),
    CampoFicha('aspecto', 'Aspecto', TipoCampoFicha.opcoes, opcoes: _bomRegularRuim),
    CampoFicha('racao_comedouro', 'Ração no comedouro', TipoCampoFicha.simNao),
    CampoFicha('campanulas_ligadas', 'Campânulas ligadas', TipoCampoFicha.simNao),
    CampoFicha('agua_bebedouro', 'Água no bebedouro', TipoCampoFicha.simNao),
    CampoFicha('placa', 'Placa', TipoCampoFicha.texto),
    CampoFicha('motorista', 'Motorista', TipoCampoFicha.texto),
    CampoFicha('observacao', 'Observação', TipoCampoFicha.texto),
  ],
  TipoDocumento.cloroPh: [
    CampoFicha('data', 'Data', TipoCampoFicha.data, obrigatorio: true),
    CampoFicha('ppm', 'Cloro', TipoCampoFicha.decimal, obrigatorio: true, sufixo: 'ppm'),
    CampoFicha('ph', 'pH', TipoCampoFicha.decimal),
    CampoFicha('acao_corretiva', 'Ação corretiva', TipoCampoFicha.texto),
  ],
  TipoDocumento.hidrometro: [
    CampoFicha('data', 'Data', TipoCampoFicha.data, obrigatorio: true),
    CampoFicha('leitura_hidrometro_m3', 'Leitura do hidrômetro', TipoCampoFicha.decimal, sufixo: 'm³'),
    CampoFicha('quantidade_litros', 'Consumo do dia', TipoCampoFicha.decimal, sufixo: 'L'),
  ],
  TipoDocumento.medicamento: [
    CampoFicha('medicamento', 'Produto', TipoCampoFicha.texto, obrigatorio: true),
    CampoFicha('data_inicio', 'Início da administração', TipoCampoFicha.data, obrigatorio: true),
    CampoFicha('data_fim', 'Término da administração', TipoCampoFicha.data),
    CampoFicha('quantidade', 'Quantidade', TipoCampoFicha.decimal),
    CampoFicha('unidade', 'Unidade', TipoCampoFicha.opcoes, opcoes: ['kg', 'g', 'L', 'mL', 'un', 'dose']),
    CampoFicha('partida', 'Partida', TipoCampoFicha.texto),
    CampoFicha('dosagem', 'Dose', TipoCampoFicha.texto),
    CampoFicha('validade', 'Validade', TipoCampoFicha.data),
    CampoFicha('periodo_carencia_dias', 'Período de carência', TipoCampoFicha.inteiro, sufixo: 'dias'),
    CampoFicha('veterinario_nome', 'Médico veterinário', TipoCampoFicha.texto),
    CampoFicha('veterinario_crmv', 'CRMV', TipoCampoFicha.texto),
    CampoFicha('responsavel', 'Responsável', TipoCampoFicha.texto),
  ],
};

/// Campos de uma orientação técnica (página 4).
const camposOrientacao = [
  CampoFicha('data', 'Data', TipoCampoFicha.data, obrigatorio: true),
  CampoFicha('texto', 'Orientação', TipoCampoFicha.texto, obrigatorio: true),
];

String _p2(int n) => n.toString().padLeft(2, '0');

/// Valor do servidor como texto do campo (datas em DD/MM/AAAA, decimais com
/// vírgula, sim/não).
String textoDoCampo(CampoFicha c, dynamic v) {
  if (v == null) return '';
  switch (c.tipo) {
    case TipoCampoFicha.data:
      final d = DateTime.tryParse('$v');
      return d == null ? '$v' : '${_p2(d.day)}/${_p2(d.month)}/${d.year}';
    case TipoCampoFicha.dataHora:
      final d = DateTime.tryParse('$v');
      return d == null ? '$v' : '${_p2(d.day)}/${_p2(d.month)}/${d.year} ${_p2(d.hour)}:${_p2(d.minute)}';
    case TipoCampoFicha.decimal:
      if (v is! num) return '$v';
      final s = v == v.roundToDouble() ? v.toInt().toString() : v.toString();
      return s.replaceAll('.', ',');
    case TipoCampoFicha.inteiro:
      return v is num ? '${v.toInt()}' : '$v';
    case TipoCampoFicha.simNao:
      return v == true ? 'sim' : (v == false ? 'nao' : '');
    case TipoCampoFicha.texto:
    case TipoCampoFicha.opcoes:
      return '$v';
  }
}

DateTime? _dataBr(String s) {
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})(?:\s+(\d{1,2})[:h](\d{2}))?$').firstMatch(s.trim());
  if (m == null) return null;
  final d = DateTime(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!), int.parse(m[4] ?? '0'), int.parse(m[5] ?? '0'));
  return d.day == int.parse(m[1]!) && d.month == int.parse(m[2]!) ? d : null;
}

/// Texto digitado → valor do sync. Vazio vira `null`; inválido lança
/// [FormatException] com a mensagem para o usuário.
dynamic valorDoCampo(CampoFicha c, String texto) {
  final t = texto.trim();
  if (t.isEmpty) {
    if (c.obrigatorio) throw FormatException('Preencha "${c.rotulo}".');
    return null;
  }
  switch (c.tipo) {
    case TipoCampoFicha.texto:
    case TipoCampoFicha.opcoes:
      return t;
    case TipoCampoFicha.inteiro:
      final n = int.tryParse(t.replaceAll('.', ''));
      if (n == null || n < 0) throw FormatException('"${c.rotulo}": use um número inteiro.');
      return n;
    case TipoCampoFicha.decimal:
      final n = double.tryParse(t.replaceAll('.', '').replaceAll(',', '.'));
      if (n == null || n < 0) throw FormatException('"${c.rotulo}": use um número.');
      return n;
    case TipoCampoFicha.data:
      final d = _dataBr(t);
      if (d == null) throw FormatException('"${c.rotulo}": use a data no formato DD/MM/AAAA.');
      return '${d.year}-${_p2(d.month)}-${_p2(d.day)}';
    case TipoCampoFicha.dataHora:
      final d = _dataBr(t);
      if (d == null) throw FormatException('"${c.rotulo}": use DD/MM/AAAA HH:MM.');
      return '${d.year}-${_p2(d.month)}-${_p2(d.day)}T${_p2(d.hour)}:${_p2(d.minute)}';
    case TipoCampoFicha.simNao:
      return t == 'sim' ? true : (t == 'nao' ? false : null);
  }
}

/// Entidade de sync de cada tipo da ficha.
String entidadeDaFicha(String tipo) => switch (tipo) {
      TipoDocumento.gta => 'gta',
      TipoDocumento.recebimentoPintos => 'lote_recebimento',
      TipoDocumento.cloroPh => 'medicao_cloro',
      TipoDocumento.hidrometro => 'consumo_agua',
      TipoDocumento.medicamento => 'medicamento',
      _ => throw ArgumentError('tipo sem entidade: $tipo'),
    };

/// Hora de referência das leituras diárias sem hora na ficha (8h da granja).
DateTime _manha(String dataIso) {
  final d = DateTime.parse(dataIso);
  return DateTime(d.year, d.month, d.day, 8);
}

/// Monta o payload do sync de um registro da ficha: o que foi lido
/// ([lidos]) com o que o usuário conferiu ([editados]) por cima. Campos
/// vazios ficam de fora.
Map<String, dynamic> payloadDaFicha(
  String tipo,
  Map<String, dynamic> lidos,
  Map<String, dynamic> editados, {
  required String loteId,
  String? galpaoId,
}) {
  final v = {...lidos, ...editados}..removeWhere((k, x) => x == null || (x is String && x.trim().isEmpty));
  v.remove('confira');
  v.remove('marca');
  switch (tipo) {
    case TipoDocumento.gta:
      return {...v, 'lote_id': loteId, 'direcao': 'entrada', 'quantidade': v['quantidade'] ?? 0};
    case TipoDocumento.recebimentoPintos:
      v
        ..remove('data')
        ..remove('lido');
      return {...v, 'lote_id': loteId, 'mortos_chegada': v['mortos_chegada'] ?? 0};
    case TipoDocumento.cloroPh:
      return {
        'galpao_id': galpaoId,
        'ponto': v['ponto'] ?? 'caixa',
        'ppm': v['ppm'],
        'ph': ?v['ph'],
        'acao_corretiva': ?v['acao_corretiva'],
        'medido_em': _manha(v['data'] as String).toUtc().toIso8601String(),
        'origem': 'manual',
      };
    case TipoDocumento.hidrometro:
      final leitura = v['leitura_hidrometro_m3'];
      return {
        'lote_id': loteId,
        'data': v['data'],
        if (leitura != null) ...{
          'leitura_hidrometro_m3': leitura,
          'lido_em': _manha(v['data'] as String).toUtc().toIso8601String(),
        } else
          'quantidade_litros': v['quantidade_litros'],
      };
    case TipoDocumento.medicamento:
      return {...v, 'lote_id': loteId};
    default:
      throw ArgumentError('tipo sem payload: $tipo');
  }
}

/// Payload da visita técnica lida (matriz da página 4), com os resultados
/// conferidos. Itens sem resultado ficam de fora.
Map<String, dynamic> payloadDaVisita(VisitaLida v, List<Map<String, dynamic>> avaliacoes,
        {required String loteId, required String modelo, bool visto = false}) =>
    {
      'lote_id': loteId,
      'modelo': modelo,
      'realizada_em': v.realizadaEm,
      'avaliacoes': [
        for (final a in avaliacoes)
          if ('${a['resultado'] ?? ''}'.isNotEmpty)
            {
              'item_codigo': a['item_codigo'],
              'resultado': a['resultado'],
              if ('${a['observacao'] ?? ''}'.trim().isNotEmpty) 'observacao': '${a['observacao']}'.trim(),
              'midia_ids': const <String>[],
            },
      ],
      'midia_ids': const <String>[],
      'retirada_racao_em': ?v.retiradaRacaoEm,
      if (visto) 'visto': true,
      if (visto) 'visto_em': DateTime.now().toUtc().toIso8601String(),
    };
