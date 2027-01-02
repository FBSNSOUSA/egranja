import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/area_segura.dart';
import 'lote_contexto_header.dart';

/// Esqueleto dos formulários de registro diário (mortalidade, ração, água,
/// recebimento, finalização): faixa do lote (uma linha) no topo, coluna
/// única centralizada (até 640 px no desktop) e o botão de salvar FIXO no
/// rodapé, sempre visível e acima da barra de navegação do Android (também
/// com o teclado aberto).
class RegistroFormLayout extends StatelessWidget {
  const RegistroFormLayout({
    super.key,
    required this.formKey,
    required this.loteId,
    required this.data,
    required this.campos,
    required this.botao,
    this.cabecalhoCompleto = false,
  });

  final GlobalKey<FormState> formKey;
  final String loteId;

  /// Data do registro (a idade do lote no cabeçalho é a desta data).
  final DateTime data;
  final List<Widget> campos;
  final Widget botao;

  /// Cartão completo do lote (linhagem, alojamento) em vez da faixa curta.
  final bool cabecalhoCompleto;

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final lateral = math.max(
                  GranjexEspaco.lg, (c.maxWidth - GranjexEspaco.larguraFormulario) / 2);
              return ListView(
                key: const Key('registro_form_lista'),
                padding: EdgeInsets.fromLTRB(
                    lateral, GranjexEspaco.md, lateral, GranjexEspaco.xl),
                children: [
                  LoteContextoHeader(
                    loteId: loteId,
                    data: data,
                    mostrarPadrao: false,
                    compacto: !cabecalhoCompleto,
                  ),
                  const SizedBox(height: GranjexEspaco.lg),
                  ...campos,
                ],
              );
            }),
          ),
          RodapeFixo(child: botao),
        ],
      ),
    );
  }
}

/// Seção recolhível dos formulários ("Mais detalhes", "Data e opções"):
/// o que o produtor usa todo dia fica à vista; o resto, a um toque. O
/// [resumo] diz o que está valendo sem precisar abrir.
class SecaoRecolhivel extends StatelessWidget {
  const SecaoRecolhivel({
    super.key,
    required this.chave,
    required this.titulo,
    required this.aberta,
    required this.onAlternar,
    required this.filhos,
    this.resumo,
  });

  /// Prefixo das chaves: `<chave>` no botão de abrir/fechar.
  final String chave;
  final String titulo;
  final String? resumo;
  final bool aberta;
  final VoidCallback onAlternar;
  final List<Widget> filhos;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: aberta,
          child: Material(
            color: GranjexCores.branco,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
              side: const BorderSide(color: GranjexCores.linha),
            ),
            child: InkWell(
              key: Key(chave),
              borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
              onTap: onAlternar,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md, vertical: GranjexEspaco.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(titulo, style: theme.textTheme.titleSmall?.copyWith(color: GranjexCores.verdeMata)),
                            if (resumo != null && resumo!.isNotEmpty)
                              Text(resumo!, style: theme.textTheme.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      const SizedBox(width: GranjexEspaco.sm),
                      Icon(aberta ? Icons.expand_less : Icons.expand_more, color: GranjexCores.verdeCampo),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (aberta) ...[const SizedBox(height: GranjexEspaco.lg), ...filhos],
      ],
    );
  }
}

/// Espaço padrão entre campos do formulário.
const kEspacoCampos = SizedBox(height: GranjexEspaco.lg);

/// Botão principal de salvar dos registros (56 dp, largura total).
class BotaoSalvarRegistro extends StatelessWidget {
  const BotaoSalvarRegistro({
    super.key,
    required this.rotulo,
    required this.salvando,
    required this.onPressed,
    this.rotuloSalvando = 'Salvando…',
    this.icone = Icons.check,
  });

  final String rotulo;
  final String rotuloSalvando;
  final bool salvando;
  final VoidCallback? onPressed;
  final IconData icone;

  @override
  Widget build(BuildContext context) {
    // Altura mínima (não fixa): com fonte grande o rótulo quebra em duas
    // linhas em vez de ser cortado.
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: double.infinity, minHeight: 56),
      child: FilledButton.icon(
        onPressed: salvando ? null : onPressed,
        icon: salvando
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: GranjexCores.branco),
              )
            : Icon(icone),
        label: Text(salvando ? rotuloSalvando : rotulo, textAlign: TextAlign.center),
      ),
    );
  }
}

/// Aviso com estado (ícone + texto; nunca só a cor).
class AvisoRegistro extends StatelessWidget {
  const AvisoRegistro({
    super.key,
    required this.estado,
    required this.texto,
  });

  final GranjexEstado estado;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(GranjexEspaco.md),
      decoration: BoxDecoration(
        color: estado.fundo,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(estado.icone, color: estado.cor),
          const SizedBox(width: GranjexEspaco.md),
          Expanded(
            child: Text(texto,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: GranjexCores.tinta)),
          ),
        ],
      ),
    );
  }
}

/// SnackBars padronizados dos registros.
void mostrarSucessoRegistro(BuildContext context, String mensagem) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          const Icon(Icons.check_circle, color: GranjexCores.branco, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(mensagem)),
        ],
      ),
      backgroundColor: GranjexCores.verdeCampo,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ),
  );
}

void mostrarErroRegistro(BuildContext context, String mensagem,
    {VoidCallback? tentarDeNovo}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Row(
        children: [
          const Icon(Icons.error_outline, color: GranjexCores.branco, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(mensagem)),
        ],
      ),
      backgroundColor: GranjexCores.erro,
      behavior: SnackBarBehavior.floating,
      action: tentarDeNovo == null
          ? null
          : SnackBarAction(
              label: 'Tentar de novo',
              textColor: GranjexCores.branco,
              onPressed: tentarDeNovo,
            ),
    ),
  );
}

/// "2026-12-06" para a API.
String dataIso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "06/12/2026" para a tela e mensagens.
String dataBr(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
