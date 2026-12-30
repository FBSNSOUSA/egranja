/// Ficha do lote, página 3 (Onda B2): regras puras que espelham o servidor
/// (`backend/internal/service/ficha_agua.go` e `ambiencia_conforto.go`) para
/// a grade do hidrômetro, o lembrete da leitura, a faixa de conforto e as
/// ações por equipamento. Tudo funciona com os registros do aparelho.
/// Faixas e limiares são **padrão a validar pelo veterinário**.
library;

double? _num(dynamic v) => (v as num?)?.toDouble();

String _dia(dynamic v) {
  final s = (v ?? '').toString();
  return s.length >= 10 ? s.substring(0, 10) : s;
}

DateTime _soData(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Dia de vida da data (0 = alojamento).
int idadeNaData(DateTime alojamento, DateTime data) =>
    _soData(data).difference(_soData(alojamento)).inDays;

// ── Água (D118, D119) ────────────────────────────────────────────────────

/// Consumo (L) de uma leitura do hidrômetro: diferença para a anterior × 1000.
/// Sem anterior, com troca de hidrômetro ou leitura menor: sem consumo.
double? consumoDerivadoLitros(double? anteriorM3, double leituraM3, {bool troca = false}) {
  if (anteriorM3 == null || troca || leituraM3 < anteriorM3) return null;
  return ((leituraM3 - anteriorM3) * 1000 * 1000).roundToDouble() / 1000;
}

/// Leitura anterior a [lidoEm] entre os registros de água (ignora [ignorarId]).
double? leituraAnterior(List<Map<String, dynamic>> consumos, DateTime lidoEm, {String? ignorarId}) {
  double? valor;
  DateTime? quando;
  for (final c in consumos) {
    final l = _num(c['leitura_hidrometro_m3']);
    final t = DateTime.tryParse((c['lido_em'] ?? '').toString());
    if (l == null || t == null || c['id'] == ignorarId) continue;
    if (t.isBefore(lidoEm) && (quando == null || t.isAfter(quando))) {
      valor = l;
      quando = t;
    }
  }
  return valor;
}

/// Uma linha da grade de água da ficha (dia 1 a 56).
class LinhaAgua {
  final int dia;
  final DateTime data;
  final double? leituraM3;
  final double? consumoM3;

  const LinhaAgua({required this.dia, required this.data, this.leituraM3, this.consumoM3});
}

/// Grade "Avaliação do consumo de água": dia 1..[dias] com a última leitura do
/// dia e o consumo do dia em m³ (soma dos consumos, derivados ou em litros).
List<LinhaAgua> gradeAgua(DateTime alojamento, List<Map<String, dynamic>> consumos, {int dias = 56}) {
  final leitura = <String, ({double v, DateTime t})>{};
  final consumo = <String, double>{};
  for (final c in consumos) {
    final d = _dia(c['data']);
    final q = _num(c['quantidade_litros']);
    if (q != null) consumo[d] = (consumo[d] ?? 0) + q / 1000;
    final l = _num(c['leitura_hidrometro_m3']);
    if (l != null) {
      final t = DateTime.tryParse((c['lido_em'] ?? '').toString()) ?? DateTime.utc(1970);
      final atual = leitura[d];
      if (atual == null || t.isAfter(atual.t)) leitura[d] = (v: l, t: t);
    }
  }
  final base = _soData(alojamento);
  return [
    for (var i = 1; i <= dias; i++)
      () {
        final data = base.add(Duration(days: i));
        final k = data.toIso8601String().substring(0, 10);
        return LinhaAgua(dia: i, data: data, leituraM3: leitura[k]?.v, consumoM3: consumo[k]);
      }(),
  ];
}

/// "07:30:00" ou "07:30" → minutos do dia.
int? minutosDaHora(String? hora) {
  if (hora == null || hora.length < 5) return null;
  final h = int.tryParse(hora.substring(0, 2));
  final m = int.tryParse(hora.substring(3, 5));
  if (h == null || m == null) return null;
  return h * 60 + m;
}

/// D119: a leitura de hoje está pendente quando já passou do horário fixo do
/// galpão e não há leitura do hidrômetro com a data de hoje.
bool leituraPendenteHoje(String? horaLeitura, DateTime agora, List<Map<String, dynamic>> consumos) {
  final min = minutosDaHora(horaLeitura);
  if (min == null || agora.hour * 60 + agora.minute < min) return false;
  final hoje = DateTime(agora.year, agora.month, agora.day).toIso8601String().substring(0, 10);
  return !consumos.any((c) => _dia(c['data']) == hoje && c['leitura_hidrometro_m3'] != null);
}

// ── Ambiência (D123, D124) ───────────────────────────────────────────────

const kConfortoDiaFinal = 30;
const kConfortoMinInicial = 30.0;
const kConfortoMaxInicial = 32.0;
const kConfortoMinFinal = 20.0;
const kConfortoMaxFinal = 24.0;
const kUrReferencia = 55.0;
const kUrMinAceitavel = 50.0;
const kUrMaxAceitavel = 70.0;

/// Equipamentos da grade, na ordem do papel.
const kEquipamentosAmbiente = ['exaustor', 'nebulizador', 'ventilador', 'cortina', 'aquecedor'];

String rotuloEquipamento(String e) => switch (e) {
      'exaustor' => 'Exaustores',
      'nebulizador' => 'Nebulizadores',
      'ventilador' => 'Ventiladores',
      'cortina' => 'Cortinas',
      'aquecedor' => 'Aquecedores',
      _ => e,
    };

/// Faixa de conforto térmico na idade: 30–32 °C no alojamento até 20–24 °C
/// aos 30 dias, constante depois (gráfico da ficha; a validar).
({double min, double max}) faixaConforto(int idade) {
  if (idade < 0) idade = 0;
  if (idade >= kConfortoDiaFinal) return (min: kConfortoMinFinal, max: kConfortoMaxFinal);
  final f = idade / kConfortoDiaFinal;
  double r(double v) => (v * 10).roundToDouble() / 10;
  return (
    min: r(kConfortoMinInicial + (kConfortoMinFinal - kConfortoMinInicial) * f),
    max: r(kConfortoMaxInicial + (kConfortoMaxFinal - kConfortoMaxInicial) * f),
  );
}

/// `acima`, `abaixo` ou `null`.
String? desvioTemperatura(int idade, double? tmin, double? tmax) {
  final f = faixaConforto(idade);
  if (tmax != null && tmax > f.max) return 'acima';
  if (tmin != null && tmin < f.min) return 'abaixo';
  return null;
}

/// `alta`, `baixa` ou `null`.
String? desvioUmidade(double? umin, double? umax) {
  if (umax != null && umax > kUrMaxAceitavel) return 'alta';
  if (umin != null && umin < kUrMinAceitavel) return 'baixa';
  return null;
}

/// Equipamentos sugeridos para o desvio (só sugestão; D124).
List<String> sugerirAcoes(String? temp, String? umid) {
  final s = <String>{};
  if (temp == 'acima') s.addAll(['exaustor', 'ventilador', 'nebulizador', 'cortina']);
  if (temp == 'abaixo') s.addAll(['aquecedor', 'cortina']);
  if (umid == 'alta') s.add('exaustor');
  if (umid == 'baixa' && temp != 'abaixo') s.add('nebulizador');
  return [for (final e in kEquipamentosAmbiente) if (s.contains(e)) e];
}

/// Um dia do controle de ambiente (0 = alojamento).
class DiaAmbiente {
  final int dia;
  final DateTime data;
  final double faixaMin;
  final double faixaMax;
  final double? tempMin;
  final double? tempMax;
  final double? umidMin;
  final double? umidMax;

  /// `manual`, `iot` ou `null` (sem medição).
  final String? fonte;
  final Set<String> acoes;

  const DiaAmbiente({
    required this.dia,
    required this.data,
    required this.faixaMin,
    required this.faixaMax,
    this.tempMin,
    this.tempMax,
    this.umidMin,
    this.umidMax,
    this.fonte,
    this.acoes = const {},
  });

  String? get desvio => desvioTemperatura(dia, tempMin, tempMax);
  String? get desvioUr => desvioUmidade(umidMin, umidMax);
  List<String> get sugestoes => sugerirAcoes(desvio, desvioUr);
}

/// Medição do IoT de um dia (do servidor, quando há sinal).
typedef IotDia = ({double? tempMin, double? tempMax, double? umidMin, double? umidMax});

/// Monta os dias 0..[ultimoDia] com os registros manuais do aparelho (o
/// registro manual do dia prevalece), o IoT por dia quando não há manual
/// e as ações por equipamento.
List<DiaAmbiente> montarAmbiente(
  DateTime alojamento,
  List<Map<String, dynamic>> registros,
  List<Map<String, dynamic>> acoes, {
  Map<int, IotDia> iot = const {},
  int ultimoDia = 56,
}) {
  final manual = <int, List<Map<String, dynamic>>>{};
  for (final r in registros) {
    final d = DateTime.tryParse(_dia(r['data']));
    if (d == null) continue;
    manual.putIfAbsent(idadeNaData(alojamento, d), () => []).add(r);
  }
  final porDia = <int, Set<String>>{};
  for (final a in acoes) {
    final d = DateTime.tryParse(_dia(a['data']));
    final e = a['equipamento'] as String?;
    if (d == null || e == null) continue;
    porDia.putIfAbsent(idadeNaData(alojamento, d), () => <String>{}).add(e);
  }
  double? menor(Iterable<double?> v) {
    final l = v.whereType<double>();
    return l.isEmpty ? null : l.reduce((a, b) => a < b ? a : b);
  }

  double? maior(Iterable<double?> v) {
    final l = v.whereType<double>();
    return l.isEmpty ? null : l.reduce((a, b) => a > b ? a : b);
  }

  final base = _soData(alojamento);
  return [
    for (var i = 0; i <= ultimoDia; i++)
      () {
        final f = faixaConforto(i);
        final m = manual[i];
        final io = iot[i];
        if (m != null) {
          return DiaAmbiente(
            dia: i,
            data: base.add(Duration(days: i)),
            faixaMin: f.min,
            faixaMax: f.max,
            tempMin: menor(m.map((r) => _num(r['temperatura_min']))),
            tempMax: maior(m.map((r) => _num(r['temperatura_max']))),
            umidMin: menor(m.map((r) => _num(r['umidade_min']))),
            umidMax: maior(m.map((r) => _num(r['umidade_max']))),
            fonte: 'manual',
            acoes: porDia[i] ?? const {},
          );
        }
        return DiaAmbiente(
          dia: i,
          data: base.add(Duration(days: i)),
          faixaMin: f.min,
          faixaMax: f.max,
          tempMin: io?.tempMin,
          tempMax: io?.tempMax,
          umidMin: io?.umidMin,
          umidMax: io?.umidMax,
          fonte: io == null ? null : 'iot',
          acoes: porDia[i] ?? const {},
        );
      }(),
  ];
}

// ── Intervalo entre lotes (D125) ─────────────────────────────────────────

/// Intervalo entre lotes (GET /lotes/:id/intervalo).
class IntervaloLotes {
  final String? inicio;
  final String fim;
  final int? dias;
  final String? limpezaGalpao;
  final String? desinfeccaoGalpao;
  final String? desinfeccaoSilo;
  final String? desinfeccaoCaixaAgua;
  final String? caixaAguaFonte;
  final List<String> pendentes;
  final List<String> produtos;

  const IntervaloLotes({
    this.inicio,
    required this.fim,
    this.dias,
    this.limpezaGalpao,
    this.desinfeccaoGalpao,
    this.desinfeccaoSilo,
    this.desinfeccaoCaixaAgua,
    this.caixaAguaFonte,
    this.pendentes = const [],
    this.produtos = const [],
  });

  factory IntervaloLotes.fromJson(Map<String, dynamic> j) => IntervaloLotes(
        inicio: j['inicio'] as String?,
        fim: j['fim'] as String? ?? '',
        dias: (j['dias'] as num?)?.toInt(),
        limpezaGalpao: j['limpeza_galpao'] as String?,
        desinfeccaoGalpao: j['desinfeccao_galpao'] as String?,
        desinfeccaoSilo: j['desinfeccao_silo'] as String?,
        desinfeccaoCaixaAgua: j['desinfeccao_caixa_agua'] as String?,
        caixaAguaFonte: j['caixa_agua_fonte'] as String?,
        pendentes: ((j['pendentes'] as List<dynamic>?) ?? const []).cast<String>(),
        produtos: ((j['produtos'] as List<dynamic>?) ?? const []).cast<String>(),
      );
}
