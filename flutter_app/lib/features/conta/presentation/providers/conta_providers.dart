import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

import '../../data/conta_api.dart';
import '../../domain/conta_models.dart';

/// API de contas e cobrança.
final contaApiProvider = Provider<ContaApi>((ref) => ContaApi(ref.watch(apiClientProvider)));

/// Compartilha/baixa o PDF da fatura (trocado nos testes).
final compartilharFaturaProvider = Provider<CompartilharArquivo>((ref) => compartilharComSharePlus);

/// Abre links externos: pagamento, boleto, WhatsApp (trocado nos testes).
final abrirLinkProvider = Provider<Future<bool> Function(String url)>((ref) {
  return (url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
});

// ── Públicas ─────────────────────────────────────────────────────────────

final planosPublicosProvider = FutureProvider.autoDispose<List<Plano>>((ref) async {
  final planos = await ref.watch(contaApiProvider).planosPublicos();
  return planos.where((p) => p.ativo).toList()..sort((a, b) => a.ordem.compareTo(b.ordem));
});

final termoUsoProvider = FutureProvider.autoDispose<TermoUso>((ref) {
  return ref.watch(contaApiProvider).termoUso();
});

final conviteProvider = FutureProvider.autoDispose.family<ConviteInfo, String>((ref, token) {
  return ref.watch(contaApiProvider).convite(token);
});

// ── Conta do usuário ─────────────────────────────────────────────────────

/// Situação, organizações etc. do usuário logado. Falha → perfil vazio (o
/// menu só esconde os itens de organização).
final perfilContaProvider = FutureProvider<PerfilConta>((ref) async {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return const PerfilConta();
  final tipo = ref.watch(authNotifierProvider.select((s) => s.user?.tipo));
  if (tipo == 'terminal' || tipo == 'admin') return const PerfilConta();
  try {
    return await ref.watch(contaApiProvider).perfil();
  } catch (_) {
    return const PerfilConta();
  }
});

/// Estado do plano (GET /conta/plano).
final estadoContaProvider = FutureProvider.autoDispose<EstadoConta>((ref) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).estadoConta();
});

/// Estado usado pelo banner global: só para produtor, e nunca falha
/// (sem rede, sem banner).
final estadoContaBannerProvider = FutureProvider<EstadoConta?>((ref) async {
  final user = ref.watch(authNotifierProvider.select((s) => s.user));
  if (user == null || user.tipo != 'produtor') return null;
  try {
    return await ref.watch(contaApiProvider).estadoConta();
  } catch (_) {
    return null;
  }
});

final minhasFaturasProvider = FutureProvider.autoDispose<List<Fatura>>((ref) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).minhasFaturas();
});

final faturaProvider = FutureProvider.autoDispose.family<Fatura, String>((ref, id) {
  ref.scopeToUser();
  return ref.watch(contaApiProvider).fatura(id);
});

final tecnicosAcessoProvider = FutureProvider.autoDispose<List<TecnicoAcesso>>((ref) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).tecnicosComAcesso();
});

/// Recarrega tudo que depende do plano (tela, banner, faturas).
void atualizarConta(WidgetRef ref) {
  ref.invalidate(estadoContaProvider);
  ref.invalidate(estadoContaBannerProvider);
  ref.invalidate(minhasFaturasProvider);
}

// ── Técnico ──────────────────────────────────────────────────────────────

final cooperadosProvider = FutureProvider.autoDispose<List<Cooperado>>((ref) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).cooperados();
});

/// Resumo de patrocínio; o parâmetro é a rota base
/// (`/tecnico/patrocinios` ou `/organizacoes/<id>/patrocinios`).
final patrociniosProvider = FutureProvider.autoDispose.family<ResumoPatrocinio, String>((ref, base) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).patrocinios(base);
});

// ── Organização ──────────────────────────────────────────────────────────

final organizacaoProvider = FutureProvider.autoDispose.family<OrganizacaoDetalhe, String>((ref, id) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).organizacao(id);
});

final membrosProvider = FutureProvider.autoDispose.family<List<MembroOrganizacao>, String>((ref, id) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).membros(id);
});

final faturasOrganizacaoProvider = FutureProvider.autoDispose.family<List<Fatura>, String>((ref, id) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).faturasOrganizacao(id);
});

// ── Admin ────────────────────────────────────────────────────────────────

final adminPlanosProvider = FutureProvider.autoDispose<List<Plano>>((ref) async {
  ref.cacheForScreen();
  final l = await ref.watch(contaApiProvider).adminPlanos();
  return l..sort((a, b) => a.ordem.compareTo(b.ordem));
});

final adminBuscaAssinaturaProvider = StateProvider.autoDispose<String>((ref) => '');

final adminAssinaturasProvider = FutureProvider.autoDispose<List<AssinaturaAdmin>>((ref) {
  ref.cacheForScreen();
  final q = ref.watch(adminBuscaAssinaturaProvider);
  return ref.watch(contaApiProvider).adminAssinaturas(q: q);
});

final adminOrganizacoesProvider = FutureProvider.autoDispose<List<OrganizacaoAdmin>>((ref) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).adminOrganizacoes();
});

final adminParametrosProvider = FutureProvider.autoDispose<ParametrosCobranca>((ref) {
  ref.cacheForScreen();
  return ref.watch(contaApiProvider).adminParametros();
});

/// Mensagem amigável para erros desta área.
String mensagemConta(Object e) {
  if (e is ServerException) {
    switch (e.code) {
      case 'PLANO_INSUFICIENTE':
        final uso = e.details['galpoes_em_uso'];
        final max = e.details['max_galpoes'];
        if (uso != null && max != null) {
          return 'Você tem $uso galpões e esse plano comporta $max. Escolha um plano maior ou remova galpões antes de trocar.';
        }
        return 'Esse plano não comporta os galpões que você já tem. Escolha um plano maior.';
      case 'USUARIO_NAO_ENCONTRADO':
        return 'Não encontramos uma conta com esse e-mail. Peça para a pessoa se cadastrar no Granjex primeiro.';
      case 'ULTIMO_GESTOR':
        return 'A organização precisa de pelo menos um gestor. Promova outra pessoa antes de remover ou rebaixar este gestor.';
      case 'CONVITE_INVALIDO':
        return 'Este convite não é mais válido. Peça um novo link ao seu técnico.';
      case 'EMAIL_EXISTS':
        return 'Já existe uma conta com este e-mail.';
      case 'CPF_CNPJ_INVALIDO':
        return 'CPF ou CNPJ inválido. Confira os números.';
    }
    return e.message;
  }
  return mensagemDoErro(e);
}
