import 'package:egranja_flutter/features/lote_detail/domain/entities/mortalidade.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';

/// Ficha do lote, página 2 (Onda B1): os quatro tipos de baixa da ficha da
/// integradora (D110), o lançamento rápido (D114) e a grade semanal (D111),
/// montada no aparelho a partir dos registros locais (funciona sem rede; o
/// servidor calcula a mesma grade em GET /lotes/:id/relatorio/mortalidade-semanal).

/// Linhas da ficha, na ordem do papel.
class GrupoFicha {
  static const natural = 'natural';
  static const locomotor = 'locomotor';
  static const refugo = 'refugo_caquetico';
  static const outros = 'outros';

  static const ordem = [natural, locomotor, refugo, outros];

  /// Rótulo da linha na grade (igual ao papel).
  static String rotulo(String grupo) => switch (grupo) {
        natural => 'Natural',
        locomotor => 'Eliminado: problema locomotor',
        refugo => 'Eliminado: refugos/caquéticos',
        _ => 'Eliminado: outros',
      };

  /// Rótulo curto (contadores do lançamento rápido).
  static String rotuloCurto(String grupo) => switch (grupo) {
        natural => 'Natural',
        locomotor => 'Problema locomotor',
        refugo => 'Refugo/caquético',
        _ => 'Eliminado – outros',
      };

  /// Tipo de baixa gravado para a linha.
  static String tipoBaixa(String grupo) => grupo == natural ? 'natural' : 'eliminado';

  /// Causa padrão de cada contador do lançamento rápido (D114).
  static String causaPadrao(String grupo) => switch (grupo) {
        natural => 'Natural',
        locomotor => 'Problemas Locomotores',
        refugo => 'Refugo',
        _ => 'Eliminado Outros',
      };
}

/// Grupo de causa quando a lista do servidor ainda não chegou (códigos da
/// migration 001110).
const _grupoPorCodigo = {
  'Problemas Locomotores': GrupoFicha.locomotor,
  'Refugo': GrupoFicha.refugo,
  'Caquetico': GrupoFicha.refugo,
  'Descarte': GrupoFicha.outros,
  'Eliminado Outros': GrupoFicha.outros,
  'Outra': GrupoFicha.outros,
};

/// Linha da ficha de um registro: baixa natural é sempre "natural";
/// eliminado vai para locomotor, refugo/caquético ou outros conforme o grupo
/// da causa (mesma regra do servidor, service.GrupoDaBaixa).
String grupoDaBaixa(String tipoBaixa, String causa, {List<CausaMortalidade>? causas}) {
  if (tipoBaixa != 'eliminado') return GrupoFicha.natural;
  String? grupo;
  for (final c in causas ?? const <CausaMortalidade>[]) {
    if (c.codigo == causa) grupo = c.grupoFicha;
  }
  grupo ??= _grupoPorCodigo[causa];
  return (grupo == GrupoFicha.locomotor || grupo == GrupoFicha.refugo) ? grupo! : GrupoFicha.outros;
}

/// Grupo de um registro de mortalidade.
String grupoDoRegistro(Mortalidade m, {List<CausaMortalidade>? causas}) =>
    m.grupoFicha ?? grupoDaBaixa(m.tipoBaixa, m.causa, causas: causas);

/// Marca na observação dos registros criados pelo lançamento rápido: relançar
/// o mesmo dia edita esses registros em vez de duplicar (D114).
const kMarcaLancamentoRapido = 'Lançamento rápido';

bool ehLancamentoRapido(Mortalidade m) => (m.observacao ?? '').startsWith(kMarcaLancamentoRapido);

/// Um contador do lançamento rápido.
class ContadorBaixa {
  final String grupo;
  final int quantidade;

  /// Causa detalhada (opcional); sem ela vale [GrupoFicha.causaPadrao].
  final String? causa;

  const ContadorBaixa({required this.grupo, this.quantidade = 0, this.causa});

  String get causaEfetiva => causa ?? GrupoFicha.causaPadrao(grupo);

  ContadorBaixa copyWith({int? quantidade, String? causa, bool limparCausa = false}) => ContadorBaixa(
        grupo: grupo,
        quantidade: quantidade ?? this.quantidade,
        causa: limparCausa ? null : (causa ?? this.causa),
      );
}

/// Contadores do dia [data] a partir dos registros do lançamento rápido
/// já gravados (para reabrir e editar).
Map<String, ContadorBaixa> contadoresDoDia(List<Mortalidade> registros, String data,
    {List<CausaMortalidade>? causas}) {
  final out = {for (final g in GrupoFicha.ordem) g: ContadorBaixa(grupo: g)};
  for (final m in registros) {
    if (m.data.length < 10 || m.data.substring(0, 10) != data || !ehLancamentoRapido(m)) continue;
    final g = grupoDoRegistro(m, causas: causas);
    final atual = out[g]!;
    final padrao = m.causa == GrupoFicha.causaPadrao(g);
    out[g] = atual.copyWith(quantidade: atual.quantidade + m.quantidade, causa: padrao ? null : m.causa);
  }
  return out;
}

