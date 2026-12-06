import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:go_router/go_router.dart';

import '../../domain/conta_models.dart';
import 'cobranca_ui.dart';

/// Selo de status da fatura (paga, em aberto, vencida...).
GxSelo seloFatura(Fatura f) {
  switch (f.status) {
    case 'paga':
      return const GxSelo('Paga', tom: GxTom.sucesso);
    case 'cancelada':
      return const GxSelo('Cancelada', tom: GxTom.neutro, icone: Icons.remove_circle_outline);
    case 'estornada':
      return const GxSelo('Estornada', tom: GxTom.info, icone: Icons.undo);
    default:
      return f.vencida
          ? const GxSelo('Vencida', tom: GxTom.erro, icone: Icons.error_outline)
          : const GxSelo('Em aberto', tom: GxTom.aviso, icone: Icons.schedule);
  }
}

String rotuloForma(String forma) {
  switch (forma) {
    case 'pix':
      return 'PIX';
    case 'boleto':
      return 'Boleto';
    case 'cartao':
      return 'Cartão de crédito';
    default:
      return 'A escolher';
  }
}

/// Título da fatura: "Fatura de dezembro de 2026".
String tituloFatura(Fatura f) {
  final ref = f.competencia ?? f.periodoInicio ?? f.vencimento;
  if (ref == null) return f.descricao.isNotEmpty ? f.descricao : 'Fatura';
  final mes = formatarMesAno(ref);
  return 'Fatura de $mes';
}

/// Linha de fatura em listas.
class FaturaTile extends StatelessWidget {
  const FaturaTile({super.key, required this.fatura, this.mostrarPagador = false});

  final Fatura fatura;
  final bool mostrarPagador;

  @override
  Widget build(BuildContext context) {
    final f = fatura;
    final detalhe = f.status == 'paga'
        ? 'Paga em ${formatarData(f.pagaEm)}'
        : '${f.vencida ? 'Venceu' : 'Vence'} em ${formatarData(f.vencimento)}';
    return InkWell(
      key: Key('fatura_${f.id}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => context.push('/conta/faturas/${f.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: LayoutBuilder(builder: (context, c) {
          final valor = Text(formatarCentavos(f.valorCentavos),
              style: const TextStyle(fontWeight: FontWeight.w700, color: GranjexCores.tinta, fontSize: 15));
          final textos = [
            Text(tituloFatura(f),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, color: GranjexCores.tinta, fontSize: 15)),
            const SizedBox(height: 2),
            Text(
              mostrarPagador && f.pagadorNome.isNotEmpty ? '$detalhe · ${f.pagadorNome}' : detalhe,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13),
            ),
          ];
          // Celular: valor e status descem para baixo do título (nada cortado).
          if (c.maxWidth < 420) {
            return Row(
              children: [
                _iconeFatura(f),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ...textos,
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [valor, seloFatura(f)],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: GranjexCores.cinzaBorda),
              ],
            );
          }
          return Row(
          children: [
            _iconeFatura(f),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: textos)),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [valor, const SizedBox(height: 4), seloFatura(f)],
            ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right, color: GranjexCores.cinzaBorda),
          ],
          );
        }),
      ),
    );
  }

  Widget _iconeFatura(Fatura f) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: f.status == 'paga' ? GranjexCores.verdeBroto : GranjexCores.papel,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.receipt_long_outlined,
            color: f.status == 'paga' ? GranjexCores.verdeCampo : GranjexCores.cinzaTexto, size: 22),
      );
}

/// Lista de faturas num cartão, com estado vazio.
class ListaFaturas extends StatelessWidget {
  const ListaFaturas({super.key, required this.faturas, this.mostrarPagador = false, this.titulo = 'Faturas'});

  final List<Fatura> faturas;
  final bool mostrarPagador;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    return GxSecao(
      titulo: titulo,
      subtitulo: faturas.isEmpty ? null : 'Toque numa fatura para ver o PIX, o boleto ou baixar o PDF.',
      child: faturas.isEmpty
          ? const GxVazio(
              icone: Icons.receipt_long_outlined,
              titulo: 'Nenhuma fatura ainda',
              texto: 'As faturas aparecem aqui assim que a assinatura gerar a primeira cobrança.',
            )
          : Column(
              children: [
                for (var i = 0; i < faturas.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: GranjexCores.linha),
                  FaturaTile(fatura: faturas[i], mostrarPagador: mostrarPagador),
                ],
              ],
            ),
    );
  }
}
