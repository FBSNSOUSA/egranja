/// Manual de uso (D143): o texto fica num Markdown embutido no app
/// (`assets/manual/manual_do_produtor.md`, cópia de
/// `docs/manual/MANUAL_DO_PRODUTOR.md`) e abre sem internet.
///
/// Só um pedaço pequeno do Markdown é usado, lido aqui sem dependência nova:
/// `#` título do manual, `##` seção, `###` subtítulo, `1.` passo, `-` item,
/// `>` dica e parágrafos; `**negrito**` dentro do texto.
library;

const kManualAsset = 'assets/manual/manual_do_produtor.md';

/// Tipo de um bloco do manual.
enum TipoBloco { subtitulo, passo, item, dica, paragrafo }

/// Um bloco de texto de uma seção.
class BlocoManual {
  const BlocoManual(this.tipo, this.texto, {this.numero});

  final TipoBloco tipo;
  final String texto;

  /// Número do passo (só em [TipoBloco.passo]).
  final int? numero;
}

/// Uma seção (`##`) do manual.
class SecaoManual {
  SecaoManual(this.titulo, this.blocos);

  final String titulo;
  final List<BlocoManual> blocos;

  /// Primeira frase de texto, para o resumo na lista de seções.
  String get resumo {
    for (final b in blocos) {
      if (b.tipo == TipoBloco.paragrafo) return b.texto.replaceAll('**', '');
    }
    return '';
  }
}

/// O manual lido.
class Manual {
  Manual(this.titulo, this.secoes);

  final String titulo;
  final List<SecaoManual> secoes;

  static final _passo = RegExp(r'^(\d+)\.\s+(.*)$');

  /// Lê o Markdown. Linhas seguidas de um parágrafo, passo ou item se juntam
  /// (quebra de linha comum do Markdown).
  factory Manual.ler(String md) {
    var titulo = '';
    final secoes = <SecaoManual>[];
    List<BlocoManual>? blocos;
    BlocoManual? aberto;

    void fecharBloco() {
      if (aberto != null) blocos?.add(aberto!);
      aberto = null;
    }

    for (final bruta in md.split('\n')) {
      final linha = bruta.trimRight();
      final t = linha.trim();
      if (t.isEmpty) {
        fecharBloco();
        continue;
      }
      if (t.startsWith('## ')) {
        fecharBloco();
        blocos = <BlocoManual>[];
        secoes.add(SecaoManual(t.substring(3).trim(), blocos));
        continue;
      }
      if (t.startsWith('# ')) {
        fecharBloco();
        titulo = t.substring(2).trim();
        continue;
      }
      if (blocos == null) continue; // texto antes da 1ª seção (introdução do arquivo)
      if (t.startsWith('### ')) {
        fecharBloco();
        blocos.add(BlocoManual(TipoBloco.subtitulo, t.substring(4).trim()));
        continue;
      }
      final m = _passo.firstMatch(t);
      if (m != null) {
        fecharBloco();
        aberto = BlocoManual(TipoBloco.passo, m.group(2)!, numero: int.parse(m.group(1)!));
        continue;
      }
      if (t.startsWith('- ') || t.startsWith('* ')) {
        fecharBloco();
        aberto = BlocoManual(TipoBloco.item, t.substring(2).trim());
        continue;
      }
      if (t.startsWith('>')) {
        final texto = t.substring(1).trim();
        if (aberto?.tipo == TipoBloco.dica) {
          aberto = BlocoManual(TipoBloco.dica, '${aberto!.texto} $texto');
        } else {
          fecharBloco();
          aberto = BlocoManual(TipoBloco.dica, texto);
        }
        continue;
      }
      // Continuação do bloco aberto ou novo parágrafo.
      if (aberto != null && aberto!.tipo != TipoBloco.dica) {
        aberto = BlocoManual(aberto!.tipo, '${aberto!.texto} $t', numero: aberto!.numero);
      } else {
        fecharBloco();
        aberto = BlocoManual(TipoBloco.paragrafo, t);
      }
    }
    fecharBloco();
    return Manual(titulo, secoes);
  }
}

/// Pedaço de texto com ou sem negrito.
typedef TrechoTexto = ({String texto, bool negrito});

/// Separa `**negrito**` do texto comum.
List<TrechoTexto> trechosComNegrito(String texto) {
  final partes = texto.split('**');
  return [
    for (var i = 0; i < partes.length; i++)
      if (partes[i].isNotEmpty) (texto: partes[i], negrito: i.isOdd),
  ];
}
