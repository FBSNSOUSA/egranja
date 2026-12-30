/// Regras puras do operacional (espelham o backend; os limiares são
/// provisórios e **a validar pelo veterinário**).
library;

/// Faixa-alvo padrão do cloro residual (ppm) quando o resumo do servidor
/// ainda não chegou (offline). A faixa por granja vem de
/// `GET /galpoes/:id/agua/resumo`.
const double kCloroMinPadraoPpm = 1.0;
const double kCloroMaxPadraoPpm = 3.0;

/// Margem do amarelo: 20% da largura da faixa, como no backend.
const double kMargemAmarelaCloro = 0.20;

/// `verde`, `amarelo` ou `vermelho` para o [ppm] contra a faixa.
String semaforoCloro(double ppm, {double min = kCloroMinPadraoPpm, double max = kCloroMaxPadraoPpm}) {
  if (ppm >= min && ppm <= max) return 'verde';
  final margem = (max - min) * kMargemAmarelaCloro;
  if (ppm >= min - margem && ppm <= max + margem) return 'amarelo';
  return 'vermelho';
}

/// Faixa padrão do pH da água (D120), **a validar pelo veterinário**; a faixa
/// por granja vem do resumo de água do galpão.
const double kPhMinPadrao = 6.0;
const double kPhMaxPadrao = 7.5;

/// Semáforo do pH: a mesma regra de margem do cloro (D120).
String semaforoPh(double ph, {double min = kPhMinPadrao, double max = kPhMaxPadrao}) =>
    semaforoCloro(ph, min: min, max: max);

/// Situação de um ponto de pragas: `em_dia`, `atrasado`, `inativo`.
String situacaoPonto({
  required bool ativo,
  required int periodicidadeDias,
  required DateTime? ultimaInspecao,
  required DateTime criadoEm,
  required DateTime hoje,
}) {
  if (!ativo) return 'inativo';
  final base = ultimaInspecao ?? criadoEm;
  final limite = DateTime(base.year, base.month, base.day).add(Duration(days: periodicidadeDias));
  final dia = DateTime(hoje.year, hoje.month, hoje.day);
  return dia.isAfter(limite) ? 'atrasado' : 'em_dia';
}

/// Aves entregues de um romaneio: carregadas menos mortas na chegada e condenadas.
int avesEntregues(int carregadas, int mortas, int condenadas) => carregadas - mortas - condenadas;

/// Valida a chave de acesso da NF-e: 44 dígitos e DV módulo 11.
bool chaveNfeValida(String chave) {
  final c = chave.replaceAll(RegExp(r'\D'), '');
  if (c.length != 44) return false;
  var soma = 0;
  var peso = 2;
  for (var i = 42; i >= 0; i--) {
    soma += int.parse(c[i]) * peso;
    peso = peso == 9 ? 2 : peso + 1;
  }
  final resto = soma % 11;
  final dv = (resto == 0 || resto == 1) ? 0 : 11 - resto;
  return dv == int.parse(c[43]);
}

/// Só os dígitos de uma chave digitada ou lida do código de barras.
String soDigitos(String s) => s.replaceAll(RegExp(r'\D'), '');
