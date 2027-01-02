import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/sync/pendencias_sheet.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:intl/intl.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/config/presentation/providers/whatsapp_config_provider.dart';

/// Tela de Configuracoes do eGranja.
///
/// Exibe 4 secoes:
/// 1. Perfil - dados do usuario
/// 2. Notificacoes - toggles para cada tipo de alerta
/// 3. Dados - operacoes pendentes e botao de sincronizacao
/// 4. Sobre - versao, suporte, termos
class ConfiguracoesScreen extends ConsumerStatefulWidget {
  const ConfiguracoesScreen({super.key});

  @override
  ConsumerState<ConfiguracoesScreen> createState() =>
      _ConfiguracoesScreenState();
}

class _ConfiguracoesScreenState extends ConsumerState<ConfiguracoesScreen> {
  bool _isSyncing = false;

  // WhatsApp
  final _whatsappController = TextEditingController();
  bool _whatsappInitialized = false;

  @override
  void dispose() {
    _whatsappController.dispose();
    super.dispose();
  }

  Future<void> _forcarSincronizacao() async {
    setState(() => _isSyncing = true);

    try {
      // Resultado real do ciclo: nada de "sucesso" sem envio. [UX-002]
      final result = await ref.read(syncProvider.notifier).triggerSync();
      final sync = ref.read(syncProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mensagemResultadoSync(result, sync)),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível sincronizar os dados. '
              'Verifique sua conexão.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
  }

  Widget _buildWhatsAppSection(BuildContext context) {
    final whatsappState = ref.watch(whatsappConfigProvider);

    // Inicializar o controller com o valor armazenado (apenas uma vez)
    if (!_whatsappInitialized && whatsappState.phone.isNotEmpty) {
      _whatsappController.text = whatsappState.phone;
      _whatsappInitialized = true;
    }

    return _SecaoCard(
      icon: Icons.chat,
      titulo: 'WhatsApp Integrador',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Configure o número do integrador para compartilhar '
            'resumos de pesagem, mortalidade e checklist via WhatsApp.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _whatsappController,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
              labelText: 'Número do integrador',
              hintText: '5511999998888',
              helperText: 'Formato internacional sem + (ex: 5511999998888)',
              prefixIcon: const Icon(Icons.phone),
              filled: true,
              fillColor: AppColors.gray50,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              suffixIcon: whatsappState.phone.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 20),
                      onPressed: () {
                        _whatsappController.clear();
                        ref
                            .read(whatsappConfigProvider.notifier)
                            .salvarNumero('');
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: whatsappState.isSaving
                  ? null
                  : () {
                      ref
                          .read(whatsappConfigProvider.notifier)
                          .salvarNumero(_whatsappController.text.trim());
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Número do integrador salvo!'),
                          behavior: SnackBarBehavior.floating,
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
              icon: whatsappState.isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.white,
                      ),
                    )
                  : const Icon(Icons.save),
              label: Text(
                whatsappState.isSaving ? 'Salvando...' : 'Salvar número',
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final user = authState.user;
    final tipoConta = user?.tipo == 'tecnico' ? 'Técnico' : 'Produtor';

    // Contagem real da fila offline (pendentes + recusados). [UX-002]
    final syncState = ref.watch(syncProvider);
    final pendingCount = syncState.unsentCount;

    return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── Secao 1: Perfil ──────────────────────────────────────────
          _SecaoCard(
            icon: Icons.account_circle,
            titulo: 'Perfil',
            child: Column(
              children: [
                // Avatar + nome + badge
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: AppColors.primary,
                      child: Text(
                        user?.nome.isNotEmpty == true
                            ? user!.nome[0].toUpperCase()
                            : 'U',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.nome ?? 'Usuário',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Chip(
                            label: Text(
                              tipoConta,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            backgroundColor:
                                AppColors.primary.withValues(alpha: 0.1),
                            side: BorderSide.none,
                            padding: EdgeInsets.zero,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                // Info rows
                _InfoRow(
                  label: 'E-mail',
                  valor: _ouNaoInformado(user?.email, user?.login),
                ),
                _InfoRow(
                  label: 'Telefone',
                  valor: _ouNaoInformado(user?.telefone),
                ),
                _InfoRow(
                  label: 'Tipo de conta',
                  valor: tipoConta,
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ── Secao 2: Notificacoes ────────────────────────────────────
          _SecaoCard(
            icon: Icons.notifications,
            titulo: 'Notificações',
            child: ListTile(
              key: const Key('config_preferencias_notificacao'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune),
              title: const Text('Preferências de notificação'),
              subtitle: const Text(
                  'Escolha o que chega como notificação no celular e por e-mail. A central do app recebe tudo.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.pushNamed(RouteNames.preferenciasNotificacao),
            ),
          ),

          const SizedBox(height: 16),

          // ── Secao 2.5: WhatsApp ────────────────────────────────────
          _buildWhatsAppSection(context),

          const SizedBox(height: 16),

          // ── Secao 3: Dados ───────────────────────────────────────────
          _SecaoCard(
            icon: Icons.storage,
            titulo: 'Dados',
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Operações pendentes',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                      ),
                      Text(
                        '$pendingCount '
                        '${pendingCount == 1 ? 'operação' : 'operações'}',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: pendingCount > 0
                                  ? AppColors.warning
                                  : AppColors.textPrimary,
                            ),
                      ),
                    ],
                  ),
                ),
                if (syncState.lastSync != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Última sincronização: ${DateFormat('dd/MM/yyyy HH:mm').format(syncState.lastSync!)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (pendingCount > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('config_ver_pendencias'),
                      onPressed: () => showPendenciasSheet(context),
                      child: const Text('Ver pendências'),
                    ),
                  ),
                const Divider(height: 16),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _isSyncing ? null : _forcarSincronizacao,
                    icon: _isSyncing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync),
                    label: Text(
                      _isSyncing ? 'Sincronizando...' : 'Forçar sincronização',
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ── Secao 4: Sobre ───────────────────────────────────────────
          _SecaoCard(
            icon: Icons.info_outline,
            titulo: 'Sobre',
            child: Column(
              children: [
                const _InfoRow(
                  label: 'Versão do app',
                  valor: '1.0.0',
                ),
                const Divider(height: 16),
                // Ajuda (D143): tour, manual e contato.
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('config_ajuda'),
                    onPressed: () => context.pushNamed(RouteNames.ajuda),
                    icon: const Icon(Icons.help_outline),
                    label: const Text('Ajuda e manual de uso'),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      launchUrl(
                        Uri.parse('mailto:suporte@granjex.com.br'),
                      );
                    },
                    icon: const Icon(Icons.headset_mic),
                    label: const Text('Contatar suporte'),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      launchUrl(
                        Uri.parse('https://granjex.com.br/termos'),
                      );
                    },
                    icon: const Icon(Icons.description),
                    label: const Text('Termos de uso'),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('config_privacidade'),
                    onPressed: () => context.push('/privacidade'),
                    icon: const Icon(Icons.privacy_tip_outlined),
                    label: const Text('Privacidade e meus dados'),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 32),
        ],
    );
  }
}

/// Card de secao com icone e titulo no header.
class _SecaoCard extends StatelessWidget {
  const _SecaoCard({
    required this.icon,
    required this.titulo,
    required this.child,
  });

  final IconData icon;
  final String titulo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: AppColors.primary, size: 22),
                const SizedBox(width: 8),
                Text(
                  titulo,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// Linha de informacao com label e valor.
class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.valor,
  });

  final String label;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          Text(
            valor,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
          ),
        ],
      ),
    );
  }
}

/// Primeiro valor preenchido, ou "Não informado".
String _ouNaoInformado(String? a, [String? b]) {
  for (final v in [a, b]) {
    if (v != null && v.trim().isNotEmpty) return v;
  }
  return 'Não informado';
}
