/// Entidade de dominio que representa um item do checklist diario.
///
/// Cada item corresponde a uma tarefa de manejo que deve ser verificada
/// pelo produtor ou tecnico durante a vistoria do galpao.
///
/// No backend, checklist items sao objetos JSON simples armazenados
/// dentro do campo `itens` (JSONB) do checklist principal.
///
/// A foto e guardada pelo [midiaId] (midia contexto `checklist` do lote): a
/// URL pre-assinada expira em 15 min e e pedida na hora de exibir
/// (`MidiaImage`). [fotoUrl] e so a previa da foto recem-enviada, nunca vai
/// ao servidor nem a fila.
class ChecklistItem {
  final String descricao;
  final bool completado;
  final String? observacao;
  final String? midiaId;
  final String? fotoUrl;

  const ChecklistItem({
    required this.descricao,
    required this.completado,
    this.observacao,
    this.midiaId,
    this.fotoUrl,
  });

  bool get temFoto => (midiaId != null && midiaId!.isNotEmpty) || (fotoUrl != null && fotoUrl!.isNotEmpty);

  /// Cria uma copia com campos alterados.
  ChecklistItem copyWith({
    String? descricao,
    bool? completado,
    String? observacao,
    String? midiaId,
    String? fotoUrl,
    bool clearObservacao = false,
    bool clearFoto = false,
  }) {
    return ChecklistItem(
      descricao: descricao ?? this.descricao,
      completado: completado ?? this.completado,
      observacao: clearObservacao ? null : (observacao ?? this.observacao),
      midiaId: clearFoto ? null : (midiaId ?? this.midiaId),
      fotoUrl: clearFoto ? null : (fotoUrl ?? this.fotoUrl),
    );
  }

  /// Cria a partir de JSON do backend.
  factory ChecklistItem.fromJson(Map<String, dynamic> json) {
    return ChecklistItem(
      descricao: json['descricao'] as String? ?? '',
      completado: json['completado'] as bool? ?? false,
      observacao: json['observacao'] as String?,
      midiaId: json['midia_id'] as String?,
    );
  }

  /// Converte para JSON do backend (sem a previa [fotoUrl]).
  Map<String, dynamic> toJson() {
    return {
      'descricao': descricao,
      'completado': completado,
      if (observacao != null && observacao!.isNotEmpty)
        'observacao': observacao,
      if (midiaId != null && midiaId!.isNotEmpty) 'midia_id': midiaId,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChecklistItem &&
          runtimeType == other.runtimeType &&
          descricao == other.descricao &&
          completado == other.completado &&
          observacao == other.observacao &&
          midiaId == other.midiaId;

  @override
  int get hashCode => Object.hash(descricao, completado, observacao, midiaId);

  @override
  String toString() =>
      'ChecklistItem(descricao: $descricao, completado: $completado, '
      'observacao: $observacao, midiaId: $midiaId)';
}
