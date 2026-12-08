import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/operacional_providers.dart';
import 'op_widgets.dart';

/// Antes de alojar um lote, confere o vazio sanitário do galpão (I1).
///
/// Devolve:
/// - `null` quando pode alojar, ou quando não deu para consultar (sem rede):
///   nesse caso o servidor decide no envio;
/// - a justificativa (texto com 10 caracteres ou mais) quando o vazio ainda
///   não terminou e o usuário escolheu alojar mesmo assim;
/// - `false` quando o usuário desistiu.
Future<Object?> pedirJustificativaDeVazio(BuildContext context, WidgetRef ref, String galpaoId) async {
  Map<String, dynamic> ciclo;
  try {
    ciclo = await ref.read(operacionalApiProvider).ciclo(galpaoId).timeout(const Duration(seconds: 4));
  } catch (_) {
    return null;
  }
  // Com lote alojado o servidor recusa o segundo lote; o vazio não se aplica.
  if (ciclo['estado'] == 'alojado' || ciclo['pode_alojar'] != false || !context.mounted) return null;
  return showDialog<Object?>(
    context: context,
    builder: (_) => _VazioDialog(motivo: '${ciclo['motivo'] ?? 'Vazio sanitário em andamento.'}'),
  ).then((v) => v ?? false);
}

class _VazioDialog extends StatefulWidget {
  const _VazioDialog({required this.motivo});

  final String motivo;

  @override
  State<_VazioDialog> createState() => _VazioDialogState();
}

class _VazioDialogState extends State<_VazioDialog> {
  final _c = TextEditingController();
  String? _erro;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Galpão em vazio sanitário'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.motivo, key: const Key('vazio_motivo')),
          const SizedBox(height: 8),
          const AvisoVeterinario(texto: 'Prazo mínimo a validar pelo veterinário.'),
          const SizedBox(height: 12),
          TextField(
            key: const Key('vazio_justificativa'),
            controller: _c,
            maxLines: 3,
            decoration: InputDecoration(labelText: 'Justificativa para alojar assim mesmo', errorText: _erro),
          ),
        ]),
      ),
      actions: [
        TextButton(key: const Key('vazio_cancelar'), onPressed: () => Navigator.pop(context, false), child: const Text('Aguardar')),
        FilledButton(
          key: const Key('vazio_alojar_mesmo_assim'),
          onPressed: () {
            if (_c.text.trim().length < 10) return setState(() => _erro = 'Escreva ao menos 10 caracteres');
            Navigator.pop(context, _c.text.trim());
          },
          child: const Text('Alojar mesmo assim'),
        ),
      ],
    );
  }
}
