import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'lote_contexto_header.dart';

/// Esqueleto dos formulários de registro diário (mortalidade, ração, água,
/// recebimento, finalização): cabeçalho do lote no topo, coluna única
/// centralizada (até 640 px no desktop) e o botão de salvar no fim.
class RegistroFormLayout extends StatelessWidget {
  const RegistroFormLayout({
    super.key,
    required this.formKey,
    required this.loteId,
    required this.data,
    required this.campos,
    required this.botao,
  });

  final GlobalKey<FormState> formKey;
  final String loteId;

  /// Data do registro (a idade do lote no cabeçalho é a desta data).
  final DateTime data;
  final List<Widget> campos;
  final Widget botao;

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: LayoutBuilder(builder: (context, c) {
        final lateral = math.max(
            GranjexEspaco.lg, (c.maxWidth - GranjexEspaco.larguraFormulario) / 2);
        return ListView(
          padding: EdgeInsets.fromLTRB(
              lateral, GranjexEspaco.lg, lateral, GranjexEspaco.xxl),
          children: [
            LoteContextoHeader(loteId: loteId, data: data, mostrarPadrao: false),
            const SizedBox(height: GranjexEspaco.xl),
            ...campos,
            const SizedBox(height: GranjexEspaco.xl),
            botao,
          ],
        );
      }),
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
    return SizedBox(
      width: double.infinity,
      height: 56,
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
        label: Text(salvando ? rotuloSalvando : rotulo),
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
