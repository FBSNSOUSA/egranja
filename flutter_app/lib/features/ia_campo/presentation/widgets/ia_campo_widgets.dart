import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/privacidade/domain/privacidade_models.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

import '../../domain/ia_campo_models.dart';

/// Selo "estimado — Beta" que acompanha todo resultado.
class SeloBeta extends StatelessWidget {
  const SeloBeta({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Resultado $seloBeta, não substitui a balança nem o veterinário',
      child: Container(
        key: const Key('selo_beta'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: cs.tertiaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(seloBeta,
            style: TextStyle(color: cs.onTertiaryContainer, fontSize: 12, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// Formata o valor principal de um resultado.
String valorResultado(ResultadoIA r) {
  String n(double v, int casas) => v.toStringAsFixed(casas).replaceAll('.', ',');
  final v = r.valor;
  if (v == null) return '—';
  switch (r.tipo) {
    case TipoCaptura.peso:
      final faixa = (r.intervaloInf != null && r.intervaloSup != null)
          ? ' (entre ${n(r.intervaloInf!, 0)} e ${n(r.intervaloSup!, 0)} g)'
          : '';
      return '${n(v, 0)} g$faixa';
    case TipoCaptura.cama:
      return 'Escore ${n(v, 1)} de 4';
    default:
      return 'Índice respiratório ${n(v, 0)}/100';
  }
}

/// Garante o consentimento de áudio e imagem antes de gravar (LGPD, D60).
/// Devolve true se já havia ou se o usuário aceitou agora.
Future<bool> garantirConsentimentoAudioImagem(BuildContext context, WidgetRef ref) async {
  final api = ref.read(privacidadeApiProvider);
  try {
    final st = await api.fetchStatus();
    final ja = st.consentimentos.any((c) => c.tipo == TipoConsentimento.audioImagem && c.concedido);
    if (ja) return true;
  } catch (_) {
    // sem status: pergunta mesmo assim
  }
  if (!context.mounted) return false;
  final aceito = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('dialog_consentimento_audio_imagem'),
      title: const Text('Gravar áudio e imagem do galpão'),
      content: const Text(
        'Para analisar a cama, o peso e o som do galpão, o Granjex grava fotos e áudio. '
        'Vozes humanas são detectadas e descartadas; os áudios ficam guardados por até 1 ano. '
        'Você pode revogar quando quiser em Privacidade.',
      ),
      actions: [
        TextButton(
          key: const Key('btn_consentimento_recusar'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Agora não'),
        ),
        FilledButton(
          key: const Key('btn_consentimento_aceitar'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Aceito'),
        ),
      ],
    ),
  );
  if (aceito != true) return false;
  try {
    await api.definirConsentimento(TipoConsentimento.audioImagem, true);
    ref.invalidate(privacidadeStatusProvider);
    return true;
  } catch (_) {
    return false;
  }
}
