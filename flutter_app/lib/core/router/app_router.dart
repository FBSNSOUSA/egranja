import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';
import 'page_transitions.dart';
import 'route_guard.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/forgot_password_screen.dart';
import '../../features/auth/presentation/screens/redefinir_senha_screen.dart';
import '../../features/config/presentation/screens/editar_perfil_screen.dart';
import '../../features/chat/presentation/screens/chat_list_screen.dart';
import '../../features/chat/presentation/screens/chat_screen.dart';
import '../../features/home/presentation/screens/home_screen.dart';
import '../../features/home/presentation/screens/home_tecnico_screen.dart';
import '../../features/home/presentation/screens/novo_lote_screen.dart';
import '../../features/lote_detail/presentation/screens/lote_detail_screen.dart';
import '../../features/lote_detail/presentation/screens/forms/nova_pesagem_screen.dart';
import '../../features/lote_detail/presentation/screens/forms/nova_mortalidade_screen.dart';
import '../../features/lote_detail/presentation/screens/forms/visita_tecnica_screen.dart';
import '../../features/lote_detail/presentation/screens/forms/novo_recebimento_screen.dart';
import '../../features/lote_detail/presentation/screens/forms/novo_consumo_screen.dart';
import '../../features/lote_detail/presentation/screens/forms/novo_consumo_agua_screen.dart';
import '../../features/checklist/presentation/screens/checklist_screen.dart';
import '../../features/sanidade/presentation/screens/vacinacoes_screen.dart';
import '../../features/sanidade/presentation/screens/nova_vacinacao_screen.dart';
import '../../features/sanidade/presentation/screens/medicamentos_screen.dart';
import '../../features/sanidade/presentation/screens/novo_medicamento_screen.dart';
import '../../features/sanidade/presentation/screens/visitantes_screen.dart';
import '../../features/sanidade/presentation/screens/novo_visitante_screen.dart';
import '../../features/financeiro/presentation/screens/financeiro_resumo_screen.dart';
import '../../features/financeiro/presentation/screens/custos_screen.dart';
import '../../features/financeiro/presentation/screens/novo_custo_screen.dart';
import '../../features/financeiro/presentation/screens/remuneracao_screen.dart';
import '../../features/lote_detail/presentation/screens/forms/finalizar_lote_screen.dart';
import '../../features/relatorios/presentation/screens/relatorios_screen.dart';
import '../../features/relatorios/presentation/screens/comparativo_lotes_screen.dart';
import '../../features/relatorios/presentation/screens/relatorio_pesagens_screen.dart';
import '../../features/relatorios/presentation/screens/relatorio_mortalidade_screen.dart';
import '../../features/relatorios/presentation/screens/relatorio_conversao_screen.dart';
import '../../features/relatorios/presentation/screens/relatorio_consumo_screen.dart';
import '../../features/ia/presentation/screens/ia_assistente_screen.dart';
import '../../features/ia/presentation/screens/ia_analise_screen.dart';
import '../../features/admin_ia/presentation/screens/admin_ia_screen.dart';
import '../../features/admin_cobranca/presentation/screens/admin_assinaturas_screen.dart';
import '../../features/galpao/presentation/screens/galpao_form_screen.dart';
import '../../features/whatsapp/presentation/screens/whatsapp_screen.dart';
import '../../features/ia_campo/presentation/screens/captura_audio_screen.dart';
import '../../features/ia_campo/presentation/screens/captura_foto_screen.dart';
import '../../features/ia_campo/presentation/screens/ia_campo_config_screen.dart';
import '../../features/ia_campo/presentation/screens/ia_campo_screen.dart';
import '../../features/ia_campo/presentation/screens/rotulagem_screen.dart';
import '../../features/clima/presentation/screens/clima_screen.dart';
import '../../features/mapa_tempo/presentation/screens/mapa_tempo_screen.dart';
import '../../features/iot/presentation/screens/iot_dashboard_screen.dart';
import '../../features/iot/presentation/screens/iot_historico_screen.dart';
import '../../features/iot/presentation/screens/iot_config_screen.dart';
import '../../features/mapa_granjas/presentation/mapa_granjas_screen.dart';
import '../../features/painel/presentation/painel_screen.dart';
import '../../features/galpao/presentation/screens/galpao_detalhe_screen.dart';
import '../../features/granja/presentation/screens/granja_list_screen.dart';
import '../../features/granja/presentation/screens/granja_detail_screen.dart';
import '../../features/granja/presentation/screens/granja_form_screen.dart';
import '../../features/config/presentation/screens/configuracoes_screen.dart';
import '../../features/notifications/presentation/screens/notificacoes_screen.dart';
import '../../features/notifications/presentation/screens/preferencias_notificacao_screen.dart';
import '../../features/produtores/presentation/screens/produtores_screen.dart';
import '../../features/sanidade/presentation/screens/gta_screen.dart';
import '../../features/sanidade/presentation/screens/vacinas_programadas_screen.dart';
import '../../features/sanidade/presentation/screens/biosseguranca_screen.dart';
import '../../features/rastreabilidade/presentation/screens/trilha_auditoria_screen.dart';
import '../../features/privacidade/presentation/screens/privacidade_screen.dart';
import '../../features/privacidade/presentation/screens/meus_dados_screen.dart';
import '../../features/operacional/operacional_routes.dart';
import '../../features/operacional/presentation/screens/foto_anotacao_screen.dart';
import '../../features/conta/conta_routes.dart';
import '../../features/ajuda/ajuda_routes.dart';
import '../../features/terminal/terminal_routes.dart';
import '../widgets/app_shell.dart';
import '../widgets/splash_screen.dart';
import 'route_names.dart';

