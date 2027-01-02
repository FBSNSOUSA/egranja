import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/whatsapp_utils.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';
import 'package:egranja_flutter/features/ajuda/presentation/tour_screen.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/config/presentation/providers/whatsapp_config_provider.dart';

/// Ajuda (D143): rever o tour, manual de uso, primeiros passos e como falar
/// com o técnico ou o suporte. Aberta pelo menu ☰ e pelas Configurações,
/// para todos os perfis.
class AjudaScreen extends ConsumerWidget {
  const AjudaScreen({super.key});

  static const _mensagemWhatsApp = 'Olá! Preciso de ajuda com o Granjex.';

  Future<void> _reverTour(BuildContext context, WidgetRef ref) async {
    await ref.read(primeiroUsoStoreProvider).reiniciar();
    if (context.mounted) await abrirTour(context);
  }

  Future<void> _whatsApp(BuildContext context, String telefone) async {
    final ok = await WhatsAppUtils.compartilhar(phone: telefone, message: _mensagemWhatsApp);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o WhatsApp neste aparelho.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tipo = ref.watch(authNotifierProvider.select((s) => s.user?.tipo));
    final telefone = ref.watch(whatsappConfigProvider.select((s) => s.phone));
    final produtor = tipo != 'tecnico' && tipo != 'admin';

    return Scaffold(
      key: const Key('ajuda'),
      appBar: AppBar(title: const Text('Ajuda')),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: GranjexEspaco.larguraFormulario),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                GranjexEspaco.lg,
                GranjexEspaco.lg,
                GranjexEspaco.lg,
                GranjexEspaco.xl,
              ),
              children: [
                _ItemAjuda(
                  key: const Key('ajuda_tour'),
                  icone: Icons.slideshow_outlined,
                  titulo: 'Rever o tour',
                  texto: 'Os cartões de boas-vindas e as dicas dos formulários aparecem de novo.',
                  onTap: () => _reverTour(context, ref),
                ),
                _ItemAjuda(
                  key: const Key('ajuda_manual'),
                  icone: Icons.menu_book_outlined,
                  titulo: 'Manual de uso',
                  texto: 'Passo a passo de cada tela. Abre mesmo sem internet.',
                  onTap: () => context.pushNamed(RouteNames.manual),
                ),
                if (produtor)
                  _ItemAjuda(
                    key: const Key('ajuda_primeiros_passos'),
                    icone: Icons.flag_outlined,
                    titulo: 'Primeiros passos',
                    texto: 'Cadastrar a granja, o galpão e o primeiro lote.',
                    onTap: () => context.pushNamed(RouteNames.primeirosPassos),
                  ),
                const SizedBox(height: GranjexEspaco.md),
                Text('Falar com alguém', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: GranjexEspaco.sm),
                if (telefone.isNotEmpty)
                  _ItemAjuda(
                    key: const Key('ajuda_whatsapp'),
                    icone: Icons.chat_outlined,
                    titulo: 'Falar com o técnico no WhatsApp',
                    texto: 'Abre o WhatsApp com uma mensagem pronta.',
                    onTap: () => _whatsApp(context, telefone),
                  )
                else
                  _ItemAjuda(
                    key: const Key('ajuda_whatsapp_cadastrar'),
                    icone: Icons.chat_outlined,
                    titulo: 'WhatsApp do técnico',
                    texto: 'Cadastre o número em Configurações, no campo WhatsApp Integrador.',
                    onTap: () => context.goNamed(RouteNames.configuracoes),
                  ),
                _ItemAjuda(
                  key: const Key('ajuda_mensagens'),
                  icone: Icons.forum_outlined,
                  titulo: 'Mensagens no app',
                  texto: 'Converse com o técnico aqui mesmo.',
                  onTap: () => context.goNamed(RouteNames.chatList),
                ),
                _ItemAjuda(
                  key: const Key('ajuda_suporte'),
                  icone: Icons.headset_mic_outlined,
                  titulo: 'Escrever para o suporte',
                  texto: 'suporte@granjex.com.br',
                  onTap: () => launchUrl(Uri.parse('mailto:suporte@granjex.com.br')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemAjuda extends StatelessWidget {
  const _ItemAjuda({super.key, required this.icone, required this.titulo, required this.texto, required this.onTap});

  final IconData icone;
  final String titulo;
  final String texto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
      child: Material(
        color: GranjexCores.branco,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          side: const BorderSide(color: GranjexCores.linha),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.all(GranjexEspaco.md),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(color: GranjexCores.verdeBroto, shape: BoxShape.circle),
                    child: Icon(icone, color: GranjexCores.verdeCampo),
                  ),
                  const SizedBox(width: GranjexEspaco.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(titulo, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(texto, style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.cinzaTexto)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: GranjexCores.cinzaTexto),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
