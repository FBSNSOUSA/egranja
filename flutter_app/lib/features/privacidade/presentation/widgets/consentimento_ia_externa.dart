import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

/// Garante o consentimento para enviar dados do lote a provedores de IA
/// externos (LGPD, D60) antes de consultar a IA. Sem ele, o servidor responde
/// CONSENTIMENTO_NECESSARIO. [provedores] são os nomes vindos de
/// `/lotes/:id/ia/status`; vazio quer dizer que só há provedor interno e não é
/// preciso perguntar.
///
/// Devolve true se já havia consentimento, se não é preciso ou se o usuário
/// aceitou agora.
Future<bool> garantirConsentimentoIAExterna(
  BuildContext context,
  WidgetRef ref, {
  List<String> provedores = const [],
}) async {
  if (provedores.isEmpty) return true;
  final api = ref.read(privacidadeApiProvider);
  try {
    final st = await api.fetchStatus();
    final ja = st.consentimentos
        .any((c) => c.tipo == TipoConsentimento.iaExterna && c.concedido);
    if (ja) return true;
  } catch (_) {
    // sem status: pergunta mesmo assim
  }
  if (!context.mounted) return false;
  final nomes = provedores.join(', ');
  final aceito = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('dialog_consentimento_ia_externa'),
      title: const Text('Usar a IA com os dados do lote'),
      content: Text(
        'Para responder, o Granjex envia os números do lote (idade, aves, '
        'mortalidade, peso, ração e água) e a sua pergunta para o serviço de IA $nomes. '
        'Seu nome, e-mail e documentos não são enviados. '
        'Você pode retirar esta permissão quando quiser em Privacidade.',
      ),
      actions: [
        TextButton(
          key: const Key('btn_consentimento_ia_recusar'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Agora não'),
        ),
        FilledButton(
          key: const Key('btn_consentimento_ia_aceitar'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Permitir'),
        ),
      ],
    ),
  );
  if (aceito != true) return false;
  try {
    await api.definirConsentimento(TipoConsentimento.iaExterna, true);
    ref.invalidate(privacidadeStatusProvider);
    return true;
  } catch (_) {
    return false;
  }
}
