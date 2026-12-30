/// Payload para criacao/edicao de granja.
///
/// Espelha o [CreateGranjaRequest] do backend Go (POST e PATCH /granjas).
class GranjaFormPayload {
  final String nome;
  final String? endereco;
  final String? cidade;
  final String? estado;
  final double? latitude;
  final double? longitude;

  /// Contato e identificação na integradora (D102).
  final String? telefone;
  final String? integradoraNome;
  final String? codigoParceiro;
  final String? codigoEstabelecimentoOesa;

  const GranjaFormPayload({
    required this.nome,
    this.endereco,
    this.cidade,
    this.estado,
    this.latitude,
    this.longitude,
    this.telefone,
    this.integradoraNome,
    this.codigoParceiro,
    this.codigoEstabelecimentoOesa,
  });

  Map<String, dynamic> toJson() {
    String? t(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    return {
      'nome': nome,
      'endereco': ?t(endereco),
      'cidade': ?t(cidade),
      'estado': ?t(estado),
      'latitude': ?latitude,
      'longitude': ?longitude,
      'telefone': ?t(telefone),
      'integradora_nome': ?t(integradoraNome),
      'codigo_parceiro': ?t(codigoParceiro),
      'codigo_estabelecimento_oesa': ?t(codigoEstabelecimentoOesa),
    };
  }
}