/// Notifier que converte mudancas do Riverpod [authNotifierProvider]
/// em notificacoes compativeis com GoRouter [refreshListenable].
///
/// Isso evita que o GoRouter seja recriado a cada mudanca de estado de auth,
/// mantendo a instancia estavel e preservando o estado dos widgets (foco,
/// texto digitado, etc).
class _GoRouterRefreshNotifier extends ChangeNotifier {
  _GoRouterRefreshNotifier(Ref ref) {
    ref.listen<AuthState>(authNotifierProvider, (_, _) {
      notifyListeners();
    });
  }
}

/// Widget seletor que determina a home baseado no tipo do usuario.
///
/// Usa [ConsumerWidget] para ler o estado de auth sem depender
/// do GoRouter provider, evitando recriacao desnecessaria.
class _HomeSelector extends ConsumerWidget {
  const _HomeSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authNotifierProvider).user;
    if (user != null && user.tipo == 'tecnico') {
      return const HomeTecnicoScreen();
    }
    // Admin da plataforma não tem granja: o início é a administração das assinaturas.
    if (user != null && user.tipo == 'admin') {
      return const AdminAssinaturasScreen();
    }
    return const HomeScreen();
  }
}

/// Provider do GoRouter com redirect baseado em autenticacao.
///
/// Usa [refreshListenable] em vez de [ref.watch] para que o GoRouter
/// seja criado uma unica vez. Mudancas de auth disparam apenas o
/// callback de redirect, sem recriar a instancia do router.
final goRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _GoRouterRefreshNotifier(ref);

  return GoRouter(
    initialLocation: '/',
    debugLogDiagnostics: kDebugMode,
    refreshListenable: refreshNotifier,
    redirect: (BuildContext context, GoRouterState state) {
      final auth = ref.read(authNotifierProvider);
      final destino = RouteGuard.redirect(
        auth: auth,
        location: state.matchedLocation,
        uri: state.uri,
      );
      return redirectTerminal(
        auth: auth,
        location: state.matchedLocation,
        destino: destino,
      );
    },
    routes: [
      // Splash enquanto a sessão salva é verificada (reload/deep link).
      GoRoute(
        path: RouteGuard.splash,
        name: RouteNames.splash,
        builder: (context, state) => const SplashScreen(),
      ),

      // ── Auth (fora do shell)─────────────────────────────────────────
      GoRoute(
        path: '/login',
        name: RouteNames.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        name: RouteNames.register,
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        name: RouteNames.forgotPassword,
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      // Link do e-mail de redefinicao (publico, com o token na query).
      GoRoute(
        path: RouteGuard.redefinirSenha,
        name: RouteNames.redefinirSenha,
        builder: (context, state) => RedefinirSenhaScreen(
          token: state.uri.queryParameters['token'] ?? '',
        ),
      ),

      // ── Modo terminal (L7): fora do shell, sem menu ──────────────────
      ...terminalRoutes(),

      // ── Convite do técnico (público, fora do shell) ──────────────────
      ...contaRoutesPublicas(),

      // ── Ajuda, manual e primeiros passos (D143): fora do shell ──────
      ...ajudaRoutes(),

      // ── App Shell (Scaffold + Drawer) ────────────────────────────────
      ShellRoute(
        builder: (context, state, child) =>
            AppShell(routeName: state.topRoute?.name ?? '', child: child),
        routes: [
          // Home - Produtor ou Tecnico baseado no tipo de usuario
          GoRoute(
            path: '/',
            name: RouteNames.home,
            pageBuilder: (context, state) {
              return buildFadeSlideTransition(
                state: state,
                child: const _HomeSelector(),
              );
            },
          ),

          // ── Lote ─────────────────────────────────────────────────────
          GoRoute(
            path: '/lotes/novo',
            name: RouteNames.novoLote,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const NovoLoteScreen(),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId',
            name: RouteNames.loteDetail,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: LoteDetailScreen(
                key: ValueKey('lote-${state.pathParameters['loteId']}'),
                loteId: state.pathParameters['loteId']!,
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/pesagem',
            name: RouteNames.novaPesagem,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: NovaPesagemScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/mortalidade',
            name: RouteNames.novaMortalidade,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: NovaMortalidadeScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/recebimento',
            name: RouteNames.novoRecebimento,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: NovoRecebimentoScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/visita',
            name: RouteNames.visitaTecnica,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.visita,
                child: VisitaTecnicaScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/foto-anotacao',
            name: RouteNames.fotoAnotacao,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: FotoAnotacaoScreen(
                  loteId: state.pathParameters['loteId']!,
                  inicial: state.extra is LeituraInicialFoto ? state.extra! as LeituraInicialFoto : null,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/consumo',
            name: RouteNames.novoConsumo,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: NovoConsumoScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/agua',
            name: RouteNames.novoConsumoAgua,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: NovoConsumoAguaScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/finalizar',
            name: RouteNames.finalizarLote,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.escrita,
                child: FinalizarLoteScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),

          // ── Chat ─────────────────────────────────────────────────────
          GoRoute(
            path: '/chat',
            name: RouteNames.chatList,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const ChatListScreen(),
            ),
          ),
          GoRoute(
            path: '/chat/:chatId',
            name: RouteNames.chat,
            pageBuilder: (context, state) {
              final chatId = state.pathParameters['chatId']!;
              final loteNome = state.extra as String?;
              return buildFadeSlideTransition(
                state: state,
                child: ChatScreen(loteId: chatId, loteNome: loteNome),
              );
            },
          ),

          // ── Checklist ────────────────────────────────────────────────
          GoRoute(
            path: '/checklist',
            name: RouteNames.checklist,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const ChecklistScreen(),
            ),
          ),

          // ── Sanidade ─────────────────────────────────────────────────
          GoRoute(
            path: '/sanidade/vacinacoes',
            name: RouteNames.vacinacoes,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: VacinacoesScreen(
                loteId: state.uri.queryParameters['loteId'],
              ),
            ),
          ),
          GoRoute(
            path: '/sanidade/vacinacoes/nova',
            name: RouteNames.novaVacinacao,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.uri.queryParameters['loteId'] ?? '',
                nivel: NivelEscrita.escrita,
                child: NovaVacinacaoScreen(
                  loteId: state.uri.queryParameters['loteId'] ?? '',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/sanidade/medicamentos',
            name: RouteNames.medicamentos,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: MedicamentosScreen(
                loteId: state.uri.queryParameters['loteId'],
              ),
            ),
          ),
          GoRoute(
            path: '/sanidade/medicamentos/novo',
            name: RouteNames.novoMedicamento,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.uri.queryParameters['loteId'] ?? '',
                nivel: NivelEscrita.registro, // D121: o operador registra
                child: NovoMedicamentoScreen(
                  loteId: state.uri.queryParameters['loteId'] ?? '',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/sanidade/visitantes',
            name: RouteNames.visitantes,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: VisitantesScreen(
                granjaId: state.uri.queryParameters['granjaId'],
              ),
            ),
          ),
          GoRoute(
            path: '/sanidade/visitantes/novo',
            name: RouteNames.novoVisitante,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                granjaId: state.uri.queryParameters['granjaId'] ?? '',
                nivel: NivelEscrita.escrita,
                child: NovoVisitanteScreen(
                  granjaId: state.uri.queryParameters['granjaId'] ?? '',
                ),
              ),
            ),
          ),

          GoRoute(
            path: '/sanidade/gta',
            name: RouteNames.gta,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GtaScreen(loteId: state.uri.queryParameters['loteId']),
            ),
          ),
          GoRoute(
            path: '/sanidade/vacinas-programadas',
            name: RouteNames.vacinasProgramadas,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: VacinasProgramadasScreen(
                loteId: state.uri.queryParameters['loteId'],
              ),
            ),
          ),
          GoRoute(
            path: '/sanidade/biosseguridade',
            name: RouteNames.biosseguridade,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: BiosseguridadeScreen(
                granjaId: state.uri.queryParameters['granjaId'],
              ),
            ),
          ),
          GoRoute(
            path: '/sanidade/trilha',
            name: RouteNames.trilhaAuditoria,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: TrilhaAuditoriaScreen(
                loteId: state.uri.queryParameters['loteId'],
              ),
            ),
          ),

          // ── Financeiro ───────────────────────────────────────────────
          GoRoute(
            path: '/financeiro',
            name: RouteNames.financeiroResumo,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: FinanceiroResumoScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),
          GoRoute(
            path: '/financeiro/custos',
            name: RouteNames.custos,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: CustosScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),
          GoRoute(
            path: '/financeiro/custos/novo',
            name: RouteNames.novoCusto,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.uri.queryParameters['loteId'] ?? '',
                nivel: NivelEscrita.escrita,
                child: NovoCustoScreen(
                  loteId: state.uri.queryParameters['loteId'] ?? '',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/financeiro/remuneracao',
            name: RouteNames.remuneracao,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.uri.queryParameters['loteId'] ?? '',
                nivel: NivelEscrita.escrita,
                child: RemuneracaoScreen(
                  loteId: state.uri.queryParameters['loteId'] ?? '',
                ),
              ),
            ),
          ),

          // ── Relatorios ───────────────────────────────────────────────
          GoRoute(
            path: '/relatorios',
            name: RouteNames.relatorios,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: const RelatoriosScreen()),
            ),
          ),
          GoRoute(
            path: '/relatorios/comparativo',
            name: RouteNames.comparativoLotes,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: const ComparativoLotesScreen()),
            ),
          ),
          GoRoute(
            path: '/relatorios/pesagens',
            // sem lote escolhido a tela não tem o que mostrar: volta para a lista
            redirect: (context, state) =>
                (state.uri.queryParameters['loteId'] ?? '').isEmpty
                ? '/relatorios'
                : null,
            name: RouteNames.relatorioPesagens,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: RelatorioPesagensScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),
          GoRoute(
            path: '/relatorios/mortalidade',
            // sem lote escolhido a tela não tem o que mostrar: volta para a lista
            redirect: (context, state) =>
                (state.uri.queryParameters['loteId'] ?? '').isEmpty
                ? '/relatorios'
                : null,
            name: RouteNames.relatorioMortalidade,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: RelatorioMortalidadeScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),
          GoRoute(
            path: '/relatorios/conversao',
            // sem lote escolhido a tela não tem o que mostrar: volta para a lista
            redirect: (context, state) =>
                (state.uri.queryParameters['loteId'] ?? '').isEmpty
                ? '/relatorios'
                : null,
            name: RouteNames.relatorioConversao,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: RelatorioConversaoScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),
          GoRoute(
            path: '/relatorios/consumo',
            // sem lote escolhido a tela não tem o que mostrar: volta para a lista
            redirect: (context, state) =>
                (state.uri.queryParameters['loteId'] ?? '').isEmpty
                ? '/relatorios'
                : null,
            name: RouteNames.relatorioConsumo,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: RelatorioConsumoScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),

          // ── IA ───────────────────────────────────────────────────────
          GoRoute(
            path: '/ia/assistente',
            name: RouteNames.iaAssistente,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: IAAssistenteScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),
          GoRoute(
            path: '/ia/analise',
            name: RouteNames.iaAnalise,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GestaoGuard(child: IAAnaliseScreen(
                loteId: state.uri.queryParameters['loteId'] ?? '',
              )),
            ),
          ),

          // P2-D: administração de provedores de IA (só admin) e WhatsApp.
          GoRoute(
            path: '/admin/ia',
            name: RouteNames.adminIA,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const AdminIAScreen(),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/whatsapp',
            name: RouteNames.whatsapp,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId'] ?? '',
                nivel: NivelEscrita.escrita,
                child: WhatsappScreen(
                  loteId: state.pathParameters['loteId'] ?? '',
                ),
              ),
            ),
          ),

          // P3-B: IA de campo (Beta).
          GoRoute(
            path: '/lotes/:loteId/ia-campo',
            name: RouteNames.iaCampo,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: IACampoScreen(loteId: state.pathParameters['loteId']!),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/ia-campo/foto',
            name: RouteNames.iaCampoFoto,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: CapturaFotoScreen(
                  loteId: state.pathParameters['loteId']!,
                  tipo: state.uri.queryParameters['tipo'] ?? 'cama',
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/ia-campo/audio',
            name: RouteNames.iaCampoAudio,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                loteId: state.pathParameters['loteId']!,
                nivel: NivelEscrita.registro,
                child: CapturaAudioScreen(
                  loteId: state.pathParameters['loteId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/lotes/:loteId/ia-campo/rotulagem',
            name: RouteNames.iaCampoRotulagem,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: RotulagemScreen(loteId: state.pathParameters['loteId']!),
            ),
          ),
          GoRoute(
            path: '/granjas/:granjaId/ia-campo',
            name: RouteNames.iaCampoConfig,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: IACampoConfigScreen(
                granjaId: state.pathParameters['granjaId']!,
              ),
            ),
          ),

          // ── IoT ──────────────────────────────────────────────────────
          GoRoute(
            path: '/iot',
            name: RouteNames.iotDashboard,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: IoTDashboardScreen(
                galpaoId: state.uri.queryParameters['galpaoId'],
              ),
            ),
          ),
          GoRoute(
            path: '/iot/historico',
            name: RouteNames.iotHistorico,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: IoTHistoricoScreen(
                galpaoId: state.uri.queryParameters['galpaoId'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: '/iot/config',
            name: RouteNames.iotConfig,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const TemaCompacto(child: IoTConfigScreen()),
            ),
          ),

          // ── Clima ────────────────────────────────────────────────────
          GoRoute(
            path: '/clima',
            name: RouteNames.clima,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: ClimaScreen(
                galpaoId: state.uri.queryParameters['galpaoId'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: '/clima/mapa', // P3-A: mapa de tempo (D50)
            name: RouteNames.climaMapa,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: MapaTempoScreen(
                granjaId: state.uri.queryParameters['granjaId'],
                galpaoId: state.uri.queryParameters['galpaoId'],
              ),
            ),
          ),

          // ── Painel (REQ-005) ─────────────────────────────────────────
          GoRoute(
            path: '/painel',
            name: RouteNames.painel,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const PainelScreen(),
            ),
          ),

          // ── Galpao ───────────────────────────────────────────────────
          GoRoute(
            path: '/galpoes',
            name: RouteNames.mapaGalpoes,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const MapaGranjasScreen(),
            ),
          ),
          GoRoute(
            path: '/galpoes/:galpaoId',
            name: RouteNames.galpaoDetalhe,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GalpaoDetalheScreen(
                galpaoId: state.pathParameters['galpaoId']!,
              ),
            ),
          ),

          // ── Granja ───────────────────────────────────────────────────
          GoRoute(
            path: '/granjas',
            name: RouteNames.granjaList,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const GranjaListScreen(),
            ),
          ),
          GoRoute(
            path: '/granjas/nova',
            name: RouteNames.granjaForm,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const GranjaFormScreen(),
            ),
          ),
          GoRoute(
            path: '/granjas/:granjaId',
            name: RouteNames.granjaDetail,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: GranjaDetailScreen(
                granjaId: state.pathParameters['granjaId']!,
              ),
            ),
          ),
          GoRoute(
            path: '/granjas/:granjaId/galpoes/novo',
            name: RouteNames.galpaoForm,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                granjaId: state.pathParameters['granjaId']!,
                nivel: NivelEscrita.escrita,
                child: GalpaoFormScreen(
                  granjaId: state.pathParameters['granjaId']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/granjas/:granjaId/editar',
            name: RouteNames.granjaFormEdit,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: EscritaGuard(
                granjaId: state.pathParameters['granjaId'] ?? '',
                nivel: NivelEscrita.escrita,
                child: GranjaFormScreen(
                  granjaId: state.pathParameters['granjaId'],
                ),
              ),
            ),
          ),

          // ── Operacional (P3-D) ────────────────────────────────────────
          ...operacionalRoutes(),

          // ── Conta, cobrança, cooperados e organizações ──────────────
          ...contaRoutes(),

          // ── Produtores (visao tecnico) ────────────────────────────────
          GoRoute(
            path: '/produtores',
            name: RouteNames.produtores,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const ProdutoresScreen(),
            ),
          ),

          // ── Configuracoes ────────────────────────────────────────────
          GoRoute(
            path: '/configuracoes',
            name: RouteNames.configuracoes,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const ConfiguracoesScreen(),
            ),
          ),
          GoRoute(
            path: '/configuracoes/perfil',
            name: RouteNames.editarPerfil,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const EditarPerfilScreen(),
            ),
          ),
          // ── Privacidade (LGPD) ────────────────────────────────────
          GoRoute(
            path: '/privacidade',
            name: RouteNames.privacidade,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const PrivacidadeScreen(),
            ),
          ),
          GoRoute(
            path: '/privacidade/dados',
            name: RouteNames.meusDados,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const MeusDadosScreen(),
            ),
          ),
          // ── Notificacoes ──────────────────────────────────────────
          GoRoute(
            path: '/notificacoes',
            name: RouteNames.notificacoes,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const NotificacoesScreen(),
            ),
          ),
          GoRoute(
            path: '/notificacoes/preferencias',
            name: RouteNames.preferenciasNotificacao,
            pageBuilder: (context, state) => buildFadeSlideTransition(
              state: state,
              child: const PreferenciasNotificacaoScreen(),
            ),
          ),
        ],
      ),
    ],
  );
});
