import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/granjex_marca.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/termos_widgets.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

/// Cadastro público com escolha de perfil ("Sou produtor" / "Sou técnico"),
/// aceite do Termo de Uso e do Aviso de Privacidade (versões registradas).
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
  bool _aceitou = false;
  bool _verPlanos = false;
  String? _erroAceite;
  String? _erroEnvio;
  String _perfil = 'produtor';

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
    if (!_aceitou) {
      setState(() => _erroAceite = 'Para criar a conta, leia e aceite o Termo de Uso e o Aviso de Privacidade.');
      return;
    }
    if (!formOk) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _erroEnvio = null;
    });

    // Versões vigentes lidas do servidor: são as que o usuário aceita.
    final String versaoAviso;
    final String versaoTermo;
    try {
      versaoAviso = (await ref.read(avisoPrivacidadeProvider.future)).versao;
      versaoTermo = (await ref.read(termoUsoProvider.future)).versao;
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _erroAceite = 'Não foi possível carregar o termo de uso e o aviso de privacidade. Verifique sua conexão.';
        });
      }
      return;
    }

    try {
      final message = await ref.read(contaApiProvider).registrar(
            nome: _nomeController.text.trim(),
            email: _emailController.text.trim(),
            telefone: _telefoneController.text.trim(),
            senha: _senhaController.text,
            perfil: _perfil,
            aceitePrivacidadeVersao: versaoAviso,
            aceiteTermoUsoVersao: versaoTermo,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(_perfil == 'produtor' ? '$message Seu teste grátis já começou: entre com seu e-mail.' : message),
          duration: const Duration(seconds: 5),
          backgroundColor: AppColors.success,
        ));
      context.go('/login');
    } catch (e) {
      if (mounted) setState(() => _erroEnvio = mensagemConta(e));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = _isSubmitting;
    final theme = Theme.of(context);
    // Mantém vivos (e pré-carrega) os textos cujas versões serão aceitas.
    ref.watch(avisoPrivacidadeProvider);
    ref.watch(termoUsoProvider);

    return Scaffold(
      backgroundColor: GranjexCores.papel,
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/login')),
        title: const Text('Criar conta'),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: GranjexLogo(altura: 36)),
                    const SizedBox(height: 16),
                    Text(
                      'Crie sua conta no Granjex',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: GranjexCores.verdeMata),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Como você vai usar o Granjex?',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: GranjexCores.cinzaTexto, fontSize: 15),
                    ),
                    const SizedBox(height: 16),

                    // ── Perfil ────────────────────────────────────────
                    LayoutBuilder(builder: (context, c) {
                      final cards = [
                        _PerfilCard(
                          key: const Key('perfil_produtor'),
                          selecionado: _perfil == 'produtor',
                          icone: Icons.agriculture_outlined,
                          titulo: 'Sou produtor',
                          texto: 'Registro minha granja, galpões e criações. Teste grátis, sem cartão.',
                          onTap: isLoading ? null : () => setState(() => _perfil = 'produtor'),
                        ),
                        _PerfilCard(
                          key: const Key('perfil_tecnico'),
                          selecionado: _perfil == 'tecnico',
                          icone: Icons.engineering_outlined,
                          titulo: 'Sou técnico',
                          texto: 'Acompanho produtores, cadastro cooperados e convido cada um para o app.',
                          onTap: isLoading ? null : () => setState(() => _perfil = 'tecnico'),
                        ),
                      ];
                      if (c.maxWidth < 420) {
                        return Column(children: [cards[0], const SizedBox(height: 10), cards[1]]);
                      }
                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [Expanded(child: cards[0]), const SizedBox(width: 12), Expanded(child: cards[1])],
                        ),
                      );
                    }),
                    if (_perfil == 'produtor') ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const Key('register_ver_planos'),
                          onPressed: () => setState(() => _verPlanos = !_verPlanos),
                          icon: Icon(_verPlanos ? Icons.expand_less : Icons.expand_more),
                          label: Text(_verPlanos ? 'Esconder planos' : 'Ver planos e preços'),
                        ),
                      ),
                      if (_verPlanos) const _PlanosResumo(),
                    ],
                    const SizedBox(height: 16),

                    // ── Dados ─────────────────────────────────────────
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: GranjexCores.linha),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _nomeController,
                            enabled: !isLoading,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Nome completo',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) return 'Informe seu nome';
                              if (value.trim().length < 2) return 'O nome precisa ter pelo menos 2 letras';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _emailController,
                            enabled: !isLoading,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.email_outlined)),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) return 'Informe seu e-mail';
                              final ok = RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$').hasMatch(value.trim());
                              return ok ? null : 'Informe um e-mail válido';
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _telefoneController,
                            enabled: !isLoading,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Celular com DDD',
                              hintText: '(49) 99999-0000',
                              prefixIcon: Icon(Icons.phone_outlined),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) return 'Informe seu celular';
                              if (value.trim().length < 8) return 'O telefone precisa ter pelo menos 8 dígitos';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _senhaController,
                            enabled: !isLoading,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'Senha',
                              hintText: 'Mínimo de 8 caracteres',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                tooltip: _obscurePassword ? 'Mostrar senha' : 'Esconder senha',
                                icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) return 'Crie uma senha';
                              if (value.length < 8) return 'A senha precisa ter pelo menos 8 caracteres';
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _confirmaSenhaController,
                            enabled: !isLoading,
                            obscureText: _obscureConfirmPassword,
                            textInputAction: TextInputAction.done,
                            decoration: InputDecoration(
                              labelText: 'Confirmar senha',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                tooltip: _obscureConfirmPassword ? 'Mostrar senha' : 'Esconder senha',
                                icon: Icon(
                                    _obscureConfirmPassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                onPressed: () => setState(() => _obscureConfirmPassword = !_obscureConfirmPassword),
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) return 'Confirme sua senha';
                              if (value != _senhaController.text) return 'As senhas não conferem';
                              return null;
                            },
                            onFieldSubmitted: (_) => _handleRegister(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ── Aceite (LGPD) ─────────────────────────────────
                    AceiteTermos(
                      key: const Key('register_aceite_privacidade'),
                      value: _aceitou,
                      enabled: !isLoading,
                      erro: _erroAceite,
                      onChanged: (v) => setState(() {
                        _aceitou = v;
                        if (v) _erroAceite = null;
                      }),
                    ),
                    if (_erroEnvio != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: GxFaixa(
                          key: const Key('register_erro_envio'),
                          tom: GxTom.erro,
                          icone: Icons.error_outline,
                          titulo: 'Não foi possível criar a conta',
                          texto: _erroEnvio,
                        ),
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        key: const Key('register_criar'),
                        onPressed: isLoading ? null : _handleRegister,
                        child: isLoading
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.white),
                              )
                            : Text(_perfil == 'produtor' ? 'Criar conta e começar o teste' : 'Criar conta de técnico'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('Já tem uma conta? ', style: TextStyle(color: GranjexCores.cinzaTexto)),
                        TextButton(
                          onPressed: isLoading ? null : () => context.go('/login'),
                          child: const Text('Entrar'),
                        ),
                      ],
                    ),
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

