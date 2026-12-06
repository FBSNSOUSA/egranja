import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';

/// Diálogo com o link do convite: copiar, enviar pelo WhatsApp e aviso do
/// e-mail enviado.
Future<void> mostrarConviteDialog(
  BuildContext context, {
  required String produtorNome,
  required ConviteLink convite,
  String titulo = 'Convite pronto',
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ConviteDialog(produtorNome: produtorNome, convite: convite, titulo: titulo),
  );
}

class _ConviteDialog extends ConsumerWidget {
  const _ConviteDialog({required this.produtorNome, required this.convite, required this.titulo});

  final String produtorNome;
  final ConviteLink convite;
  final String titulo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final primeiroNome = produtorNome.split(' ').first;
    return AlertDialog(
      icon: Container(
        width: 56,
        height: 56,
        decoration: const BoxDecoration(color: GranjexCores.verdeBroto, shape: BoxShape.circle),
        child: const Icon(Icons.mark_email_read_outlined, color: GranjexCores.verdeCampo, size: 30),
      ),
      title: Text(titulo, textAlign: TextAlign.center),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Envie o link para $primeiroNome ativar a conta. Ao ativar, $primeiroNome passa a ser dono dos dados e você continua acompanhando a gestão.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: GranjexCores.cinzaTexto, height: 1.35),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              decoration: BoxDecoration(
                color: GranjexCores.papel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: GranjexCores.linha),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      convite.link,
                      key: const Key('convite_link'),
                      maxLines: 2,
                      style: const TextStyle(fontSize: 13, color: GranjexCores.tinta),
                    ),
                  ),
                  IconButton(
                    key: const Key('convite_copiar'),
                    tooltip: 'Copiar link',
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: convite.link));
                      if (context.mounted) mostrarMensagem(context, 'Link do convite copiado.');
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (convite.whatsappUrl.isNotEmpty)
              FilledButton.icon(
                key: const Key('convite_whatsapp'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1B7F45)),
                onPressed: () => ref.read(abrirLinkProvider)(convite.whatsappUrl),
                icon: const Icon(Icons.chat_outlined),
                label: const Text('Enviar pelo WhatsApp'),
              ),
            const SizedBox(height: 12),
            GxFaixa(
              tom: convite.emailEnviado ? GxTom.sucesso : GxTom.info,
              icone: convite.emailEnviado ? Icons.mark_email_read_outlined : Icons.info_outline,
              titulo: convite.emailEnviado ? 'E-mail enviado' : 'E-mail não enviado',
              texto: [
                convite.emailEnviado
                    ? 'O convite também foi para o e-mail do produtor.'
                    : 'Não conseguimos enviar o e-mail agora. Use o link ou o WhatsApp.',
                if (convite.expiraEm != null) 'O link vale até ${formatarData(convite.expiraEm)}.',
              ].join(' '),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Concluir')),
      ],
    );
  }
}
