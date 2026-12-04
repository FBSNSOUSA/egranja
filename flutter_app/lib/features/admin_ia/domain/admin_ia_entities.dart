// Entidades da administração do Registro de Provedores de IA (D40).
//
// Espelham `/api/v1/admin/ai/*`. A chave de API nunca volta do servidor:
// só `tem_chave` e `api_key_last4`.

double? _toDouble(dynamic v) => v == null ? null : (v as num).toDouble();
int _toInt(dynamic v, [int fallback = 0]) => v == null ? fallback : (v as num).toInt();
List<String> _strings(dynamic v) =>
    v is List ? v.map((e) => e.toString()).toList() : const <String>[];

/// Capacidades roteáveis, na ordem de exibição.
const List<String> kCapacidades = ['text', 'vision', 'audio', 'embeddings'];

/// Rótulo pt-BR da capacidade.
String rotuloCapacidade(String c) => switch (c) {
      'text' => 'Texto',
      'vision' => 'Visão',
      'audio' => 'Áudio',
      'embeddings' => 'Embeddings',
      _ => c,
    };

/// Atalho do formulário (preenche URL base e sugere modelos editáveis).
class PresetIA {
  final String nome;
  final String baseUrl;
  final List<String> modelosSugeridos;
  final bool externo;
  final Map<String, dynamic> opcoes;

  const PresetIA({
    required this.nome,
    this.baseUrl = '',
    this.modelosSugeridos = const [],
    this.externo = true,
    this.opcoes = const {},
  });

  factory PresetIA.fromJson(Map<String, dynamic> j) => PresetIA(
        nome: j['nome'] as String? ?? '',
        baseUrl: j['base_url'] as String? ?? '',
        modelosSugeridos: _strings(j['modelos_sugeridos']),
        externo: j['externo'] as bool? ?? true,
        opcoes: (j['opcoes'] as Map<String, dynamic>?) ?? const {},
      );
}

/// Tipo de adaptador disponível no servidor.
class AdaptadorIA {
  final String tipo;
  final String nome;
  final List<String> capacidades;
  final bool exigeBaseUrl;
  final String baseUrlPadrao;
  final bool exigeChave;
  final bool soDesenvolvimento;
  final List<PresetIA> presets;

  const AdaptadorIA({
    required this.tipo,
    required this.nome,
    this.capacidades = const [],
    this.exigeBaseUrl = false,
    this.baseUrlPadrao = '',
    this.exigeChave = false,
    this.soDesenvolvimento = false,
    this.presets = const [],
  });

