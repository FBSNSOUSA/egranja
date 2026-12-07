import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

import '../../data/privacidade_api.dart';
import '../providers/privacidade_provider.dart';

/// Meus dados: exportacao em JSON (art. 18, II e V) e exclusao de conta com
/// anonimizacao (D61).
class MeusDadosScreen extends ConsumerStatefulWidget {
  const MeusDadosScreen({super.key});

  @override
  ConsumerState<MeusDadosScreen> createState() => _MeusDadosScreenState();
}

class _MeusDadosScreenState extends ConsumerState<MeusDadosScreen> {
  bool _exportando = false;
  ExportacaoDados? _exportacao;
  String? _erroExport;

  String _mensagem(Object e) {
    if (e is ServerException) return e.message;
    if (e is NetworkException) return e.message;
    return 'Erro inesperado. Tente novamente.';
  }

  Future<void> _exportar() async {
    setState(() {
      _exportando = true;
      _erroExport = null;
    });
    try {
      final r = await ref.read(privacidadeApiProvider).exportar();
      if (!mounted) return;
      setState(() => _exportacao = r);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erroExport = _mensagem(e));
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  Future<void> _copiar() async {
    final dados = _exportacao;
    if (dados == null) return;
    await Clipboard.setData(ClipboardData(text: dados.json));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
          const SnackBar(content: Text('JSON copiado para a área de transferência.')));
  }

  Future<void> _excluir() async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (_) => const _ExcluirContaDialog(),
    );
    if (confirmou != true || !mounted) return;
    // Conta excluida: nada dela fica no aparelho (copia offline e fila). [LGPD-007]
    final user = ref.read(currentUserIdProvider);
    if (user != null) {
      try {
        await ref.read(localStoreProvider).clearUser(user);
      } catch (_) {}
    }
    if (!mounted) return;
    await ref.read(authNotifierProvider.notifier).logout();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final export = _exportacao;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Exportar meus dados',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                  'Gera uma cópia em JSON do seu perfil, consentimentos, granjas, '
                  'lotes e registros. Senhas e tokens nunca fazem parte do arquivo.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Semantics(
                  button: true,
                  label: 'Exportar meus dados em JSON',
                  child: FilledButton.icon(
                    key: const Key('exportar_dados'),
                    onPressed: _exportando ? null : _exportar,
                    icon: _exportando
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.download_outlined),
                    label: const Text('Exportar em JSON'),
                  ),
                ),
                if (_erroExport != null) ...[
                  const SizedBox(height: 8),
                  Text(_erroExport!,
                      key: const Key('exportar_erro'),
                      style: TextStyle(color: AppColors.danger)),
                ],
                if (export != null) ...[
                  const SizedBox(height: 12),
                  Text('Exportação pronta', key: const Key('exportar_pronto'),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  for (final e in export.contagens.entries)
                    if (e.value > 0)
                      Text('${e.key.replaceAll('_', ' ')}: ${e.value}',
                          style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key('copiar_json'),
                    onPressed: _copiar,
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('Copiar JSON'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          color: AppColors.dangerLight,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Excluir minha conta',
                    style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold, color: AppColors.danger)),
                const SizedBox(height: 8),
                const Text(
                  'Seus dados pessoais serão anonimizados e você não poderá mais '
                  'entrar. Os dados zootécnicos dos lotes ficam guardados apenas de '
                  'forma anônima. Esta ação não pode ser desfeita.',
                ),
                const SizedBox(height: 12),
                Semantics(
                  button: true,
                  label: 'Excluir minha conta',
                  child: OutlinedButton.icon(
                    key: const Key('excluir_conta'),
                    onPressed: _excluir,
                    style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        side: BorderSide(color: AppColors.danger)),
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: const Text('Excluir minha conta'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Dialogo de confirmacao: pede a senha e chama a exclusao. Fecha com `true`
/// quando a conta foi excluida.
class _ExcluirContaDialog extends ConsumerStatefulWidget {
  const _ExcluirContaDialog();

  @override
  ConsumerState<_ExcluirContaDialog> createState() =>
      _ExcluirContaDialogState();
}

class _ExcluirContaDialogState extends ConsumerState<_ExcluirContaDialog> {
  final _senha = TextEditingController();
  bool _enviando = false;
  String? _erro;

  @override
  void dispose() {
    _senha.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      await ref.read(privacidadeApiProvider).excluirConta(_senha.text);
      if (mounted) Navigator.of(context).pop(true);
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() => _erro = e.code == 'SENHA_INCORRETA' ? 'Senha incorreta.' : e.message);
    } on NetworkException catch (e) {
      if (!mounted) return;
      setState(() => _erro = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _erro = 'Erro inesperado. Tente novamente.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Excluir conta?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Digite sua senha para confirmar. Esta ação não pode ser desfeita.'),
          const SizedBox(height: 12),
          TextField(
            key: const Key('excluir_senha'),
            controller: _senha,
            obscureText: true,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Senha',
              errorText: _erro,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('excluir_cancelar'),
          onPressed: _enviando ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('excluir_confirmar'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: _enviando || _senha.text.isEmpty ? null : _confirmar,
          child: const Text('Excluir definitivamente'),
        ),
      ],
    );
  }
}
