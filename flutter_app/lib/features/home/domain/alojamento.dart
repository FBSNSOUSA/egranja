/// Regras do alojamento integrado (Onda A, D103, D104, D108), espelho de
/// `backend/internal/operacional/alojamento.go`. Ficam no app para o
/// assistente e os cards funcionarem sem sinal.
library;

/// Linhagem canônica (curva) a partir do código da integradora, ex.:
/// `RO_95TM1` → Ross 308. Mapa provisório, a validar com a integradora.
String? linhagemCanonica(String? codigo) {
  final c = (codigo ?? '').trim().toUpperCase();
  if (c.isEmpty) return null;
  if (c.contains('ROSS') || c.startsWith('RO')) return 'Ross 308';
  if (c.contains('COBB') || c.startsWith('CO') || c.startsWith('CB')) return 'Cobb 500';
  if (c.contains('HUBBARD') || c.startsWith('HU') || c.startsWith('HB')) return 'Hubbard';
  return null;
}

/// Uma linha da "Formação do lote" (origem dos pintos).
class OrigemLote {
  final String id;
  final String incubatorio;
  final int quantidadeAlojada;
  final int? quantidadeProgramada;
  final String sexo; // Femea | Macho | Misto
  final String? linhagemCodigo;
  final String? linhagem;
  final int? idadeMatrizSemanas;
  final String? loteRecria;
  final bool recriaGlobalGap;
  final String? loteProducao;
  final bool producaoGlobalGap;

  const OrigemLote({
    required this.id,
    required this.incubatorio,
    required this.quantidadeAlojada,
    this.quantidadeProgramada,
    this.sexo = 'Misto',
    this.linhagemCodigo,
    this.linhagem,
    this.idadeMatrizSemanas,
    this.loteRecria,
    this.recriaGlobalGap = false,
    this.loteProducao,
    this.producaoGlobalGap = false,
  });

  /// Linhagem usada na curva: a informada ou a deduzida do código.
  String? get linhagemEfetiva => (linhagem != null && linhagem!.isNotEmpty) ? linhagem : linhagemCanonica(linhagemCodigo);

  factory OrigemLote.fromJson(Map<String, dynamic> j) => OrigemLote(
        id: j['id']?.toString() ?? '',
        incubatorio: j['incubatorio'] as String? ?? '',
        quantidadeAlojada: (j['quantidade_alojada'] as num?)?.toInt() ?? 0,
        quantidadeProgramada: (j['quantidade_programada'] as num?)?.toInt(),
        sexo: j['sexo'] as String? ?? 'Misto',
        linhagemCodigo: j['linhagem_codigo'] as String?,
        linhagem: j['linhagem'] as String?,
        idadeMatrizSemanas: (j['idade_matriz_semanas'] as num?)?.toInt(),
        loteRecria: j['lote_recria'] as String?,
        recriaGlobalGap: j['recria_global_gap'] == true,
        loteProducao: j['lote_producao'] as String?,
        producaoGlobalGap: j['producao_global_gap'] == true,
      );

  /// Payload da entidade `lote_origem` do sync.
  Map<String, dynamic> toPayload(String loteId) {
    String? t(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    return {
      'lote_id': loteId,
      'incubatorio': incubatorio.trim(),
      'quantidade_alojada': quantidadeAlojada,
      'quantidade_programada': quantidadeProgramada,
      'sexo': sexo,
      'linhagem_codigo': t(linhagemCodigo),
      'linhagem': t(linhagemEfetiva),
      'idade_matriz_semanas': idadeMatrizSemanas,
      'lote_recria': t(loteRecria),
      'recria_global_gap': recriaGlobalGap,
      'lote_producao': t(loteProducao),
      'producao_global_gap': producaoGlobalGap,
    };
  }
}

/// Resultado derivado das origens (D103).
class Formacao {
  final int origens;
  final int programada;
  final int alojada;
  final int mortosChegada;
  final String tipo;
  final String? linhagem;

  const Formacao({
    required this.origens,
    required this.programada,
    required this.alojada,
    required this.mortosChegada,
    required this.tipo,
    this.linhagem,
  });

