import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';

import '../../domain/privacidade_models.dart';
import '../providers/privacidade_provider.dart';

/// Texto do aviso de privacidade, com as secoes e o contato do encarregado.
class AvisoPrivacidadeView extends StatelessWidget {
  const AvisoPrivacidadeView({super.key, required this.aviso});

  final AvisoPrivacidade aviso;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Versao ${aviso.versao}',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: AppColors.textSecondary)),
        const SizedBox(height: 12),
        for (final s in aviso.secoes) ...[
          Text(s.titulo,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(s.texto, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
        ],
        if (aviso.encarregadoEmail.isNotEmpty)
          Text('Encarregado: ${aviso.encarregadoEmail}',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// Abre o aviso de privacidade vigente num dialogo (funciona antes do login).
Future<void> mostrarAvisoPrivacidade(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _AvisoDialog(),
  );
}

class _AvisoDialog extends ConsumerWidget {
  const _AvisoDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aviso = ref.watch(avisoPrivacidadeProvider);
    return AlertDialog(
      title: const Text('Aviso de Privacidade'),
      content: SizedBox(
        width: 480,
        child: aviso.when(
          data: (a) => SingleChildScrollView(child: AvisoPrivacidadeView(aviso: a)),
          loading: () => const SizedBox(
            height: 80,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, _) => const Text(
              'Nao foi possivel carregar o aviso. Verifique sua conexao.'),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('aviso_fechar'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}
