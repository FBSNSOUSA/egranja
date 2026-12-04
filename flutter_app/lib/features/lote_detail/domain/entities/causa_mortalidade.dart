/// Causa de mortalidade da lista unica (D25).
///
/// PROVISORIO: espelha `model.CausasMortalidade` do backend (mesmos codigos).
/// Quando o endpoint de causas do P2-E existir, esta lista passa a vir da API
/// e fica so como fallback offline.
class CausaMortalidade {
  final String codigo;
  final String nome;

  /// true: registrada como eliminacao (refugo/descarte), que entra na
  /// mortalidade total e na viabilidade.
  final bool eliminacao;

  const CausaMortalidade(this.codigo, this.nome, {this.eliminacao = false});
}

/// Lista unica, na ordem de exibicao.
const List<CausaMortalidade> kCausasMortalidade = [
  CausaMortalidade('indefinida', 'Indefinida / natural'),
  CausaMortalidade('morte_subita', 'Morte súbita'),
  CausaMortalidade('ascite', 'Ascite'),
  CausaMortalidade('problemas_locomotores', 'Problemas locomotores'),
  CausaMortalidade('onfalite', 'Onfalite'),
  CausaMortalidade('infecciosa', 'Infecciosa'),
  CausaMortalidade('desidratacao', 'Desidratação'),
  CausaMortalidade('esmagamento', 'Esmagamento'),
  CausaMortalidade('refugo', 'Refugo / descarte (eliminação)', eliminacao: true),
  CausaMortalidade('outra', 'Outra'),
];

/// Nome de exibicao de um codigo (ou do proprio texto, para registros antigos).
String nomeDaCausa(String codigo) {
  for (final c in kCausasMortalidade) {
    if (c.codigo == codigo) return c.nome;
  }
  return codigo;
}
