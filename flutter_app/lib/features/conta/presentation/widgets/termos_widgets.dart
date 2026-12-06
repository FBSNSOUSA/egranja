import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/privacidade/presentation/widgets/aviso_privacidade_view.dart';

import '../providers/conta_providers.dart';

/// Abre o termo de uso vigente (público, funciona antes do login).
Future<void> mostrarTermoUso(BuildContext context) {
  return showDialog<void>(context: context, builder: (_) => const _TermoDialog());
}

class _TermoDialog extends ConsumerWidget {
  const _TermoDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final termo = ref.watch(termoUsoProvider);
    return AlertDialog(
      title: Text(termo.valueOrNull?.titulo.isNotEmpty == true ? termo.value!.titulo : 'Termo de Uso'),
      content: SizedBox(
        width: 520,
        child: termo.when(
          loading: () => const SizedBox(height: 80, child: Center(child: CircularProgressIndicator())),
          error: (_, _) => const Text('Não foi possível carregar o termo de uso. Verifique sua conexão.'),
          data: (t) => SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Versão ${t.versao}', style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 12)),
                const SizedBox(height: 12),
                for (final s in t.secoes) ...[
                  Text(s.titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(s.texto),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('termo_fechar'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}

/// Caixa de aceite "Li e aceito o Termo de Uso e o Aviso de Privacidade",
/// com os dois textos abríveis.
class AceiteTermos extends StatelessWidget {
  const AceiteTermos({super.key, required this.value, required this.onChanged, this.erro, this.enabled = true});

  final bool value;
  final ValueChanged<bool> onChanged;
  final String? erro;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final link = TextStyle(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
      decoration: TextDecoration.underline,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: GranjexCores.papel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: erro != null ? GranjexCores.erro : GranjexCores.linha),
          ),
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                label: 'Li e aceito o Termo de Uso e o Aviso de Privacidade',
                child: Checkbox(
                  key: const Key('aceite_termos'),
                  value: value,
                  onChanged: enabled ? (v) => onChanged(v ?? false) : null,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                  child: Text.rich(
                    TextSpan(
                      style: const TextStyle(color: GranjexCores.tinta, height: 1.4),
                      children: [
                        const TextSpan(text: 'Li e aceito o '),
                        TextSpan(
                          text: 'Termo de Uso',
                          style: link,
                          recognizer: TapGestureRecognizer()..onTap = () => mostrarTermoUso(context),
                        ),
                        const TextSpan(text: ' e o '),
                        TextSpan(
                          text: 'Aviso de Privacidade',
                          style: link,
                          recognizer: TapGestureRecognizer()..onTap = () => mostrarAvisoPrivacidade(context),
                        ),
                        const TextSpan(text: ' do Granjex. O aceite fica registrado com data e versão.'),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              key: const Key('ler_termo'),
              onPressed: () => mostrarTermoUso(context),
              child: const Text('Ler o termo de uso'),
            ),
            TextButton(
              key: const Key('register_ler_aviso'),
              onPressed: () => mostrarAvisoPrivacidade(context),
              child: const Text('Ler o aviso de privacidade'),
            ),
          ],
        ),
        if (erro != null)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 4),
            child: Text(erro!, key: const Key('register_erro_aceite'), style: const TextStyle(color: GranjexCores.erro)),
          ),
      ],
    );
  }
}