  /// Aves do lote: soma das alojadas menos os mortos na chegada (D104).
  int get avesAlojadas => alojada - mortosChegada;
}

/// Soma as origens: tipo = sexo único ou Misto; linhagem = a de maior
/// quantidade.
Formacao calcularFormacao(List<OrigemLote> origens, {int mortosChegada = 0}) {
  var alojada = 0, programada = 0;
  final sexos = <String>{};
  final porLinhagem = <String, int>{};
  for (final o in origens) {
    alojada += o.quantidadeAlojada;
    programada += o.quantidadeProgramada ?? 0;
    sexos.add(o.sexo);
    final lin = o.linhagemEfetiva ?? o.linhagemCodigo?.trim();
    if (lin != null && lin.isNotEmpty) porLinhagem[lin] = (porLinhagem[lin] ?? 0) + o.quantidadeAlojada;
  }
  final nomes = porLinhagem.keys.toList()
    ..sort((a, b) {
      final c = porLinhagem[b]!.compareTo(porLinhagem[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  return Formacao(
    origens: origens.length,
    programada: programada,
    alojada: alojada,
    mortosChegada: mortosChegada,
    tipo: sexos.length == 1 ? sexos.first : 'Misto',
    linhagem: nomes.isEmpty ? null : nomes.first,
  );
}

/// Limiares do recebimento: padrão a validar pelo veterinário (D108).
const int kLimiteTransporteMin = 6 * 60;
const double kLimiteQuedaPinteiraC = 3.0;
const double kLimiteTempAviarioMinC = 30.0;
const double kLimiteMortosChegadaPct = 0.5;

/// Texto de cada alerta do recebimento.
const Map<String, String> kAlertasRecebimento = {
  'transporte_longo': 'Transporte acima de 6 h',
  'queda_temperatura_pinteira': 'Queda de 3 °C ou mais na pinteira',
  'aviario_frio': 'Aviário abaixo de 30 °C no recebimento',
  'mortos_chegada_alto': 'Mortos na chegada acima de 0,5%',
};

/// Calculados do recebimento (tempo de transporte, queda de temperatura e
/// alertas).
class AnaliseRecebimento {
  final int? tempoTransporteMin;
  final double? quedaPinteiraC;
  final List<String> alertas;
  const AnaliseRecebimento({this.tempoTransporteMin, this.quedaPinteiraC, this.alertas = const []});

  /// "11 h 30 min".
  String? get tempoTransporteTexto {
    final m = tempoTransporteMin;
    if (m == null) return null;
    final h = m ~/ 60, r = m % 60;
    if (h == 0) return '$r min';
    return r == 0 ? '$h h' : '$h h $r min';
  }
}

AnaliseRecebimento analisarRecebimento({
  DateTime? carregamento,
  DateTime? chegada,
  double? tempCarregamento,
  double? tempChegada,
  double? tempAviario,
  int mortosChegada = 0,
  int recebidos = 0,
}) {
  final alertas = <String>[];
  int? tempo;
  double? queda;
  if (carregamento != null && chegada != null) {
    tempo = chegada.difference(carregamento).inMinutes;
    if (tempo > kLimiteTransporteMin) alertas.add('transporte_longo');
  }
  if (tempCarregamento != null && tempChegada != null) {
    queda = ((tempCarregamento - tempChegada) * 10).roundToDouble() / 10;
    if (queda >= kLimiteQuedaPinteiraC) alertas.add('queda_temperatura_pinteira');
  }
  if (tempAviario != null && tempAviario < kLimiteTempAviarioMinC) alertas.add('aviario_frio');
  if (recebidos > 0 && mortosChegada * 100 / recebidos > kLimiteMortosChegadaPct) alertas.add('mortos_chegada_alto');
  return AnaliseRecebimento(tempoTransporteMin: tempo, quedaPinteiraC: queda, alertas: alertas);
}

/// Hora civil no formato do protocolo (`AAAA-MM-DDTHH:MM`).
String horaIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}'
    'T${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Lê a hora civil gravada (sem fuso).
DateTime? lerHora(Object? v) {
  if (v == null) return null;
  final s = v.toString().replaceAll('Z', '');
  return DateTime.tryParse(s.length >= 16 ? s.substring(0, 16) : s);
}

/// Produtos mais comuns na ficha (sugestões; o texto é livre).
const List<String> kVacinasSugeridas = [
  'HVT-IBD (vetorizada)',
  'HVT-ND (vetorizada)',
  'Marek (HVT)',
  'Bouba suave',
  'Bronquite infecciosa (IB)',
  'Gumboro',
  'Newcastle',
  'Coccidiose',
  'Probiótico',
];

/// Rótulos de sexo e conceito.
const Map<String, String> kSexos = {'Femea': 'Fêmea', 'Macho': 'Macho', 'Misto': 'Misto'};
const Map<String, String> kConceitos = {'bom': 'Bom', 'regular': 'Regular', 'ruim': 'Ruim'};
