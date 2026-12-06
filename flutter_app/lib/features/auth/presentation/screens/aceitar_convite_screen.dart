import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/auth/auth_service.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/widgets/granjex_marca.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/termos_widgets.dart';
import 'package:egranja_flutter/features/privacidade/presentation/providers/privacidade_provider.dart';

/// Tela pública `/convite/:token`: o produtor cadastrado pelo técnico define
/// a senha, aceita o termo de uso e o aviso de privacidade e já entra no app.
class AceitarConviteScreen extends ConsumerStatefulWidget {
  const AceitarConviteScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<AceitarConviteScreen> createState() => _AceitarConviteScreenState();
}

class _AceitarConviteScreenState extends ConsumerState<AceitarConviteScreen> {
  final _formKey = GlobalKey<FormState>();
  final _senha = TextEditingController();
  final _confirma = TextEditingController();
  bool _oculta = true;
  bool _aceitou = false;
  bool _enviando = false;
  String? _erroAceite;
  String? _erroEnvio;

  @override
  void dispose() {
    _senha.dispose();
    _confirma.dispose();
    super.dispose();
  }

  Future<void> _aceitar() async {
    final ok = _formKey.currentState?.validate() ?? false;
    if (!_aceitou) {
      setState(() => _erroAceite = 'Para continuar, leia e aceite o Termo de Uso e o Aviso de Privacidade.');
      return;
    }
    if (!ok) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _erroEnvio = null;
    });
    try {
      final versaoAviso = (await ref.read(avisoPrivacidadeProvider.future)).versao;
      final versaoTermo = (await ref.read(termoUsoProvider.future)).versao;
      final resp = await ref.read(contaApiProvider).aceitarConvite(
            widget.token,
            senha: _senha.text,
            aceitePrivacidadeVersao: versaoAviso,
            aceiteTermoUsoVersao: versaoTermo,
          );
      final access = resp['access_token'];
      final refresh = resp['refresh_token'];
      final userJson = resp['usuario'] ?? resp['user'];
      if (access is! String || refresh is! String || userJson is! Map) {
        // Convite aceito, mas sem sessão na resposta: segue para o login.
        if (!mounted) return;
        mostrarMensagem(context, 'Convite aceito! Entre com seu e-mail e a senha que você criou.');
        context.go('/login');
        return;
      }
      final user = User.fromJson(userJson.cast<String, dynamic>());
      final storage = ref.read(secureStorageProvider);
      await storage.saveAccessToken(access);
      await storage.saveRefreshToken(refresh);
      await storage.saveUser(jsonEncode(user.toJson()));
      if (!mounted) return;
      ref.read(authNotifierProvider.notifier).entrarComoTerminal(user);
      context.go('/');
    } on ServerException catch (e) {
      if (mounted) setState(() => _erroEnvio = mensagemConta(e));
    } catch (e) {
      if (mounted) setState(() => _erroEnvio = mensagemConta(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final convite = ref.watch(conviteProvider(widget.token));
    ref.watch(avisoPrivacidadeProvider);
    ref.watch(termoUsoProvider);

    return Scaffold(
      backgroundColor: GranjexCores.papel,
      appBar: AppBar(title: const Text('Convite')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: convite.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => _ConviteInvalido(mensagem: mensagemConta(e)),
                data: (info) => _formulario(info),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _formulario(ConviteInfo info) {
    final theme = Theme.of(context);
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: GranjexCores.verdeMata,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const GranjexLogo(negativo: true, altura: 30),
                const SizedBox(height: 10),
                Text(
                  'Olá, ${info.produtorNome.isEmpty ? 'produtor' : info.produtorNome}!',
                  key: const Key('convite_saudacao'),
                  style: theme.textTheme.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  info.tecnicoNome.isEmpty
                      ? 'Você foi convidado para acompanhar sua granja no Granjex.'
                      : '${info.tecnicoNome} cadastrou você no Granjex para acompanhar sua granja juntos.',
                  style: const TextStyle(color: Colors.white, height: 1.4),
                ),
                if (info.expiraEm != null) ...[
                  const SizedBox(height: 8),
                  Text('Convite válido até ${formatarData(info.expiraEm)}',
                      style: const TextStyle(color: GranjexCores.ambarClaro, fontSize: 13)),
                ],
              ],
            ),
          ),
          if (info.granjas.isNotEmpty) ...[
            const SizedBox(height: 14),
            GxSecao(
              titulo: 'Já cadastrado para você',
              child: Column(
                children: [
                  for (final g in info.granjas)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.home_work_outlined, color: GranjexCores.verdeCampo),
                      title: Text(g.nome, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([
                        if (g.local.isNotEmpty) g.local,
                        plural(g.galpoes, 'galpão', 'galpões'),
                      ].join(' · ')),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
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
                const Text('Crie sua senha', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if (info.email.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('Você vai entrar com o e-mail ${info.email}.',
                      style: const TextStyle(color: GranjexCores.cinzaTexto)),
                ],
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('convite_senha'),
                  controller: _senha,
                  enabled: !_enviando,
                  obscureText: _oculta,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Senha',
                    hintText: 'Mínimo de 8 caracteres',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      tooltip: _oculta ? 'Mostrar senha' : 'Esconder senha',
                      icon: Icon(_oculta ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _oculta = !_oculta),
                    ),
                  ),
                  validator: (v) {
                    if (v == null || v.isEmpty) return 'Crie uma senha';
                    if (v.length < 8) return 'A senha precisa ter pelo menos 8 caracteres';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: const Key('convite_confirma'),
                  controller: _confirma,
                  enabled: !_enviando,
                  obscureText: _oculta,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Confirmar senha',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  validator: (v) {
                    if (v == null || v.isEmpty) return 'Confirme sua senha';
                    if (v != _senha.text) return 'As senhas não conferem';
                    return null;
                  },
                  onFieldSubmitted: (_) => _aceitar(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AceiteTermos(
            value: _aceitou,
            enabled: !_enviando,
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
                key: const Key('convite_erro'),
                tom: GxTom.erro,
                icone: Icons.error_outline,
                titulo: 'Não foi possível aceitar o convite',
                texto: _erroEnvio,
              ),
            ),
          const SizedBox(height: 16),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              key: const Key('convite_aceitar'),
              onPressed: _enviando ? null : _aceitar,
              child: _enviando
                  ? const SizedBox(
                      width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : const Text('Aceitar convite e entrar'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConviteInvalido extends StatelessWidget {
  const _ConviteInvalido({required this.mensagem});

  final String mensagem;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('convite_invalido'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: GranjexCores.linha),
      ),
      child: Column(
        children: [
          const Icon(Icons.link_off, size: 48, color: GranjexCores.ambarQueimado),
          const SizedBox(height: 12),
          const Text('Este convite não está mais disponível',
              textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          const SizedBox(height: 8),
          Text(
            '$mensagem\nPeça ao seu técnico para reenviar o convite.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: GranjexCores.cinzaTexto, height: 1.4),
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: () => context.go('/login'), child: const Text('Ir para o login')),
        ],
      ),
    );
  }
}
