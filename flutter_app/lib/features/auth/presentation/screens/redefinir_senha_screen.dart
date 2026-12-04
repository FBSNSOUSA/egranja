import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

/// Redefinição de senha a partir do link do e-mail
/// (`/redefinir-senha?token=...`). Rota pública: abre com ou sem sessão.
class RedefinirSenhaScreen extends ConsumerStatefulWidget {
  const RedefinirSenhaScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<RedefinirSenhaScreen> createState() => _RedefinirSenhaScreenState();
}

class _RedefinirSenhaScreenState extends ConsumerState<RedefinirSenhaScreen> {
  final _formKey = GlobalKey<FormState>();
  final _senha = TextEditingController();
  final _confirma = TextEditingController();
  bool _enviando = false;
  bool _ocultar = true;
  String? _erro;

  @override
  void dispose() {
    _senha.dispose();
    _confirma.dispose();
    super.dispose();
  }

  String? _validarSenha(String? v) {
    final s = v ?? '';
    if (s.length < 8) return 'A senha precisa de pelo menos 8 caracteres.';
    if (s.length > 72) return 'A senha pode ter no máximo 72 caracteres.';
    return null;
  }

  Future<void> _salvar() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _erro = null;
    });
    try {
      await ref.read(authServiceProvider).resetPassword(widget.token, _senha.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Senha redefinida. Entre com a nova senha.'),
        backgroundColor: AppColors.success,
      ));
      context.go('/login');
    } on ServerException catch (e) {
      if (mounted) setState(() => _erro = e.message);
    } on NetworkException catch (e) {
      if (mounted) setState(() => _erro = e.message);
    } on AuthException catch (e) {
      if (mounted) setState(() => _erro = e.message);
    } catch (_) {
      if (mounted) setState(() => _erro = 'Não foi possível redefinir a senha. Tente novamente.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semToken = widget.token.trim().isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Redefinir senha')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: semToken
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.link_off, size: 48, color: AppColors.danger),
                      const SizedBox(height: 12),
                      Text('Link inválido. Peça um novo e-mail de redefinição.',
                          textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: () => context.go('/forgot-password'),
                        child: const Text('Pedir novo link'),
                      ),
                    ],
                  )
                : Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Crie uma nova senha', style: theme.textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text('Use pelo menos 8 caracteres.',
                            style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary)),
                        const SizedBox(height: 24),
                        Semantics(
                          label: 'Nova senha',
                          child: TextFormField(
                            key: const Key('reset_senha'),
                            controller: _senha,
                            obscureText: _ocultar,
                            autofillHints: const [AutofillHints.newPassword],
                            decoration: InputDecoration(
                              labelText: 'Nova senha',
                              suffixIcon: IconButton(
                                tooltip: _ocultar ? 'Mostrar senha' : 'Ocultar senha',
                                icon: Icon(_ocultar ? Icons.visibility : Icons.visibility_off),
                                onPressed: () => setState(() => _ocultar = !_ocultar),
                              ),
                            ),
                            validator: _validarSenha,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Semantics(
                          label: 'Confirmar nova senha',
                          child: TextFormField(
                            key: const Key('reset_confirma'),
                            controller: _confirma,
                            obscureText: _ocultar,
                            decoration: const InputDecoration(labelText: 'Confirmar nova senha'),
                            validator: (v) => v != _senha.text ? 'As senhas não conferem.' : null,
                          ),
                        ),
                        if (_erro != null) ...[
                          const SizedBox(height: 16),
                          Text(_erro!, key: const Key('reset_erro'), style: const TextStyle(color: AppColors.danger)),
                        ],
                        const SizedBox(height: 24),
                        Semantics(
                          button: true,
                          label: 'Salvar nova senha',
                          child: FilledButton(
                            key: const Key('reset_salvar'),
                            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                            onPressed: _enviando ? null : _salvar,
                            child: _enviando
                                ? const SizedBox(
                                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Text('Salvar nova senha'),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
