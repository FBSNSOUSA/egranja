/// Leitura da foto de anotação (D101): o que a IA leu de uma anotação a mão
/// ou ficha impressa, já validado pelo servidor
/// (`POST /lotes/:id/foto-anotacao/propostas`). Nada disso está gravado: a
/// tela mostra os campos editáveis e só salva depois da confirmação.
library;

/// Tipos de documento (mapeiam para as entidades de sync).
abstract final class TipoDocumento {
  static const pesagem = 'pesagem';
  static const mortalidade = 'mortalidade';
  static const recebimento = 'recebimento_racao';
  static const desconhecido = 'desconhecido';

  static const todos = [pesagem, mortalidade, recebimento];

  static String rotulo(String tipo) => switch (tipo) {
        pesagem => 'Pesagem',
        mortalidade => 'Mortalidade',
        recebimento => 'Nota de ração',
        _ => 'Não identificado',
      };
}

List<String> _textos(dynamic v) => [for (final e in (v as List?) ?? const []) '$e'];

double _num(dynamic v) => v is num ? v.toDouble() : 0;

/// Grupo de aves pesadas juntas (quantidade e peso médio em gramas).
class GrupoLido {
  const GrupoLido({required this.quantidade, required this.pesoMedioG, this.confira = false});

  final int quantidade;
  final double pesoMedioG;
  final bool confira;

  factory GrupoLido.fromJson(Map<String, dynamic> j) => GrupoLido(
        quantidade: _num(j['quantidade']).round(),
        pesoMedioG: _num(j['peso_medio_g']),
        confira: j['confira'] == true,
      );
}

/// Folha de pesagem: pesos ave a ave (g) e/ou grupos.
class PesagemLida {
  const PesagemLida({
    required this.data,
    this.pesosG = const [],
    this.pesosConfira = const {},
    this.grupos = const [],
    this.confira = const {},
  });

  final String data;
  final List<double> pesosG;

  /// Índices de [pesosG] que a IA leu com dúvida ou fora da faixa.
  final Set<int> pesosConfira;
  final List<GrupoLido> grupos;
  final Set<String> confira;

  bool get temDados => pesosG.isNotEmpty || grupos.isNotEmpty;

  factory PesagemLida.fromJson(Map<String, dynamic>? j, String dataPadrao) {
    if (j == null) return PesagemLida(data: dataPadrao);
    return PesagemLida(
      data: '${j['data'] ?? dataPadrao}',
      pesosG: [for (final p in (j['pesos_g'] as List?) ?? const []) _num(p)],
      pesosConfira: {for (final i in (j['pesos_confira'] as List?) ?? const []) _num(i).toInt()},
      grupos: [for (final g in (j['grupos'] as List?) ?? const []) GrupoLido.fromJson((g as Map).cast<String, dynamic>())],
      confira: _textos(j['confira']).toSet(),
    );
  }
}

/// Uma linha de mortalidade (dia, quantidade e causa da lista única).
class MortalidadeLida {
  const MortalidadeLida({
    required this.data,
    required this.quantidade,
    this.causa = 'Indefinida',
    this.causaLida,
    this.confira = const {},
  });

  final String data;
  final int quantidade;
  final String causa;

  /// O que estava escrito quando a causa não bate com a lista.
  final String? causaLida;
  final Set<String> confira;

  factory MortalidadeLida.fromJson(Map<String, dynamic> j) => MortalidadeLida(
        data: '${j['data'] ?? ''}',
        quantidade: _num(j['quantidade']).round(),
        causa: '${j['causa'] ?? 'Indefinida'}',
        causaLida: (j['causa_lida'] as String?)?.trim().isEmpty ?? true ? null : j['causa_lida'] as String,
        confira: _textos(j['confira']).toSet(),
      );
}

/// Uma entrega de ração (nota fiscal, romaneio ou recibo).
class RecebimentoLido {
  const RecebimentoLido({
    required this.dataRecebimento,
    required this.quantidadeKg,
    this.tipoRacaoNome = '',
    this.fornecedor = '',
    this.loteRacao = '',
    this.numeroNota = '',
    this.confira = const {},
  });

  final String dataRecebimento;
  final double quantidadeKg;
  final String tipoRacaoNome;
  final String fornecedor;
  final String loteRacao;
  final String numeroNota;
  final Set<String> confira;

  factory RecebimentoLido.fromJson(Map<String, dynamic> j) => RecebimentoLido(
        dataRecebimento: '${j['data_recebimento'] ?? ''}',
        quantidadeKg: _num(j['quantidade_kg']),
        tipoRacaoNome: '${j['tipo_racao_nome'] ?? ''}',
        fornecedor: '${j['fornecedor'] ?? ''}',
        loteRacao: '${j['lote_racao'] ?? ''}',
        numeroNota: '${j['numero_nota'] ?? ''}',
        confira: _textos(j['confira']).toSet(),
      );
}

/// Resposta completa da leitura.
class LeituraFoto {
  const LeituraFoto({
    required this.tipo,
    required this.data,
    this.tipoConfira = false,
    this.legivel = false,
    this.textoLido = '',
    required this.pesagem,
    this.mortalidades = const [],
    this.recebimentos = const [],
    this.midiaId,
    this.aviso = '',
  });

  final String tipo;
  final bool tipoConfira;
  final bool legivel;
  final String textoLido;

  /// Data de referência (AAAA-MM-DD).
  final String data;
  final PesagemLida pesagem;
  final List<MortalidadeLida> mortalidades;
  final List<RecebimentoLido> recebimentos;

  /// Foto guardada como evidência pendente; confirmada ao salvar.
  final String? midiaId;
  final String aviso;

  bool get tipoConhecido => TipoDocumento.todos.contains(tipo);

  factory LeituraFoto.fromJson(Map<String, dynamic> j) {
    final data = '${j['data'] ?? ''}';
    return LeituraFoto(
      tipo: '${j['tipo'] ?? TipoDocumento.desconhecido}',
      tipoConfira: j['tipo_confira'] == true,
      legivel: j['legivel'] == true,
      textoLido: '${j['texto_lido'] ?? ''}',
      data: data,
      pesagem: PesagemLida.fromJson((j['pesagem'] as Map?)?.cast<String, dynamic>(), data),
      mortalidades: [
        for (final m in (j['mortalidades'] as List?) ?? const []) MortalidadeLida.fromJson((m as Map).cast<String, dynamic>())
      ],
      recebimentos: [
        for (final r in (j['recebimentos'] as List?) ?? const []) RecebimentoLido.fromJson((r as Map).cast<String, dynamic>())
      ],
      midiaId: (j['midia_id'] as String?)?.isEmpty ?? true ? null : j['midia_id'] as String,
      aviso: '${j['aviso'] ?? ''}',
    );
  }
}

/// Monta as amostras da pesagem no formato de `PesagensNotifier.criar`
/// (`{quantidade, peso_g}` com o peso TOTAL da amostra em gramas inteiros):
/// cada peso individual é uma amostra de 1 ave; cada grupo é quantidade ×
/// peso médio. Valores não positivos ficam de fora.
List<Map<String, dynamic>> amostrasDaPesagem(List<double> pesosG, List<(int, double)> grupos) => [
      for (final p in pesosG)
        if (p > 0) {'quantidade': 1, 'peso_g': p.round()},
      for (final g in grupos)
        if (g.$1 > 0 && g.$2 > 0) {'quantidade': g.$1, 'peso_g': (g.$1 * g.$2).round()},
    ];
