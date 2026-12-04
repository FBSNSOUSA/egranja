import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/preferencias_provider.dart';
import 'package:egranja_flutter/features/notifications/presentation/providers/push_provider.dart';

/// Preferências de notificação (D42): push neste aparelho (ntfy) e canais
/// por tipo. A central in-app recebe tudo, sempre.
class PreferenciasNotificacaoScreen extends ConsumerWidget {
  const PreferenciasNotificacaoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(preferenciasNotificacaoProvider);
    final push = ref.watch(pushAparelhoProvider);
    final theme = Theme.of(context);

    ref.listen(preferenciasNotificacaoProvider.select((s) => s.erro), (_, erro) {
      if (erro != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(erro)));
      }
    });

    if (st.carregando && st.preferencias.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Push neste aparelho', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
          st.pushDisponivel
              ? 'Alertas chegam por push mesmo com o app em segundo plano${kIsWeb ? ' (navegador aberto)' : ''}.'
              : 'Push não está configurado neste servidor. As notificações continuam na central do app.',
          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
        Semantics(
          label: 'Ativar push neste aparelho',
          toggled: push.ativo,
          child: SwitchListTile(
            key: const Key('push_aparelho_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Receber push'),
            value: push.ativo,
            onChanged: (!st.pushDisponivel || push.carregando)
                ? null
                : (v) => v
                    ? ref.read(pushAparelhoProvider.notifier).ativar()
                    : ref.read(pushAparelhoProvider.notifier).desativar(),
          ),
        ),
        if (push.erro != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(push.erro!, style: const TextStyle(color: AppColors.danger)),
          ),
        if (push.assinatura != null && !kIsWeb) _CredenciaisNtfy(push: push),
        const Divider(height: 32),
        Text('O que avisar e por onde', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Row(
          children: const [
            Expanded(child: SizedBox()),
            SizedBox(width: 64, child: Center(child: Text('Push'))),
            SizedBox(width: 64, child: Center(child: Text('E-mail'))),
          ],
        ),
        for (final p in st.preferencias)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(child: Text(p.rotulo, style: theme.textTheme.bodyMedium)),
                SizedBox(
                  width: 64,
                  child: Semantics(
                    label: 'Push: ${p.rotulo}',
                    child: Switch(
                      key: Key('pref_push_${p.tipo}'),
                      value: p.push,
                      onChanged: st.pushDisponivel
                          ? (v) => ref.read(preferenciasNotificacaoProvider.notifier).alterar(p.tipo, push: v)
                          : null,
                    ),
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: Semantics(
                    label: 'E-mail: ${p.rotulo}',
                    child: Switch(
                      key: Key('pref_email_${p.tipo}'),
                      value: p.email,
                      onChanged: st.emailDisponivel
                          ? (v) => ref.read(preferenciasNotificacaoProvider.notifier).alterar(p.tipo, email: v)
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (!st.emailDisponivel)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('E-mail não está configurado neste servidor.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSecondary)),
          ),
      ],
    );
  }
}

/// Com o app fechado, o Android recebe pelo app ntfy (sem FCM, D42): mostra
/// servidor, tópico e token para assinar lá.
class _CredenciaisNtfy extends StatelessWidget {
  const _CredenciaisNtfy({required this.push});
  final PushAparelhoState push;

  @override
  Widget build(BuildContext context) {
    final a = push.assinatura!;
    Widget linha(String rotulo, String valor) => ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(rotulo),
          subtitle: SelectableText(valor),
          trailing: IconButton(
            tooltip: 'Copiar $rotulo',
            icon: const Icon(Icons.copy),
            onPressed: () => Clipboard.setData(ClipboardData(text: valor)),
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Para receber com o app fechado, instale o app ntfy e assine este tópico com o token:'),
            linha('Servidor', a.servidorUrl),
            linha('Tópico', a.topico),
            linha('Token', a.token),
          ],
        ),
      ),
    );
  }
}
