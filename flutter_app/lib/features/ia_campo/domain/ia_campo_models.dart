/// Modelos da IA de campo (Beta): cama, peso por câmera e som do galpão.
/// [D51]
library;

double? _d(dynamic v) => (v as num?)?.toDouble();

/// Tipos de captura, na ordem de entrega: cama → peso → som.
abstract final class TipoCaptura {
  static const cama = 'cama';
  static const peso = 'peso';
  static const som = 'som';

  static const todos = [cama, peso, som];

  static String rotulo(String tipo) => switch (tipo) {
        cama => 'Cama',
        peso => 'Peso por câmera',
        som => 'Som do galpão',
        _ => tipo,
      };
}

/// Selo exibido junto de todo resultado.
const seloBeta = 'estimado — Beta';

/// Liga/desliga por granja.
class ConfigIACampo {
  final bool cama;
  final bool peso;
  final bool som;

  const ConfigIACampo({this.cama = false, this.peso = false, this.som = false});

  factory ConfigIACampo.fromJson(Map<String, dynamic> j) => ConfigIACampo(
        cama: j['cama_habilitada'] as bool? ?? false,
        peso: j['peso_habilitada'] as bool? ?? false,
        som: j['som_habilitada'] as bool? ?? false,
      );

  bool habilitado(String tipo) => switch (tipo) {
        TipoCaptura.cama => cama,
        TipoCaptura.peso => peso,
        TipoCaptura.som => som,
        _ => false,
      };

  bool get algum => cama || peso || som;

  Map<String, dynamic> toJson() =>
      {'cama_habilitada': cama, 'peso_habilitada': peso, 'som_habilitada': som};

  ConfigIACampo copyWith({bool? cama, bool? peso, bool? som}) =>
      ConfigIACampo(cama: cama ?? this.cama, peso: peso ?? this.peso, som: som ?? this.som);
}

/// Estimativa de uma captura.
class ResultadoIA {
  final String tipo;
  final double? valor;
  final double? valorBruto;
  final double? valorSecundario;
  final double? intervaloInf;
  final double? intervaloSup;
  final double? confianca;
  final String modelo;
  final DateTime? medidoEm;
  final String? regiao;

  const ResultadoIA({
    required this.tipo,
    this.valor,
    this.valorBruto,
    this.valorSecundario,
    this.intervaloInf,
    this.intervaloSup,
    this.confianca,
    this.modelo = '',
    this.medidoEm,
    this.regiao,
  });

  factory ResultadoIA.fromJson(Map<String, dynamic> j) => ResultadoIA(
        tipo: j['tipo'] as String? ?? '',
        valor: _d(j['valor']),
        valorBruto: _d(j['valor_bruto']),
        valorSecundario: _d(j['valor_secundario']),
        intervaloInf: _d(j['intervalo_inf']),
        intervaloSup: _d(j['intervalo_sup']),
        confianca: _d(j['confianca']),
        modelo: j['modelo'] as String? ?? '',
        medidoEm: DateTime.tryParse(j['medido_em'] as String? ?? ''),
        regiao: j['regiao'] as String?,
      );
}

/// Rótulo humano (confirmar ou corrigir).
class RotuloIA {
  final String papel;
  final bool confirmado;
  final double? valor;

  const RotuloIA({required this.papel, required this.confirmado, this.valor});

  factory RotuloIA.fromJson(Map<String, dynamic> j) => RotuloIA(
        papel: j['papel'] as String? ?? '',
        confirmado: j['confirmado'] as bool? ?? false,
        valor: _d(j['valor']),
      );
}

/// Captura enviada para análise.
class CapturaIA {
  final String id;
  final String tipo;
  final String status;
  final String? mensagem;
  final String? aviso;
  final String? regiao;
  final DateTime? capturadoEm;
  final ResultadoIA? resultado;
  final List<RotuloIA> rotulos;

  const CapturaIA({
    required this.id,
    required this.tipo,
    required this.status,
    this.mensagem,
    this.aviso,
    this.regiao,
    this.capturadoEm,
    this.resultado,
    this.rotulos = const [],
  });