// ── Grade semanal (D111) ─────────────────────────────────────────────────

class LinhaGrade {
  final String grupo;
  final List<int> dias;
  int total = 0;

  LinhaGrade(this.grupo) : dias = List.filled(7, 0);

  String get rotulo => GrupoFicha.rotulo(grupo);
}

class SemanaGrade {
  final int semana;
  final List<DateTime> datas;
  final List<LinhaGrade> linhas;
  int totalSemana = 0;
  int acumulado = 0;
  double pctSemanal = 0;
  double pctAcumulado = 0;

  SemanaGrade(this.semana, this.datas) : linhas = [for (final g in GrupoFicha.ordem) LinhaGrade(g)];

  /// Total de um dia (coluna).
  int totalDia(int d) => linhas.fold(0, (s, l) => s + l.dias[d]);
}

class GradeMortalidade {
  final DateTime alojamento;
  final int avesAlojadas;
  final List<String> diasSemana;
  final List<SemanaGrade> semanas;
  final Map<String, int> totalPorGrupo;
  final int total;
  final double pctTotal;

  const GradeMortalidade({
    required this.alojamento,
    required this.avesAlojadas,
    required this.diasSemana,
    required this.semanas,
    required this.totalPorGrupo,
    required this.total,
    required this.pctTotal,
  });
}

/// Baixa já classificada na linha da ficha.
typedef BaixaFicha = ({DateTime data, int quantidade, String grupo});

/// Semanas mínimas da ficha (01 a 09).
const kSemanasFicha = 9;

const _diasCurtos = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

double _arred2(double v) => (v * 100).roundToDouble() / 100;

int _idade(DateTime alojamento, DateTime data) {
  final a = DateTime.utc(alojamento.year, alojamento.month, alojamento.day);
  final d = DateTime.utc(data.year, data.month, data.day);
  final idade = d.difference(a).inDays;
  return idade < 1 ? 1 : idade; // a baixa do dia do alojamento entra no dia 1
}

/// Distribui as baixas na grade da ficha (mesma regra do servidor): o dia
/// de vida d cai na semana (d-1)/7+1, coluna (d-1)%7; a % semanal e a
/// acumulada são sobre as aves ALOJADAS (D111, a validar).
GradeMortalidade montarGradeMortalidade(DateTime alojamento, int alojadas, List<BaixaFicha> baixas) {
  final base = DateTime(alojamento.year, alojamento.month, alojamento.day);
  var nSemanas = kSemanasFicha;
  for (final b in baixas) {
    final s = (_idade(base, b.data) - 1) ~/ 7 + 1;
    if (s > nSemanas) nSemanas = s;
  }
  final semanas = [
    for (var s = 0; s < nSemanas; s++)
      SemanaGrade(s + 1, [for (var d = 0; d < 7; d++) DateTime(base.year, base.month, base.day + s * 7 + d + 1)]),
  ];
  final porGrupo = {for (final g in GrupoFicha.ordem) g: 0};
  for (final b in baixas) {
    final idade = _idade(base, b.data);
    final g = GrupoFicha.ordem.contains(b.grupo) ? b.grupo : GrupoFicha.outros;
    final linha = semanas[(idade - 1) ~/ 7].linhas[GrupoFicha.ordem.indexOf(g)];
    linha.dias[(idade - 1) % 7] += b.quantidade;
    linha.total += b.quantidade;
    porGrupo[g] = porGrupo[g]! + b.quantidade;
  }
  var acum = 0;
  for (final s in semanas) {
    s.totalSemana = s.linhas.fold(0, (t, l) => t + l.total);
    acum += s.totalSemana;
    s.acumulado = acum;
    if (alojadas > 0) {
      s.pctSemanal = _arred2(s.totalSemana / alojadas * 100);
      s.pctAcumulado = _arred2(acum / alojadas * 100);
    }
  }
  return GradeMortalidade(
    alojamento: base,
    avesAlojadas: alojadas,
    diasSemana: [for (var d = 0; d < 7; d++) _diasCurtos[DateTime(base.year, base.month, base.day + d + 1).weekday - 1]],
    semanas: semanas,
    totalPorGrupo: porGrupo,
    total: acum,
    pctTotal: alojadas > 0 ? _arred2(acum / alojadas * 100) : 0,
  );
}

/// Grade a partir dos registros de mortalidade do lote.
GradeMortalidade gradeDosRegistros(DateTime alojamento, int alojadas, List<Mortalidade> registros,
    {List<CausaMortalidade>? causas}) {
  final baixas = <BaixaFicha>[
    for (final m in registros)
      if (DateTime.tryParse(m.data) case final d?)
        (data: d, quantidade: m.quantidade, grupo: grupoDoRegistro(m, causas: causas)),
  ];
  return montarGradeMortalidade(alojamento, alojadas, baixas);
}
