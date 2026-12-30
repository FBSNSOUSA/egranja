// Pesagem programada da ficha (D115): planos leve e pesado e a sugestão da
// idade programada (mesma regra do servidor, service/plano_pesagem.go).

/// Idades programadas da ficha da integradora (perfil pesado a validar).
const kPlanosPesagem = <String, List<int>>{
  'leve': [7, 14, 21, 23, 25, 27, 28, 29],
  'pesado': [7, 14, 21, 28, 35, 42, 49, 56],
};

/// Abate previsto até esta idade → perfil leve.
const kIdadeAbateLeveMax = 35;

/// Perfil do lote: o informado (leve/pesado) ou, sem ele, derivado da data
/// prevista de abate (até 35 dias → leve; senão, ou sem data, pesado).
String perfilPesagemDoLote({String? informado, String? dataAlojamento, String? dataPrevistaAbate}) {
  if (informado == 'leve' || informado == 'pesado') return informado!;
  final a = DateTime.tryParse(dataAlojamento ?? '');
  final p = DateTime.tryParse(dataPrevistaAbate ?? '');
  if (a != null && p != null) {
    final idade = DateTime.utc(p.year, p.month, p.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
    if (idade > 0 && idade <= kIdadeAbateLeveMax) return 'leve';
  }
  return 'pesado';
}

/// Idade programada mais próxima de [idade], preferindo as ainda não pesadas
/// ([usadas]); no empate, a menor. `null` quando não há idade.
int? sugerirIdadeProgramada(String perfil, int? idade, {Set<int> usadas = const {}}) {
  if (idade == null) return null;
  final plano = kPlanosPesagem[perfil] ?? kPlanosPesagem['pesado']!;
  final livres = plano.where((i) => !usadas.contains(i)).toList();
  final base = livres.isEmpty ? plano : livres;
  int? melhor;
  for (final i in base) {
    if (melhor == null || (i - idade).abs() < (melhor - idade).abs()) melhor = i;
  }
  return melhor;
}