  factory CapturaIA.fromJson(Map<String, dynamic> j) => CapturaIA(
        id: j['id'] as String,
        tipo: j['tipo'] as String? ?? '',
        status: j['status'] as String? ?? '',
        mensagem: j['mensagem'] as String?,
        aviso: j['aviso'] as String?,
        regiao: j['regiao'] as String?,
        capturadoEm: DateTime.tryParse(j['capturado_em'] as String? ?? ''),
        resultado: j['resultado'] is Map<String, dynamic>
            ? ResultadoIA.fromJson(j['resultado'] as Map<String, dynamic>)
            : null,
        rotulos: ((j['rotulos'] as List<dynamic>?) ?? const [])
            .map((e) => RotuloIA.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  String get statusRotulo => switch (status) {
        'pendente' => 'Na fila',
        'processando' => 'Analisando',
        'processada' => 'Analisada',
        'rejeitada' => 'Recusada',
        'erro' => 'Erro',
        _ => status,
      };
}

/// Precisão medida, exibida ao usuário.
class DesempenhoIA {
  final int paresPeso;
  final double? mapePct;
  final double? mapeBrutoPct;
  final double fator;
  final int rotulosCama;
  final double? concordanciaCamaPct;
  final int leiturasSom;
  final int alertasSom;
  final int falsosPositivos;

  const DesempenhoIA({
    this.paresPeso = 0,
    this.mapePct,
    this.mapeBrutoPct,
    this.fator = 1,
    this.rotulosCama = 0,
    this.concordanciaCamaPct,
    this.leiturasSom = 0,
    this.alertasSom = 0,
    this.falsosPositivos = 0,
  });

  factory DesempenhoIA.fromJson(Map<String, dynamic> j) {
    final p = (j['peso'] as Map<String, dynamic>?) ?? const {};
    final c = (j['cama'] as Map<String, dynamic>?) ?? const {};
    final s = (j['som'] as Map<String, dynamic>?) ?? const {};
    return DesempenhoIA(
      paresPeso: (p['n_pares'] as num?)?.toInt() ?? 0,
      mapePct: _d(p['mape_pct']),
      mapeBrutoPct: _d(p['mape_bruto_pct']),
      fator: _d(p['fator']) ?? 1,
      rotulosCama: (c['n_rotulos'] as num?)?.toInt() ?? 0,
      concordanciaCamaPct: _d(c['concordancia_pct']),
      leiturasSom: (s['n_leituras'] as num?)?.toInt() ?? 0,
      alertasSom: (s['alertas'] as num?)?.toInt() ?? 0,
      falsosPositivos: (s['falsos_positivos'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Ponto da série do índice sonoro.
class PontoSom {
  final DateTime em;
  final double valor;

  const PontoSom(this.em, this.valor);
}

/// Tendência do índice sonoro do galpão.
class TendenciaSom {
  final List<PontoSom> pontos;
  final double? linhaBase;
  final double? inclinacao48h;
  final String estado;
  final String? motivo;

  const TendenciaSom({this.pontos = const [], this.linhaBase, this.inclinacao48h, this.estado = 'sem_dados', this.motivo});

  factory TendenciaSom.fromJson(Map<String, dynamic> j) => TendenciaSom(
        pontos: ((j['pontos'] as List<dynamic>?) ?? const [])
            .map((e) => e as Map<String, dynamic>)
            .map((e) => PontoSom(DateTime.parse(e['em'] as String), _d(e['valor']) ?? 0))
            .toList(),
        linhaBase: _d(j['linha_base']),
        inclinacao48h: _d(j['inclinacao_48h_dia']),
        estado: j['estado'] as String? ?? 'sem_dados',
        motivo: j['motivo'] as String?,
      );

  bool get atencao => estado == 'atencao';
}

/// Alerta da IA de campo.
class AlertaIA {
  final String id;
  final String tipo;
  final String mensagem;
  final String estado;
  final DateTime? criadoEm;

  const AlertaIA({required this.id, required this.tipo, required this.mensagem, required this.estado, this.criadoEm});

  factory AlertaIA.fromJson(Map<String, dynamic> j) => AlertaIA(
        id: j['id'] as String,
        tipo: j['tipo'] as String? ?? '',
        mensagem: j['mensagem'] as String? ?? '',
        estado: j['estado'] as String? ?? 'aberto',
        criadoEm: DateTime.tryParse(j['created_at'] as String? ?? ''),
      );
}

/// Resumo da tela "IA de campo (Beta)" do lote.
class ResumoIACampo {
  final ConfigIACampo config;
  final bool inferenciaDisponivel;
  final String mensagemInferencia;
  final ResultadoIA? cama;
  final ResultadoIA? peso;
  final ResultadoIA? som;
  final DesempenhoIA desempenho;
  final TendenciaSom tendenciaSom;
  final List<AlertaIA> alertas;
  final int pendentes;

  const ResumoIACampo({
    this.config = const ConfigIACampo(),
    this.inferenciaDisponivel = false,
    this.mensagemInferencia = '',
    this.cama,
    this.peso,
    this.som,
    this.desempenho = const DesempenhoIA(),
    this.tendenciaSom = const TendenciaSom(),
    this.alertas = const [],
    this.pendentes = 0,
  });

  factory ResumoIACampo.fromJson(Map<String, dynamic> j) {
    ResultadoIA? r(String k) =>
        j[k] is Map<String, dynamic> ? ResultadoIA.fromJson(j[k] as Map<String, dynamic>) : null;
    final inf = (j['inferencia'] as Map<String, dynamic>?) ?? const {};
    return ResumoIACampo(
      config: ConfigIACampo.fromJson((j['config'] as Map<String, dynamic>?) ?? const {}),
      inferenciaDisponivel: inf['disponivel'] as bool? ?? false,
      mensagemInferencia: inf['mensagem'] as String? ?? '',
      cama: r('cama'),
      peso: r('peso'),
      som: r('som'),
      desempenho: DesempenhoIA.fromJson((j['desempenho'] as Map<String, dynamic>?) ?? const {}),
      tendenciaSom: TendenciaSom.fromJson((j['tendencia_som'] as Map<String, dynamic>?) ?? const {}),
      alertas: ((j['alertas'] as List<dynamic>?) ?? const [])
          .map((e) => AlertaIA.fromJson(e as Map<String, dynamic>))
          .toList(),
      pendentes: (j['pendentes'] as num?)?.toInt() ?? 0,
    );
  }

  ResultadoIA? ultimo(String tipo) => switch (tipo) {
        TipoCaptura.cama => cama,
        TipoCaptura.peso => peso,
        TipoCaptura.som => som,
        _ => null,
      };
}

/// Texto da precisão medida de cada recurso (sempre visível no card).
String precisaoTexto(String tipo, DesempenhoIA d) {
  String pct(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
  switch (tipo) {
    case TipoCaptura.peso:
      if (d.mapePct == null) {
        return 'Precisão ainda não medida: registre pesagens com balança no mesmo dia (${d.paresPeso} ${d.paresPeso == 1 ? 'comparação' : 'comparações'}).';
      }
      return 'Erro médio contra a balança neste lote: ${pct(d.mapePct!)}% (${d.paresPeso} ${d.paresPeso == 1 ? 'comparação' : 'comparações'}).';
    case TipoCaptura.cama:
      if (d.concordanciaCamaPct == null) {
        return 'Precisão ainda não medida: peça ao técnico para confirmar ou corrigir as fotos.';
      }
      return 'Concordância com o técnico (±1 ponto): ${pct(d.concordanciaCamaPct!)}% (${d.rotulosCama} ${d.rotulosCama == 1 ? 'foto' : 'fotos'}).';
    default:
      return 'Índice heurístico, precisão ainda não validada. Alarmes falsos marcados: ${d.falsosPositivos} de ${d.alertasSom}.';
  }
}
