import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/notifications/presentation/providers/alertas_provider.dart';
import '../../features/conta/conta_routes.dart' show tituloConta;
import '../../features/conta/domain/conta_models.dart' show OrganizacaoResumo;
import '../../features/conta/presentation/providers/conta_providers.dart';
import '../../features/conta/presentation/widgets/cobranca_shell.dart';
import '../../features/operacional/operacional_routes.dart'
    show tituloOperacional;
import '../router/route_names.dart';
import '../sync/logout_flow.dart';
import '../theme/app_colors.dart';
import '../theme/granjex_tokens.dart';
import 'granjex_marca.dart';

/// Shell principal do app: Scaffold com AppBar + Drawer.
///
/// Usado como wrapper do [ShellRoute] do GoRouter para manter o Drawer
/// persistente em todas as telas autenticadas.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.child, this.routeName = ''});

  final Widget child;
  final String routeName;

  /// Largura máxima do conteúdo no computador. Formulários, detalhes e
  /// configurações leem melhor numa coluna de 720; listas e painéis vão a
  /// 960. Início, lote e mapas usam a largura toda (grades e mapas próprios).
  static double? larguraMaxima(String routeName) {
    if (_larguraLivre.contains(routeName)) return null;
    if (_largura720.contains(routeName)) return 720;
    return 960;
  }

  static const _larguraLivre = {
    RouteNames.home, RouteNames.loteDetail, RouteNames.novaPesagem,
    RouteNames.mapaGalpoes, RouteNames.climaMapa,
  };

  static const _largura720 = {
    RouteNames.novoLote, RouteNames.novaVacinacao, RouteNames.novoMedicamento,
    RouteNames.novoVisitante, RouteNames.galpaoForm, RouteNames.granjaForm,
    RouteNames.granjaFormEdit, RouteNames.editarPerfil, RouteNames.iaCampoFoto,
    RouteNames.iaCampoAudio, RouteNames.iaCampoConfig, RouteNames.whatsapp,
    RouteNames.agua, RouteNames.pragas, RouteNames.simulador,
    RouteNames.romaneio, RouteNames.equipe, RouteNames.terminaisAdmin,
    RouteNames.registroVoz, RouteNames.notasFiscais, RouteNames.cicloGalpao,
    RouteNames.caixa, RouteNames.gta, RouteNames.vacinasProgramadas,
    RouteNames.iotConfig, RouteNames.auditoriaSanitaria,
    RouteNames.configuracoes, RouteNames.privacidade, RouteNames.meusDados,
    RouteNames.preferenciasNotificacao, RouteNames.galpaoDetalhe,
    RouteNames.granjaDetail, RouteNames.trilhaAuditoria,
    RouteNames.relatorioConversao, RouteNames.remuneracao, RouteNames.chat,
    RouteNames.iaAssistente, RouteNames.checklist, RouteNames.biosseguridade,
    RouteNames.comparativoLotes, RouteNames.medicamentos, RouteNames.novoCusto,
    RouteNames.novoCooperado, RouteNames.faturaDetalhe,
  };

  /// Telas que o menu lateral abre: nelas fica o menu (☰), não a seta.
  static const _raizes = {
    RouteNames.home, RouteNames.adminAssinaturas, RouteNames.adminCobranca,
    RouteNames.adminIA, RouteNames.adminOrganizacoes, RouteNames.adminPlanos,
    RouteNames.agua, RouteNames.auditoriaSanitaria, RouteNames.biosseguridade,
    RouteNames.caixa, RouteNames.chatList, RouteNames.checklist,
    RouteNames.cicloGalpao, RouteNames.clima, RouteNames.configuracoes,
    RouteNames.cooperados, RouteNames.equipe, RouteNames.financeiroResumo,
    RouteNames.granjaList, RouteNames.gta, RouteNames.iaAssistente,
    RouteNames.iotConfig, RouteNames.iotDashboard, RouteNames.linhaDoTempo,
    RouteNames.mapaGalpoes, RouteNames.medicamentos, RouteNames.meuPlano,
    RouteNames.notasFiscais, RouteNames.notificacoes, RouteNames.novoLote,
    RouteNames.organizacao, RouteNames.painel, RouteNames.patrocinios, RouteNames.pragas,
    RouteNames.privacidade, RouteNames.produtores, RouteNames.registroVoz,
    RouteNames.relatorios, RouteNames.romaneio, RouteNames.simulador,
    RouteNames.tarefas, RouteNames.terminaisAdmin, RouteNames.trilhaAuditoria,
    RouteNames.vacinacoes, RouteNames.vacinasProgramadas, RouteNames.visitantes,
  };

  /// Há tela empilhada (push) sobre a atual? Lido do endereço, não do
  /// Navigator: durante o build do shell o Navigator interno ainda guarda a
  /// pilha anterior, e `GoRouter.canPop()` dizia "sim" ao voltar para uma
  /// tela raiz — a seta tomava o lugar do menu (☰) até o próximo rebuild.
  static bool temTelaEmpilhada(RouteMatchList configuracao) {
    bool procura(List<RouteMatchBase> matches) {
      for (final m in matches) {
        if (m is ImperativeRouteMatch) return true;
        if (m is ShellRouteMatch && procura(m.matches)) return true;
      }
      return false;
    }

    return procura(configuracao.matches);
  }

  /// Endereço da tela-pai: o prefixo mais longo do caminho atual que é rota
  /// do app (`/lotes/7/pesagem` → `/lotes/7`; `/lotes/7` → `/`).
  static String rotaPai(GoRouter router) {
    final partes =
        router.routerDelegate.currentConfiguration.uri.pathSegments.toList();
    while (partes.isNotEmpty) {
      partes.removeLast();
      final caminho = '/${partes.join('/')}';
      if (router.configuration.findMatch(Uri.parse(caminho)).isNotEmpty) {
        return caminho;
      }
    }
    return '/';
  }

  /// Retorna o titulo da AppBar baseado na rota atual.
  static String _titleForRoute(String routeName) {
    switch (routeName) {
      case RouteNames.home:
        return GranjexMarca.nome;
      case RouteNames.checklist:
        return 'Checklist diário';
      case RouteNames.chatList:
        return 'Mensagens';
      case RouteNames.vacinacoes:
        return 'Vacinações';
      case RouteNames.medicamentos:
        return 'Medicamentos';
      case RouteNames.visitantes:
        return 'Visitantes';
      case RouteNames.gta:
        return 'GTA';
      case RouteNames.vacinasProgramadas:
        return 'Vacinas programadas';
      case RouteNames.biosseguridade:
        return 'Biosseguridade';
      case RouteNames.trilhaAuditoria:
        return 'Trilha de auditoria';
      case RouteNames.privacidade:
        return 'Privacidade';
      case RouteNames.meusDados:
        return 'Meus dados';
      case RouteNames.financeiroResumo:
        return 'Financeiro';
      case RouteNames.custos:
        return 'Custos';
      case RouteNames.remuneracao:
        return 'Remuneração';
      case RouteNames.relatorios:
        return 'Relatórios';
      case RouteNames.comparativoLotes:
        return 'Comparativo de lotes';
      case RouteNames.relatorioPesagens:
        return 'Relatório de pesagens';
      case RouteNames.relatorioMortalidade:
        return 'Relatório de mortalidade';
      case RouteNames.relatorioConversao:
        return 'Conversão alimentar';
      case RouteNames.relatorioConsumo:
        return 'Relatório de consumo';
      case RouteNames.iaAssistente:
        return 'Assistente de IA';
      case RouteNames.iaAnalise:
        return 'Análise com IA';
      case RouteNames.iotDashboard:
        return 'Sensores IoT';
      case RouteNames.iotHistorico:
        return 'Histórico dos sensores';
      case RouteNames.iotConfig:
        return 'Configuração de IoT';
      case RouteNames.clima:
        return 'Previsão do tempo';
      case RouteNames.mapaGalpoes:
        return 'Mapa de galpões';
      case RouteNames.painel:
        return 'Painel e comparativo';
      case RouteNames.granjaList:
        return 'Granjas';
      case RouteNames.configuracoes:
        return 'Configurações';
      case RouteNames.editarPerfil:
        return 'Editar perfil';
      case RouteNames.preferenciasNotificacao:
        return 'Preferências de notificação';
      case RouteNames.notificacoes:
        return 'Notificações';
      case RouteNames.produtores:
        return 'Produtores';
      case RouteNames.novoLote:
        return 'Alojamento';
      case RouteNames.loteDetail:
        return 'Detalhe do lote';
      case RouteNames.novaPesagem:
        return 'Nova pesagem';
      case RouteNames.novaMortalidade:
        return 'Registrar mortalidade';
      case RouteNames.novoRecebimento:
        return 'Receber ração';
      case RouteNames.novoConsumo:
        return 'Consumo de ração';
      case RouteNames.novoConsumoAgua:
        return 'Consumo de água';
      case RouteNames.finalizarLote:
        return 'Finalizar lote';
      case RouteNames.fotoAnotacao:
        return 'Foto de anotação';
      case RouteNames.visitaTecnica:
        return 'Visita técnica';
      case RouteNames.chat:
        return 'Conversa';
      case RouteNames.novaVacinacao:
        return 'Nova vacinação';
      case RouteNames.novoMedicamento:
        return 'Novo medicamento';
      case RouteNames.novoVisitante:
        return 'Registrar visitante';
      case RouteNames.novoCusto:
        return 'Novo custo';
      case RouteNames.galpaoDetalhe:
        return 'Detalhe do galpão';
      case RouteNames.granjaDetail:
        return 'Detalhe da granja';
      case RouteNames.granjaForm:
        return 'Nova granja';
      case RouteNames.granjaFormEdit:
        return 'Editar granja';
      default:
        return tituloOperacional(routeName) ??
            tituloConta(routeName) ??
            GranjexMarca.nome;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Titulo dinamico — recebido diretamente do ShellRoute builder.
    final title = routeName.isNotEmpty
        ? _titleForRoute(routeName)
        : GranjexMarca.nome;

    // Badge de alertas
    int alertCount = 0;
    try {
      alertCount = ref.watch(alertasCountProvider);
    } catch (_) {
      // Provider chain nao pronta.
    }

    // Na tela inicial a barra leva o símbolo da marca junto do nome.
    final marca = title == GranjexMarca.nome;

    // Tela aberta por cima de outra (push): seta de voltar no lugar do menu.
    // O shell tem navegador próprio, então o AppBar não percebe sozinho.
    // Tela interna aberta direto (link, recarga da página) não tem pilha,
    // mas continua sendo subpágina: a seta leva à tela-pai pelo endereço.
    bool podeVoltar = false;
    String? pai;
    try {
      final router = GoRouter.of(context);
      podeVoltar =
          temTelaEmpilhada(router.routerDelegate.currentConfiguration);
      if (!podeVoltar && !_raizes.contains(routeName)) {
        pai = rotaPai(router);
      }
    } catch (_) {
      // Fora de um GoRouter (testes de widget): fica o menu.
    }

    return Scaffold(
      appBar: AppBar(
        leading: podeVoltar || pai != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Voltar',
                onPressed: () => podeVoltar ? context.pop() : context.go(pai!),
              )
            : null,
        title: marca
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const GranjexLogo(
                    tipo: GranjexLogoTipo.simboloPequeno,
                    negativo: true,
                    altura: 26,
                  ),
                  const SizedBox(width: 10),
                  Text(title),
                ],
              )
            : Text(title),
        actions: [_NotificationBell(alertCount: alertCount)],
      ),
      drawer: const _AppDrawer(),
      // Avisos de cobrança: 402 (escrita bloqueada / limite de galpões) e
      // banner da situação do plano em todas as telas autenticadas.
      // Android 15 desenha de ponta a ponta: o SafeArea recorta a barra de
      // navegação/gestos para TODAS as telas do shell (botão +, Salvar fixo
      // no rodapé, fim das listas). O topo já é da AppBar.
      body: SafeArea(
        key: const Key('app_shell_area_segura'),
        top: false,
        child: CobrancaListener(
          child: Column(
            children: [
              PlanoBanner(esconder: routeName == RouteNames.meuPlano),
              Expanded(child: _LarguraDaTela(largura: larguraMaxima(routeName), child: child)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sino de notificacao com badge.
/// Separado como StatelessWidget para evitar estado no AppShell.
class _NotificationBell extends StatelessWidget {
  const _NotificationBell({required this.alertCount});

  final int alertCount;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        IconButton(
          icon: const Icon(Icons.notifications_outlined),
          tooltip: 'Notificações',
          onPressed: () => context.goNamed(RouteNames.notificacoes),
        ),
        if (alertCount > 0)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.all(2),
              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
              decoration: BoxDecoration(
                color: AppColors.danger,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                alertCount > 99 ? '99+' : '$alertCount',
                style: const TextStyle(
                  color: AppColors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  height: 1,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}

/// Drawer principal do app.
///
/// Usa [ConsumerWidget] para ter seu proprio [WidgetRef] e funcionar
/// corretamente quando renderizado no overlay do Scaffold.
class _AppDrawer extends ConsumerWidget {
  const _AppDrawer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Proteger leitura do auth state
    String userName = 'Usuário';
    String userEmail = '';
    String userInitial = 'U';
    String userTipo = 'produtor';

    try {
      final authState = ref.watch(authNotifierProvider);
      final user = authState.user;
      if (user != null) {
        userName = user.nome.isNotEmpty ? user.nome : 'Usuário';
        userEmail = user.login;
        userTipo = user.tipo;
        if (user.nome.isNotEmpty) {
          userInitial = user.nome[0].toUpperCase();
        }
      }
    } catch (_) {
      // Auth state indisponivel.
    }

    final isTecnico = userTipo == 'tecnico';
    final escritaBloqueada = ref.watch(estadoContaBannerProvider).valueOrNull?.escritaLiberada == false;
    final tipoLabel = isTecnico ? 'Técnico' : 'Produtor';
    final organizacoes =
        ref.watch(perfilContaProvider).valueOrNull?.organizacoes ??
        const <OrganizacaoResumo>[];

    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.primary, AppColors.primaryDark],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: AppColors.white.withAlpha(51),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.white,
                    child: Text(
                      userInitial,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        userName,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppColors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.white.withAlpha(51),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        tipoLabel,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
                if (userEmail.isNotEmpty)
                  Text(
                    userEmail,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.white.withAlpha(217),
                    ),
                  ),
              ],
            ),
          ),

          _DrawerItem(
            icon: Icons.home_outlined,
            label: 'Início',
            onTap: () => _navigate(context, RouteNames.home),
          ),

          // Grupos recolhidos (árvore): o menu sempre abre encolhido.
          _DrawerGroup(
            icon: isTecnico
                ? Icons.assignment_ind_outlined
                : Icons.today_outlined,
            label: isTecnico ? 'Painel técnico' : 'Tarefas do dia',
            children: [
              if (isTecnico)
                _DrawerItem(
                  icon: Icons.people_outlined,
                  label: 'Produtores',
                  onTap: () => _navigate(context, RouteNames.produtores),
                ),

              _DrawerItem(
                icon: Icons.agriculture_outlined,
                label: 'Granjas',
                onTap: () => _navigate(context, RouteNames.granjaList),
              ),
              _DrawerItem(
                icon: Icons.checklist_outlined,
                label: 'Checklist diário',
                onTap: () => _navigate(context, RouteNames.checklist),
              ),

              if (!isTecnico && !escritaBloqueada)
                _DrawerItem(
                  icon: Icons.inventory_2_outlined,
                  label: 'Novo lote',
                  onTap: () => _navigate(context, RouteNames.novoLote),
                ),

              _DrawerItem(
                icon: Icons.notifications_outlined,
                label: 'Notificações',
                onTap: () => _navigate(context, RouteNames.notificacoes),
              ),
            ],
          ),

          _DrawerGroup(
            icon: Icons.sensors_outlined,
            label: 'Monitoramento',
            children: [
              _DrawerItem(
                icon: Icons.sensors_outlined,
                label: 'Sensores IoT',
                onTap: () => _navigate(context, RouteNames.iotDashboard),
              ),
              _DrawerItem(
                icon: Icons.settings_input_antenna_outlined,
                label: 'Configuração de IoT',
                onTap: () => _navigate(context, RouteNames.iotConfig),
              ),
              _DrawerItem(
                icon: Icons.cloud_outlined,
                label: 'Clima',
                onTap: () => _navigate(context, RouteNames.clima),
              ),
              _DrawerItem(
                icon: Icons.map_outlined,
                label: 'Mapa dos galpões',
                onTap: () => _navigate(context, RouteNames.mapaGalpoes),
              ),
            ],
          ),

          _DrawerGroup(
            icon: Icons.health_and_safety_outlined,
            label: 'Sanidade',
            children: [
              _DrawerItem(
                icon: Icons.vaccines_outlined,
                label: 'Vacinações',
                onTap: () => _navigate(context, RouteNames.vacinacoes),
              ),
              _DrawerItem(
                icon: Icons.medication_outlined,
                label: 'Medicamentos',
                onTap: () => _navigate(context, RouteNames.medicamentos),
              ),
              _DrawerItem(
                icon: Icons.badge_outlined,
                label: 'Visitantes',
                onTap: () => _navigate(context, RouteNames.visitantes),
              ),
              _DrawerItem(
                icon: Icons.event_available_outlined,
                label: 'Vacinas programadas',
                onTap: () => _navigate(context, RouteNames.vacinasProgramadas),
              ),
              _DrawerItem(
                icon: Icons.local_shipping_outlined,
                label: 'GTA',
                onTap: () => _navigate(context, RouteNames.gta),
              ),
              _DrawerItem(
                icon: Icons.fact_check_outlined,
                label: 'Biosseguridade',
                onTap: () => _navigate(context, RouteNames.biosseguridade),
              ),
              _DrawerItem(
                icon: Icons.verified_outlined,
                label: 'Trilha de auditoria',
                onTap: () => _navigate(context, RouteNames.trilhaAuditoria),
              ),
            ],
          ),

          _DrawerGroup(
            icon: Icons.handyman_outlined,
            label: 'Operacional',
            children: [
              _DrawerItem(
                icon: Icons.task_alt_outlined,
                label: 'Tarefas',
                onTap: () => _navigate(context, RouteNames.tarefas),
              ),
              _DrawerItem(
                icon: Icons.water_drop_outlined,
                label: "Cloro e caixa d'água",
                onTap: () => _navigate(context, RouteNames.agua),
              ),
              _DrawerItem(
                icon: Icons.pest_control_rodent_outlined,
                label: 'Pragas e roedores',
                onTap: () => _navigate(context, RouteNames.pragas),
              ),
              _DrawerItem(
                icon: Icons.timeline,
                label: 'Linha do tempo do lote',
                onTap: () => _navigate(context, RouteNames.linhaDoTempo),
              ),
              _DrawerItem(
                icon: Icons.local_shipping_outlined,
                label: 'Romaneio de entrega',
                onTap: () => _navigate(context, RouteNames.romaneio),
              ),
              _DrawerItem(
                icon: Icons.calculate_outlined,
                label: 'Simulador do lote',
                onTap: () => _navigate(context, RouteNames.simulador),
              ),
              _DrawerItem(
                icon: Icons.account_balance_wallet_outlined,
                label: 'Caixa da propriedade',
                onTap: () => _navigate(context, RouteNames.caixa),
              ),
              _DrawerItem(
                icon: Icons.receipt_long_outlined,
                label: 'Notas fiscais',
                onTap: () => _navigate(context, RouteNames.notasFiscais),
              ),
              _DrawerItem(
                icon: Icons.cleaning_services_outlined,
                label: 'Ciclo do galpão',
                onTap: () => _navigate(context, RouteNames.cicloGalpao),
              ),
              _DrawerItem(
                icon: Icons.mic_none,
                label: 'Registro por voz',
                onTap: () => _navigate(context, RouteNames.registroVoz),
              ),
              _DrawerItem(
                icon: Icons.picture_as_pdf_outlined,
                label: 'Auditoria sanitária (PDF)',
                onTap: () => _navigate(context, RouteNames.auditoriaSanitaria),
              ),
              _DrawerItem(
                icon: Icons.groups_outlined,
                label: 'Equipe',
                onTap: () => _navigate(context, RouteNames.equipe),
              ),
              _DrawerItem(
                icon: Icons.tablet_android,
                label: 'Tablets e PIN',
                onTap: () => _navigate(context, RouteNames.terminaisAdmin),
              ),
            ],
          ),

          _DrawerGroup(
            icon: Icons.insights_outlined,
            label: 'Análise',
            children: [
              _DrawerItem(
                icon: Icons.dashboard_outlined,
                label: 'Painel e comparativo',
                onTap: () => _navigate(context, RouteNames.painel),
              ),
              _DrawerItem(
                icon: Icons.bar_chart_outlined,
                label: 'Relatórios',
                onTap: () => _navigate(context, RouteNames.relatorios),
              ),
              _DrawerItem(
                icon: Icons.smart_toy_outlined,
                label: 'Assistente de IA',
                onTap: () => _navigate(context, RouteNames.iaAssistente),
              ),
              _DrawerItem(
                icon: Icons.attach_money_outlined,
                label: 'Financeiro',
                onTap: () => _navigate(context, RouteNames.financeiroResumo),
              ),
              if (userTipo == 'admin')
                _DrawerItem(
                  icon: Icons.hub_outlined,
                  label: 'Provedores de IA',
                  onTap: () => _navigate(context, RouteNames.adminIA),
                ),
            ],
          ),

          ..._itensConta(context, userTipo, organizacoes),

          if (userTipo == 'admin')
            _DrawerGroup(
              icon: Icons.admin_panel_settings_outlined,
              label: 'Administração',
              children: [
                _DrawerItem(
                  icon: Icons.sell_outlined,
                  label: 'Planos',
                  onTap: () => _navigate(context, RouteNames.adminPlanos),
                ),
                _DrawerItem(
                  icon: Icons.receipt_long_outlined,
                  label: 'Assinaturas',
                  onTap: () => _navigate(context, RouteNames.adminAssinaturas),
                ),
                _DrawerItem(
                  icon: Icons.apartment_outlined,
                  label: 'Organizações',
                  onTap: () => _navigate(context, RouteNames.adminOrganizacoes),
                ),
                _DrawerItem(
                  icon: Icons.tune_outlined,
                  label: 'Parâmetros de cobrança',
                  onTap: () => _navigate(context, RouteNames.adminCobranca),
                ),
              ],
            ),

          const Divider(),

          _DrawerItem(
            icon: Icons.chat_outlined,
            label: 'Mensagens',
            onTap: () => _navigate(context, RouteNames.chatList),
          ),
          // Ajuda (D143): tela fora do shell, empilhada (seta de voltar própria).
          _DrawerItem(
            icon: Icons.help_outline,
            label: 'Ajuda',
            onTap: () {
              Navigator.of(context).pop(); // fecha drawer
              context.pushNamed(RouteNames.ajuda);
            },
          ),

          const Divider(),

          // ── Configuracoes & Sair ────────────────────────────────────
          _DrawerItem(
            icon: Icons.settings_outlined,
            label: 'Configurações',
            onTap: () => _navigate(context, RouteNames.configuracoes),
          ),
          _DrawerItem(
            icon: Icons.privacy_tip_outlined,
            label: 'Privacidade',
            onTap: () => _navigate(context, RouteNames.privacidade),
          ),
          _DrawerItem(
            icon: Icons.logout,
            label: 'Sair',
            iconColor: AppColors.danger,
            onTap: () => _handleLogout(context, ref),
          ),
        ],
      ),
    );
  }

  void _navigate(
    BuildContext context,
    String routeName, {
    Map<String, String> params = const {},
  }) {
    Navigator.of(context).pop(); // fecha drawer
    context.goNamed(routeName, pathParameters: params);
  }

  /// Itens de conta/cobrança por perfil: produtor vê o plano; técnico vê
  /// cooperados, patrocínios e faturas; membros de organização veem a
  /// organização. Admin e terminal não têm conta própria.
  List<Widget> _itensConta(
    BuildContext context,
    String tipo,
    List<OrganizacaoResumo> organizacoes,
  ) {
    final itens = <Widget>[
      if (tipo == 'produtor')
        _DrawerItem(
          icon: Icons.workspace_premium_outlined,
          label: 'Meu plano e faturas',
          onTap: () => _navigate(context, RouteNames.meuPlano),
        ),
      if (tipo == 'tecnico') ...[
        _DrawerItem(
          icon: Icons.group_add_outlined,
          label: 'Cooperados',
          onTap: () => _navigate(context, RouteNames.cooperados),
        ),
        _DrawerItem(
          icon: Icons.volunteer_activism_outlined,
          label: 'Patrocínios',
          onTap: () => _navigate(context, RouteNames.patrocinios),
        ),
        _DrawerItem(
          icon: Icons.receipt_outlined,
          label: 'Faturas',
          onTap: () => _navigate(context, RouteNames.meuPlano),
        ),
      ],
      for (final o in organizacoes)
        _DrawerItem(
          icon: Icons.apartment_outlined,
          label: o.nome.isEmpty ? 'Organização' : o.nome,
          onTap: () => _navigate(
            context,
            RouteNames.organizacao,
            params: {'orgId': o.id},
          ),
        ),
    ];
    if (itens.isEmpty) return const [];
    return [
      _DrawerGroup(
        icon: Icons.account_circle_outlined,
        label: 'Conta e cobrança',
        children: itens,
      ),
    ];
  }

  void _handleLogout(BuildContext context, WidgetRef ref) {
    // Contexto estavel (o do drawer some ao fechar).
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop(); // fecha drawer
    // Tenta enviar as pendencias; descarte so com confirmacao explicita (D32).
    sairComPendencias(rootContext, ref);
  }
}