class _PerfilCard extends StatelessWidget {
  const _PerfilCard({
    super.key,
    required this.selecionado,
    required this.icone,
    required this.titulo,
    required this.texto,
    required this.onTap,
  });

  final bool selecionado;
  final IconData icone;
  final String titulo;
  final String texto;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selecionado,
      button: true,
      label: titulo,
      child: Material(
        color: selecionado ? GranjexCores.verdeBroto : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selecionado ? GranjexCores.verdeCampo : GranjexCores.linha, width: selecionado ? 2 : 1),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: selecionado ? GranjexCores.verdeCampo : GranjexCores.papel,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icone, color: selecionado ? Colors.white : GranjexCores.verdeCampo),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(titulo,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: GranjexCores.tinta)),
                        ),
                        Icon(selecionado ? Icons.radio_button_checked : Icons.radio_button_off,
                            color: selecionado ? GranjexCores.verdeCampo : GranjexCores.cinzaBorda, size: 20),
                      ]),
                      const SizedBox(height: 4),
                      Text(texto, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13, height: 1.35)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanosResumo extends ConsumerWidget {
  const _PlanosResumo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(planosPublicosProvider);
    return async.when(
      loading: () => const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator())),
      error: (_, _) => const Text('Não foi possível carregar os planos agora.', style: TextStyle(color: GranjexCores.cinzaTexto)),
      data: (planos) {
        if (planos.isEmpty) return const SizedBox.shrink();
        final trial = planos.map((p) => p.trialDias).fold<int>(0, (a, b) => a > b ? a : b);
        return Container(
          key: const Key('register_planos'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: GranjexCores.linha),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (trial > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Todos começam com $trial dias de teste grátis. Você escolhe o plano depois.',
                      style: const TextStyle(color: GranjexCores.verdeMata, fontWeight: FontWeight.w600)),
                ),
              for (final p in planos)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_outline, size: 18, color: GranjexCores.verdeCampo),
                      const SizedBox(width: 8),
                      Expanded(child: Text(p.nome.trim().toLowerCase() == faixaGalpoes(p.maxGalpoes).trim().toLowerCase()
                          ? p.nome
                          : '${p.nome} · ${faixaGalpoes(p.maxGalpoes)}')),
                      Text('${formatarCentavos(p.precoCentavos)}/mês', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
