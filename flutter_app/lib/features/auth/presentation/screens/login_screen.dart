import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/widgets/granjex_marca.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

/// Tela de entrada da Granjex.
///
/// Celular: faixa verde com o logotipo e o slogan, formulário logo abaixo
/// (o polegar alcança o "Entrar" sem rolar). Desktop (≥ 900 px): painel da
/// marca à esquerda e formulário à direita. A sessão salva é verificada no
/// boot (splash), não aqui.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  /// Versão exibida no rodapé.
  static const versao = '1.0.0';

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _usernameFocusNode = FocusNode();
  final _passwordFocusNode = FocusNode();

  bool _obscurePassword = true;
  bool _isManualLogin = false;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _isManualLogin = true);
    await ref.read(authNotifierProvider.notifier).login(
          _usernameController.text.trim(),
          _passwordController.text,
        );
    if (mounted) setState(() => _isManualLogin = false);
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    // Campos desabilitados APENAS durante login manual, não no auto-login.
    final isLoading = _isManualLogin && authState.status == AuthStatus.loading;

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
                onPressed: () =>
                    ScaffoldMessenger.of(context).hideCurrentSnackBar(),
              ),
            ),
          );
      }
    });

    final form = _buildForm(context, authState, isLoading);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 900) {
            return Row(
              children: [
                const Expanded(flex: 5, child: _PainelMarca()),
                Expanded(
                  flex: 6,
                  child: SafeArea(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 48, vertical: 32),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: form,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          }
          return SingleChildScrollView(
            child: Column(
              children: [
                const _FaixaMarca(),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                      child: form,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildForm(BuildContext context, AuthState authState, bool isLoading) {
    final text = Theme.of(context).textTheme;
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Acesse sua conta', style: text.headlineMedium),
            const SizedBox(height: 4),
            Text(
              'Use o e-mail e a senha da sua conta.',
              style: text.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
            if (authState.status == AuthStatus.unauthenticated &&
                authState.errorMessage != null) ...[
              const SizedBox(height: 16),
              _Aviso(
                key: const Key('login_aviso_sessao'),
                mensagem: authState.errorMessage!,
                estado: GranjexEstado.info,
              ),
            ],
            const SizedBox(height: 24),
            TextFormField(
              key: const Key('login_usuario'),
              controller: _usernameController,
              focusNode: _usernameFocusNode,
              enabled: !isLoading,
              textInputAction: TextInputAction.next,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              autofillHints: const [AutofillHints.email, AutofillHints.username],
              style: const TextStyle(fontSize: 17),
              decoration: const InputDecoration(
                labelText: 'E-mail',
                hintText: 'seu@email.com.br',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Informe seu e-mail';
                }
                return null;
              },
              onFieldSubmitted: (_) => _passwordFocusNode.requestFocus(),
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('login_senha'),
              controller: _passwordController,
              focusNode: _passwordFocusNode,
              enabled: !isLoading,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              style: const TextStyle(fontSize: 17),
              decoration: InputDecoration(
                labelText: 'Senha',
                hintText: 'Digite sua senha',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Mostrar senha' : 'Esconder senha',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) return 'Informe sua senha';
                return null;
              },
              onFieldSubmitted: (_) => _handleLogin(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed:
                    isLoading ? null : () => context.go('/forgot-password'),
                child: const Text('Esqueceu a senha?'),
              ),
            ),
            if (authState.status == AuthStatus.error &&
                authState.errorMessage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _Aviso(
                  mensagem: authState.errorMessage!,
                  estado: GranjexEstado.critico,
                ),
              ),
            const SizedBox(height: 8),
            SizedBox(
              height: 56,
              child: ElevatedButton(
                key: const Key('login_entrar'),
                onPressed: isLoading ? null : _handleLogin,
                child: isLoading
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.white,
                        ),
                      )
                    : const Text('Entrar'),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                key: const Key('login_modo_terminal'),
                onPressed: isLoading ? null : () => context.go('/terminal'),
                icon: const Icon(Icons.tablet_android),
                label: const Text('Modo terminal (tablet do galpão)'),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Não tem conta?',
                  style:
                      text.bodyMedium?.copyWith(color: AppColors.textSecondary),
                ),
                TextButton(
                  onPressed: isLoading ? null : () => context.go('/register'),
                  child: const Text('Criar conta'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '${GranjexMarca.modulo} · versão ${LoginScreen.versao}',
              textAlign: TextAlign.center,
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Faixa da marca no topo do celular.
class _FaixaMarca extends StatelessWidget {
  const _FaixaMarca();

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(24, top + 32, 24, 28),
      decoration: const BoxDecoration(
        color: GranjexCores.verdeCampo,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: const Column(
        children: [
          GranjexLogo(negativo: true, altura: 44),
          SizedBox(height: 18),
          GranjexSlogan(cor: GranjexCores.branco, tamanho: 21),
        ],
      ),
    );
  }
}

/// Painel da marca à esquerda no desktop.
class _PainelMarca extends StatelessWidget {
  const _PainelMarca();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: GranjexCores.verdeMata,
      child: Stack(
        children: [
          // Símbolo grande, tom sobre tom, como no destaque da loja.
          const Positioned(
            right: -60,
            bottom: -40,
            child: Opacity(
              opacity: 0.10,
              child: GranjexLogo(
                tipo: GranjexLogoTipo.simbolo,
                negativo: true,
                altura: 380,
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(56, 56, 48, 48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const GranjexLogo(negativo: true, altura: 48),
                  const Spacer(),
                  const GranjexSlogan(
                    cor: GranjexCores.branco,
                    alinhamento: TextAlign.left,
                    tamanho: 34,
                  ),
                  const SizedBox(height: 32),
                  for (final (icone, texto) in const [
                    (Icons.cloud_off_outlined,
                        'Registra no galpão sem internet e sincroniza depois.'),
                    (Icons.monitor_weight_outlined,
                        'Pesagem, mortalidade, ração e água do lote na mão.'),
                    (Icons.insights_outlined,
                        'Peso contra a curva da linhagem, CA e IEP na hora.'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: GranjexCores.branco.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(icone,
                                color: GranjexCores.ambarCampanula, size: 20),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              texto,
                              style: const TextStyle(
                                color: GranjexCores.branco,
                                fontSize: 16,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const Spacer(),
                  const Text(
                    GranjexMarca.modulo,
                    style: TextStyle(
                      color: GranjexCores.ambarCampanula,
                      fontFamily: GranjexFontes.titulo,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Faixa de aviso acessível: cor + ícone + texto.
class _Aviso extends StatelessWidget {
  const _Aviso({super.key, required this.mensagem, required this.estado});

  final String mensagem;
  final GranjexEstado estado;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: estado.fundo,
          borderRadius: BorderRadius.circular(12),
          border: Border(left: BorderSide(color: estado.cor, width: 4)),
        ),
        child: Row(
          children: [
            Icon(estado.icone, color: estado.cor, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                mensagem,
                style: TextStyle(
                  color: estado.cor,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