/// Grupo recolhível do menu (árvore). Sempre começa encolhido: o drawer é
/// reconstruído a cada abertura, então nenhum grupo fica aberto da vez anterior.
class _DrawerGroup extends StatelessWidget {
  const _DrawerGroup({
    required this.icon,
    required this.label,
    required this.children,
  });

  final IconData icon;
  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: ValueKey<String>('menu_grupo_$label'),
        initiallyExpanded: false,
        maintainState: false,
        leading: Icon(icon, color: AppColors.primary),
        title: Text(
          label,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.gray900,
          ),
        ),
        // Aberto, o grupo ganha um fundo leve da marca: os itens ficam juntos
        // do título e o fim do grupo fica claro.
        backgroundColor: AppColors.primary.withAlpha(13),
        iconColor: AppColors.primary,
        collapsedIconColor: AppColors.gray500,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
        childrenPadding: const EdgeInsets.only(left: 16, bottom: 4),
        dense: true,
        children: children,
      ),
    );
  }
}

/// Item individual do drawer.
class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, size: 22, color: iconColor ?? AppColors.gray700),
      title: Text(
        label,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: AppColors.gray800,
        ),
      ),
      onTap: onTap,
      dense: true,
      visualDensity: const VisualDensity(vertical: -1),
    );
  }
}

/// Centraliza o conteúdo numa coluna de no máximo [largura] (null: livre).
/// Usa margens laterais em vez de Center para manter as restrições justas
/// que o navegador interno espera.
class _LarguraDaTela extends StatelessWidget {
  const _LarguraDaTela({required this.largura, required this.child});

  final double? largura;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final max = largura;
    if (max == null) return child;
    return LayoutBuilder(
      builder: (context, c) {
        final sobra = c.maxWidth - max;
        if (sobra <= 0) return child;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: sobra / 2),
          child: child,
        );
      },
    );
  }
}
