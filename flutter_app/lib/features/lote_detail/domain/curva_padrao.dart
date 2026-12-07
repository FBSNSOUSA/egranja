import 'dart:math' as math;

/// Curva de peso padrão da linhagem, EMBUTIDA no app (funciona sem internet).
///
/// Decisão (pacote Granjex): em vez de buscar `GET /benchmarks/{linhagem}` e
/// guardar em cache, as tabelas vão no app. Motivos: são poucas (2 linhagens
/// x 8 pontos semanais), mudam raramente, e o técnico precisa do peso
/// esperado já na primeira pesagem de um aparelho que nunca teve sinal. Um
/// cache só ajudaria depois do primeiro acesso online.
///
/// Fonte única no servidor: `backend/internal/benchmark/data.go`. Este arquivo
/// repete os mesmos pontos e a mesma regra (D23): entre as semanas a
/// interpolação é geométrica (log-linear) e depois do dia 49 há uma
/// extrapolação linear curta até o dia 56. Os testes
/// (`test/features/lote_detail/domain/curva_padrao_test.dart`) usam os mesmos
/// valores de referência de `data_test.go`; se a tabela do servidor mudar,
/// atualize aqui e os dois testes.
class CurvaPadrao {
  const CurvaPadrao._({
    required this.linhagem,
    required this.sexo,
    required this.fonte,
    required this.status,
    required this.pontos,
  });

  /// Nome canônico da linhagem ("Cobb 500").
  final String linhagem;

  /// "misto" enquanto não houver tabelas por sexo (D23 / DOM-007).
  final String sexo;
  final String fonte;

  /// "a validar" até a conferência com o manual oficial.
  final String status;

  /// Pontos semanais: (dia, peso em g).
  final List<(int, double)> pontos;

  /// Último dia estimado (como `benchmark.DiaMaximo`).
  static const diaMaximo = 56;

  /// Rótulo curto para a tela: "Cobb 500 · curva mista". O [status] interno
  /// ("a validar") não aparece para o usuário: é controle da equipe.
  String get rotulo => '$linhagem · curva $sexoRotulo';

  String get sexoRotulo => sexo == 'misto' ? 'mista' : sexo;

  /// Peso padrão (g) na idade [dia], sem arredondar. `null` fora de 0..56.
  double? pesoNoDia(int dia) {
    if (dia < 0 || dia > diaMaximo || pontos.isEmpty) return null;
    for (final p in pontos) {
      if (p.$1 == dia) return p.$2;
    }
    final n = pontos.length;
    if (dia > pontos[n - 1].$1) {
      final a = pontos[n - 2], b = pontos[n - 1];
      final inc = (b.$2 - a.$2) / (b.$1 - a.$1);
      return b.$2 + inc * (dia - b.$1);
    }
    for (var i = 0; i < n - 1; i++) {
      final a = pontos[i], b = pontos[i + 1];
      if (dia > a.$1 && dia < b.$1) {
        final f = (dia - a.$1) / (b.$1 - a.$1);
        if (a.$2 <= 0 || b.$2 <= 0) return a.$2 + f * (b.$2 - a.$2);
        return a.$2 * math.pow(b.$2 / a.$2, f);
      }
    }
    return null;
  }

  /// Curva diária de 0 até [ateDia] (limitado a [diaMaximo]).
  List<(int, double)> diaria(int ateDia) {
    final fim = math.min(ateDia, diaMaximo);
    return [
      for (var d = 0; d <= fim; d++) (d, pesoNoDia(d)!),
    ];
  }

  static const _cobb500 = CurvaPadrao._(
    linhagem: 'Cobb 500',
    sexo: 'misto',
    fonte: 'Cobb 500 Performance & Nutrition Supplement 2022',
    status: 'a validar',
    pontos: [
      (0, 42), (7, 202), (14, 570), (21, 1116), //
      (28, 1656), (35, 2348), (42, 2857), (49, 3414),
    ],
  );

  static const _ross308 = CurvaPadrao._(
    linhagem: 'Ross 308',
    sexo: 'misto',
    fonte: 'Aviagen Ross 308 Performance Objectives 2022',
    status: 'a validar',
    pontos: [
      (0, 42), (7, 197), (14, 545), (21, 1070), //
      (28, 1728), (35, 2464), (42, 3203), (49, 3900),
    ],
  );

  static const todas = [_cobb500, _ross308];

  static String _normalizar(String s) =>
      s.trim().replaceAll(' ', '').toLowerCase();

  /// Curva da linhagem do lote (aceita "cobb500", "COBB 500"). `null` se não
  /// houver referência: a tela mostra "Sem curva de referência".
  static CurvaPadrao? daLinhagem(String? linhagem) {
    if (linhagem == null || linhagem.trim().isEmpty) return null;
    final n = _normalizar(linhagem);
    for (final c in todas) {
      if (_normalizar(c.linhagem) == n) return c;
    }
    return null;
  }
}

/// Idade do lote (dias) numa data: diferença de calendário desde o
/// alojamento (dia do alojamento = 0), como `model.DiasEntre` no servidor.
int? idadeNaData(String? dataAlojamento, DateTime data) {
  final aloj = DateTime.tryParse(dataAlojamento ?? '');
  if (aloj == null) return null;
  final a = DateTime.utc(aloj.year, aloj.month, aloj.day);
  final d = DateTime.utc(data.year, data.month, data.day);
  return d.difference(a).inDays;
}
