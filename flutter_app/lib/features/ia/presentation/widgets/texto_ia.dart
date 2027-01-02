import 'package:flutter/material.dart';

/// Texto de resposta da IA com o markdown simples que os modelos usam (D141):
/// títulos com `#` viram linha em negrito, listas com `-`, `*`, `•` ou
/// `1.`/`1)` viram itens, `**negrito**` e `*itálico*` são aplicados e linhas
/// em branco separam parágrafos. Nada de símbolos crus na tela do produtor.
class TextoIA extends StatelessWidget {
  const TextoIA(this.texto, {super.key, required this.cor, this.tamanho = 15});

  final String texto;
  final Color cor;
  final double tamanho;

  static final _titulo = RegExp(r'^\s{0,3}#{1,6}\s+(.*)$');
  static final _marcador = RegExp(r'^\s*(?:[-*•])\s+(.*)$');
  static final _numerado = RegExp(r'^\s*(\d{1,2})[.)]\s+(.*)$');
  static final _inline = RegExp(r'\*\*(.+?)\*\*|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])');

  /// Quebra o texto em spans com negrito e itálico (público para testes).
  static List<TextSpan> spans(String linha) {
    final out = <TextSpan>[];
    var fim = 0;
    for (final m in _inline.allMatches(linha)) {
      if (m.start > fim) out.add(TextSpan(text: linha.substring(fim, m.start)));
      if (m.group(1) != null) {
        out.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else {
        out.add(TextSpan(text: m.group(2), style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      fim = m.end;
    }
    if (fim < linha.length) out.add(TextSpan(text: linha.substring(fim)));
    if (out.isEmpty) out.add(TextSpan(text: linha));
    return out;
  }

  Widget _rico(String linha, {bool negrito = false}) => Text.rich(
        TextSpan(
          style: TextStyle(
            fontSize: tamanho,
            color: cor,
            height: 1.4,
            fontWeight: negrito ? FontWeight.w700 : null,
          ),
          children: spans(linha),
        ),
      );

  Widget _item(String prefixo, String conteudo) => Padding(
        padding: const EdgeInsets.only(left: 4, top: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 22,
              child: Text(prefixo, style: TextStyle(fontSize: tamanho, color: cor, height: 1.4)),
            ),
            Expanded(child: _rico(conteudo)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final filhos = <Widget>[];
    var espacoPendente = false;
    for (final bruta in texto.replaceAll('\r\n', '\n').split('\n')) {
      final linha = bruta.trimRight();
      if (linha.trim().isEmpty) {
        espacoPendente = filhos.isNotEmpty;
        continue;
      }
      if (espacoPendente) {
        filhos.add(const SizedBox(height: 8));
        espacoPendente = false;
      }
      final t = _titulo.firstMatch(linha);
      final b = _marcador.firstMatch(linha);
      final n = _numerado.firstMatch(linha);
      if (t != null) {
        filhos.add(_rico(t.group(1)!.replaceAll('**', ''), negrito: true));
      } else if (b != null) {
        filhos.add(_item('•', b.group(1)!));
      } else if (n != null) {
        filhos.add(_item('${n.group(1)}.', n.group(2)!));
      } else {
        filhos.add(_rico(linha.trim()));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: filhos);
  }
}
