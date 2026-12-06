import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';
import 'package:egranja_flutter/features/privacidade/presentation/widgets/aviso_privacidade_view.dart';

/// Tela de registro de novo usuario do eGranja.
///
/// Formulario com:
/// - Nome completo
/// - Email
/// - Telefone
/// - Senha (com confirmacao)
/// - Tipo de usuario: Produtor ou Tecnico (segmented control)
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nomeController = TextEditingController();
  final _emailController = TextEditingController();
  final _telefoneController = TextEditingController();
  final _senhaController = TextEditingController();
  final _confirmaSenhaController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isSubmitting = false;
  bool _aceitouPrivacidade = false;
  String? _erroAceite;
  String _tipoUsuario = 'produtor';

  @override
  void dispose() {
    _nomeController.dispose();
    _emailController.dispose();
    _telefoneController.dispose();
    _senhaController.dispose();
    _confirmaSenhaController.dispose();
    super.dispose();
  }

  Future<void> _handleRegister() async {
    final formOk = _formKey.currentState?.validate() ?? false;
    if (!_aceitouPrivacidade) {
      setState(() => _erroAceite =
          'Para criar a conta, leia e aceite o aviso de privacidade.');
      return;
    }
    if (!formOk) return;

    // Esconder teclado
    FocusScope.of(context).unfocus();

    setState(() => _isSubmitting = true);

    // Versao vigente do aviso, lida do servidor (publica): e a que o usuario aceita.
    final String versao;
    try {
      versao = (await ref.read(avisoPrivacidadeProvider.future)).versao;
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _erroAceite =
              'Não foi possível carregar o aviso de privacidade. Verifique sua conexão.';
        });
      }
      return;
    }

    final message = await ref.read(authNotifierProvider.notifier).register(
          nome: _nomeController.text.trim(),
          email: _emailController.text.trim(),
          telefone: _telefoneController.text.trim(),
          senha: _senhaController.text,
          tipo: _tipoUsuario,
          aceitePrivacidadeVersao: versao,
        );

    if (mounted) {
      setState(() => _isSubmitting = false);

      if (message != null) {
        // Registro com sucesso - mostrar mensagem e voltar para login
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(message),
              duration: const Duration(seconds: 4),
              backgroundColor: AppColors.success,
            ),
          );
        if (mounted) {
          context.go('/login');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final isLoading = _isSubmitting && authState.status == AuthStatus.loading;

    // Exibir SnackBar para erros
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (next.status == AuthStatus.error && next.errorMessage != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(next.errorMessage!),
              duration: const Duration(seconds: 4),
              action: SnackBarAction(
                label: 'OK',
                textColor: AppColors.white,
                onPressed: () {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                },
              ),
            ),
          );
      }
    });

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/login'),
        ),
        title: const Text('Criar Conta'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Logo ──────────────────────────────────────────
                    Center(
                      child: Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            'Granjex',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(
                                  color: AppColors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Crie sua conta',
                      textAlign: TextAlign.center,
                      style:
                          Theme.of(context).textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Preencha os dados abaixo para começar',
                      textAlign: TextAlign.center,
                      style:
                          Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                    ),
                    const SizedBox(height: 32),

                    // ── Tipo de usuario ────────────────────────────────
                    Text(
                      'Tipo de conta',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment<String>(
                          value: 'produtor',
                          label: Text('Produtor'),
                          icon: Icon(Icons.agriculture),
                        ),
                        ButtonSegment<String>(
                          value: 'tecnico',
                          label: Text('Técnico'),
                          icon: Icon(Icons.engineering),
                        ),
                      ],
                      selected: {_tipoUsuario},
                      onSelectionChanged: (Set<String> selected) {
                        setState(() {
                          _tipoUsuario = selected.first;
                        });
                      },
                      style: SegmentedButton.styleFrom(
                        selectedForegroundColor: AppColors.white,
                        selectedBackgroundColor: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // ── Nome ──────────────────────────────────────────
                    TextFormField(
                      controller: _nomeController,
                      enabled: !isLoading,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Nome completo',
                        hintText: 'Digite seu nome completo',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Informe seu nome';
                        }
                        if (value.trim().length < 2) {
                          return 'Nome deve ter no mínimo 2 caracteres';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),

                    // ── Email ─────────────────────────────────────────
                    TextFormField(
                      controller: _emailController,
                      enabled: !isLoading,
                      textInputAction: TextInputAction.next,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        hintText: 'Digite seu email',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Informe seu email';
                        }
                        final emailRegex = RegExp(
                          r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
                        );
                        if (!emailRegex.hasMatch(value.trim())) {
                          return 'Informe um email válido';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),

                    // ── Telefone ──────────────────────────────────────
                    TextFormField(
                      controller: _telefoneController,
                      enabled: !isLoading,
                      textInputAction: TextInputAction.next,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(fontSize: 16),
                      decoration: const InputDecoration(
                        labelText: 'Telefone',
                        hintText: '(11) 99999-9999',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Informe seu telefone';
                        }
                        if (value.trim().length < 8) {
                          return 'Telefone deve ter no mínimo 8 dígitos';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),

                    // ── Senha ─────────────────────────────────────────
                    TextFormField(
                      controller: _senhaController,
                      enabled: !isLoading,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.next,
                      style: const TextStyle(fontSize: 16),
                      decoration: InputDecoration(
                        labelText: 'Senha',
                        hintText: 'Mínimo 6 caracteres',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Informe sua senha';
                        }
                        if (value.length < 6) {
                          return 'Senha deve ter no mínimo 6 caracteres';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),

                    // ── Confirmar Senha ───────────────────────────────
                    TextFormField(
                      controller: _confirmaSenhaController,
                      enabled: !isLoading,
                      obscureText: _obscureConfirmPassword,
                      textInputAction: TextInputAction.done,
                      style: const TextStyle(fontSize: 16),
                      decoration: InputDecoration(
                        labelText: 'Confirmar senha',
                        hintText: 'Repita sua senha',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscureConfirmPassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () {
                            setState(() {
                              _obscureConfirmPassword =
                                  !_obscureConfirmPassword;
                            });
                          },
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Confirme sua senha';
                        }
                        if (value != _senhaController.text) {
                          return 'As senhas não conferem';
                        }
                        return null;
                      },
                      onFieldSubmitted: (_) => _handleRegister(),
                    ),
                    const SizedBox(height: 8),

                    // ── Mensagem de erro ──────────────────────────────
                    if (authState.status == AuthStatus.error &&
                        authState.errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          authState.errorMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 16,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),

                    // ── Aceite do aviso de privacidade (D60) ──────────
                    Semantics(
                      label: 'Li e aceito o aviso de privacidade',
                      child: CheckboxListTile(
                        key: const Key('register_aceite_privacidade'),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _aceitouPrivacidade,
                        onChanged: isLoading
                            ? null
                            : (v) => setState(() {
                                  _aceitouPrivacidade = v ?? false;
                                  if (_aceitouPrivacidade) _erroAceite = null;
                                }),
                        title: const Text('Li e aceito o aviso de privacidade'),
                        subtitle: TextButton(
                          key: const Key('register_ler_aviso'),
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            alignment: Alignment.centerLeft,
                            minimumSize: const Size(48, 32),
                          ),
                          onPressed: () => mostrarAvisoPrivacidade(context),
                          child: const Text('Ler o aviso de privacidade'),
                        ),
                      ),
                    ),
                    if (_erroAceite != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _erroAceite!,
                          key: const Key('register_erro_aceite'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),

                    const SizedBox(height: 16),

                    // ── Botao Criar Conta ─────────────────────────────
                    SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: isLoading ? null : _handleRegister,
                        child: isLoading
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: AppColors.white,
                                ),
                              )
                            : const Text('Criar Conta'),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ── Link para login ──────────────────────────────
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Já tem uma conta? ',
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                        ),
                        TextButton(
                          onPressed: isLoading
                              ? null
                              : () => context.go('/login'),
                          child: const Text('Entrar'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
