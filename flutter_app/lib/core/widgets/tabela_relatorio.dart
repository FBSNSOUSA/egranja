import 'package:flutter/material.dart';

/// Tabela dos relatórios: ocupa toda a largura do cartão no desktop (sem
/// bloco em branco ao lado) e, quando não cabe no celular, rola de lado com a
/// barra de rolagem visível, para o usuário saber que há mais colunas.
class TabelaRelatorio extends StatefulWidget {
  const TabelaRelatorio({super.key, required this.tabela});

  final DataTable tabela;

  @override
  State<TabelaRelatorio> createState() => _TabelaRelatorioState();
}

class _TabelaRelatorioState extends State<TabelaRelatorio> {
  final _rolagem = ScrollController();

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) => Scrollbar(
          controller: _rolagem,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _rolagem,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 10),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: c.maxWidth),
              child: widget.tabela,
            ),
          ),
        ),
      ),
    );
  }
}