  factory AdaptadorIA.fromJson(Map<String, dynamic> j) => AdaptadorIA(
        tipo: j['tipo'] as String? ?? '',
        nome: j['nome'] as String? ?? '',
        capacidades: _strings(j['capacidades']),
        exigeBaseUrl: j['exige_base_url'] as bool? ?? false,
        baseUrlPadrao: j['base_url_padrao'] as String? ?? '',
        exigeChave: j['exige_chave'] as bool? ?? false,
        soDesenvolvimento: j['so_desenvolvimento'] as bool? ?? false,
        presets: (j['presets'] as List? ?? const [])
            .map((e) => PresetIA.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Provedor cadastrado (como a API devolve).
class ProvedorIA {
  final String id;
  final String nome;
  final String tipoAdaptador;
  final String? baseUrl;
  final String modelo;
  final List<String> capacidades;
  final Map<String, dynamic> opcoes;
  final int timeoutMs;
  final int maxTokens;
  final double? precoEntradaPorMTok;
  final double? precoSaidaPorMTok;
  final String moeda;
  final double? limiteCustoMensal;
  final bool externo;
  final bool ativo;
  final bool temChave;
  final String? apiKeyLast4;
  final String breaker;
  final double custoMes;
  final bool orcamentoEsgotado;
  final bool adaptadorDisponivel;

  const ProvedorIA({
    required this.id,
    required this.nome,
    required this.tipoAdaptador,
    this.baseUrl,
    required this.modelo,
    this.capacidades = const [],
    this.opcoes = const {},
    this.timeoutMs = 20000,
    this.maxTokens = 1024,
    this.precoEntradaPorMTok,
    this.precoSaidaPorMTok,
    this.moeda = 'USD',
    this.limiteCustoMensal,
    this.externo = true,
    this.ativo = true,
    this.temChave = false,
    this.apiKeyLast4,
    this.breaker = 'fechado',
    this.custoMes = 0,
    this.orcamentoEsgotado = false,
    this.adaptadorDisponivel = true,
  });

  factory ProvedorIA.fromJson(Map<String, dynamic> j) => ProvedorIA(
        id: j['id'] as String,
        nome: j['nome'] as String? ?? '',
        tipoAdaptador: j['tipo_adaptador'] as String? ?? '',
        baseUrl: j['base_url'] as String?,
        modelo: j['modelo'] as String? ?? '',
        capacidades: _strings(j['capacidades']),
        opcoes: (j['opcoes'] as Map<String, dynamic>?) ?? const {},
        timeoutMs: _toInt(j['timeout_ms'], 20000),
        maxTokens: _toInt(j['max_tokens'], 1024),
        precoEntradaPorMTok: _toDouble(j['preco_entrada_por_mtok']),
        precoSaidaPorMTok: _toDouble(j['preco_saida_por_mtok']),
        moeda: j['moeda'] as String? ?? 'USD',
        limiteCustoMensal: _toDouble(j['limite_custo_mensal']),
        externo: j['externo'] as bool? ?? true,
        ativo: j['ativo'] as bool? ?? true,
        temChave: j['tem_chave'] as bool? ?? false,
        apiKeyLast4: j['api_key_last4'] as String?,
        breaker: j['breaker'] as String? ?? 'fechado',
        custoMes: _toDouble(j['custo_mes']) ?? 0,
        orcamentoEsgotado: j['orcamento_esgotado'] as bool? ?? false,
        adaptadorDisponivel: j['adaptador_disponivel'] as bool? ?? true,
      );

  /// Situação para o selo do card.
  String get situacao {
    if (!ativo) return 'Inativo';
    if (!adaptadorDisponivel) return 'Indisponível neste ambiente';
    if (breaker == 'aberto') return 'Fora da fila (falhas)';
    if (orcamentoEsgotado) return 'Orçamento estourado';
    return 'Ativo';
  }
}

/// Corpo de criação/edição. [apiKey] `null` mantém a chave salva; `''` remove.
class ProvedorInput {
  final String nome;
  final String tipoAdaptador;
  final String? baseUrl;
  final String modelo;
  final String? apiKey;
  final List<String> capacidades;
  final Map<String, dynamic> opcoes;
  final int timeoutMs;
  final int maxTokens;
  final double? precoEntradaPorMTok;
  final double? precoSaidaPorMTok;
  final String moeda;
  final double? limiteCustoMensal;
  final bool externo;
  final bool ativo;

  const ProvedorInput({
    required this.nome,
    required this.tipoAdaptador,
    this.baseUrl,
    required this.modelo,
    this.apiKey,
    required this.capacidades,
    this.opcoes = const {},
    this.timeoutMs = 20000,
    this.maxTokens = 1024,
    this.precoEntradaPorMTok,
    this.precoSaidaPorMTok,
    this.moeda = 'USD',
    this.limiteCustoMensal,
    this.externo = true,
    this.ativo = true,
  });

  Map<String, dynamic> toJson() => {
        'nome': nome,
        'tipo_adaptador': tipoAdaptador,
        'base_url': (baseUrl == null || baseUrl!.isEmpty) ? null : baseUrl,
        'modelo': modelo,
        if (apiKey != null) 'api_key': apiKey,
        'capacidades': capacidades,
        'opcoes': opcoes,
        'timeout_ms': timeoutMs,
        'max_tokens': maxTokens,
        'preco_entrada_por_mtok': precoEntradaPorMTok,
        'preco_saida_por_mtok': precoSaidaPorMTok,
        'moeda': moeda,
        'limite_custo_mensal': limiteCustoMensal,
        'externo': externo,
        'ativo': ativo,
      };
}

/// Resultado do "Testar conexão".
class TesteConexao {
  final bool ok;
  final int latenciaMs;
  final String modelo;
  final String erro;
  final String erroTipo;

  const TesteConexao({
    required this.ok,
    this.latenciaMs = 0,
    this.modelo = '',
    this.erro = '',
    this.erroTipo = '',
  });

  factory TesteConexao.fromJson(Map<String, dynamic> j) => TesteConexao(
        ok: j['ok'] as bool? ?? false,
        latenciaMs: _toInt(j['latencia_ms']),
        modelo: j['modelo'] as String? ?? '',
        erro: j['erro'] as String? ?? '',
        erroTipo: j['erro_tipo'] as String? ?? '',
      );
}

/// Item da ordem de uso.
class ProvedorRef {
  final String id;
  final String nome;
  final bool ativo;
  final bool externo;
  final String breaker;

  const ProvedorRef({
    required this.id,
    required this.nome,
    this.ativo = true,
    this.externo = true,
    this.breaker = 'fechado',
  });

  factory ProvedorRef.fromJson(Map<String, dynamic> j) => ProvedorRef(
        id: j['id'] as String,
        nome: j['nome'] as String? ?? '',
        ativo: j['ativo'] as bool? ?? true,
        externo: j['externo'] as bool? ?? true,
        breaker: j['breaker'] as String? ?? 'fechado',
      );
}

/// Ordem por capacidade de um escopo.
class OrdemIA {
  final String escopoTipo;
  final String? escopoId;
  final Map<String, List<ProvedorRef>> ordem;
  final List<String> semProvedor;

  const OrdemIA({
    this.escopoTipo = 'global',
    this.escopoId,
    this.ordem = const {},
    this.semProvedor = const [],
  });

  factory OrdemIA.fromJson(Map<String, dynamic> j) {
    final raw = (j['ordem'] as Map<String, dynamic>?) ?? const {};
    return OrdemIA(
      escopoTipo: j['escopo_tipo'] as String? ?? 'global',
      escopoId: j['escopo_id'] as String?,
      ordem: {
        for (final c in kCapacidades)
          c: (raw[c] as List? ?? const [])
              .map((e) => ProvedorRef.fromJson(e as Map<String, dynamic>))
              .toList(),
      },
      semProvedor: _strings(j['sem_provedor']),
    );
  }
}

/// Linha do painel de uso e custo.
class UsoLinha {
  final String? providerId;
  final String nome;
  final int chamadas;
  final int falhas;
  final int fallbacks;
  final int tokensEntrada;
  final int tokensSaida;
  final double custo;
  final double latenciaP50;
  final double latenciaP95;

  const UsoLinha({
    this.providerId,
    required this.nome,
    this.chamadas = 0,
    this.falhas = 0,
    this.fallbacks = 0,
    this.tokensEntrada = 0,
    this.tokensSaida = 0,
    this.custo = 0,
    this.latenciaP50 = 0,
    this.latenciaP95 = 0,
  });

  factory UsoLinha.fromJson(Map<String, dynamic> j) => UsoLinha(
        providerId: j['provider_id'] as String?,
        nome: j['provider_nome'] as String? ?? '',
        chamadas: _toInt(j['chamadas']),
        falhas: _toInt(j['falhas']),
        fallbacks: _toInt(j['fallbacks']),
        tokensEntrada: _toInt(j['tokens_entrada']),
        tokensSaida: _toInt(j['tokens_saida']),
        custo: _toDouble(j['custo']) ?? 0,
        latenciaP50: _toDouble(j['latencia_p50_ms']) ?? 0,
        latenciaP95: _toDouble(j['latencia_p95_ms']) ?? 0,
      );

  double get taxaFalha => chamadas == 0 ? 0 : falhas * 100 / chamadas;
  double get taxaFallback => chamadas == 0 ? 0 : fallbacks * 100 / chamadas;
}

/// Ponto do gráfico diário.
class UsoDia {
  final DateTime dia;
  final int chamadas;
  final double custo;

  const UsoDia({required this.dia, this.chamadas = 0, this.custo = 0});

  factory UsoDia.fromJson(Map<String, dynamic> j) => UsoDia(
        dia: DateTime.parse(j['dia'] as String),
        chamadas: _toInt(j['chamadas']),
        custo: _toDouble(j['custo']) ?? 0,
      );
}

/// Painel do mês.
class UsoIA {
  final String mes;
  final List<UsoLinha> provedores;
  final List<UsoDia> dias;
  final UsoLinha total;

  const UsoIA({
    required this.mes,
    this.provedores = const [],
    this.dias = const [],
    this.total = const UsoLinha(nome: 'Total'),
  });

  factory UsoIA.fromJson(Map<String, dynamic> j) => UsoIA(
        mes: j['mes'] as String? ?? '',
        provedores: (j['provedores'] as List? ?? const [])
            .map((e) => UsoLinha.fromJson(e as Map<String, dynamic>))
            .toList(),
        dias: (j['dias'] as List? ?? const [])
            .map((e) => UsoDia.fromJson(e as Map<String, dynamic>))
            .toList(),
        total: j['total'] is Map<String, dynamic>
            ? UsoLinha.fromJson(j['total'] as Map<String, dynamic>)
            : const UsoLinha(nome: 'Total'),
      );

  /// CSV (separador `;`, decimal com vírgula) para exportação.
  String toCsv() {
    String n(num v, [int casas = 2]) =>
        v.toStringAsFixed(casas).replaceAll('.', ',');
    final b = StringBuffer(
        'provedor;chamadas;falhas;fallbacks;tokens_entrada;tokens_saida;custo;latencia_p95_ms\n');
    for (final p in [...provedores, total]) {
      b.writeln(
          '${p.nome};${p.chamadas};${p.falhas};${p.fallbacks};${p.tokensEntrada};${p.tokensSaida};${n(p.custo, 6)};${n(p.latenciaP95, 0)}');
    }
    return b.toString();
  }
}

/// Entrada da auditoria.
class AuditoriaIA {
  final int id;
  final DateTime createdAt;
  final String? usuarioNome;
  final String acao;
  final String entidade;
  final String? entidadeId;
  final Map<String, dynamic>? antes;
  final Map<String, dynamic>? depois;

  const AuditoriaIA({
    required this.id,
    required this.createdAt,
    this.usuarioNome,
    required this.acao,
    required this.entidade,
    this.entidadeId,
    this.antes,
    this.depois,
  });

  factory AuditoriaIA.fromJson(Map<String, dynamic> j) => AuditoriaIA(
        id: _toInt(j['id']),
        createdAt: DateTime.parse(j['created_at'] as String),
        usuarioNome: j['usuario_nome'] as String?,
        acao: j['acao'] as String? ?? '',
        entidade: j['entidade'] as String? ?? '',
        entidadeId: j['entidade_id'] as String?,
        antes: j['antes'] as Map<String, dynamic>?,
        depois: j['depois'] as Map<String, dynamic>?,
      );

  /// Rótulo pt-BR da ação.
  String get acaoRotulo => switch (acao) {
        'create' => 'Cadastrou provedor',
        'update' => 'Editou provedor',
        'update_key' => 'Alterou a chave',
        'delete' => 'Removeu provedor',
        'activate' => 'Ativou provedor',
        'deactivate' => 'Desativou provedor',
        'reorder' => 'Mudou a ordem',
        'test' => 'Testou conexão',
        'breaker_reset' => 'Recolocou na fila',
        'config' => 'Mudou o limite diário',
        _ => acao,
      };

  /// Nome do provedor/capacidade afetada, quando houver.
  String get resumo {
    final d = depois ?? antes ?? const {};
    if (d['nome'] != null) return d['nome'].toString();
    if (d['capacidade'] != null) {
      return 'Capacidade ${rotuloCapacidade(d['capacidade'].toString())}';
    }
    if (d['limite_diario_usuario'] != null) {
      return '${d['limite_diario_usuario']} chamadas/dia por usuário';
    }
    return '';
  }
}
