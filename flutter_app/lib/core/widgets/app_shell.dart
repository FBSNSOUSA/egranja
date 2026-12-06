import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/notifications/presentation/providers/alertas_provider.dart';
import '../../features/conta/conta_routes.dart' show tituloConta;
import '../../features/conta/domain/conta_models.dart' show OrganizacaoResumo;
import '../../features/conta/presentation/providers/conta_providers.dart';
import '../../features/conta/presentation/widgets/cobranca_shell.dart';
import '../../features/operacional/operacional_routes.dart' show tituloOperacional;
import '../router/route_names.dart';
import '../sync/logout_flow.dart';
import '../theme/app_colors.dart';

/// Shell principal do app: Scaffold com AppBar + Drawer.
///
/// Usado como wrapper do [ShellRoute] do GoRouter para manter o Drawer
/// persistente em todas as telas autenticadas.
class AppShell extends ConsumerWidget {
  const AppShell({
    super.key,
    required this.child,
    this.routeName = '',
  });

  final Widget child;
  final String routeName;

  /// Retorna o titulo da AppBar baseado na rota atual.
  static String _titleForRoute(String routeName) {
    switch (routeName) {
      case RouteNames.home:
        return 'eGranja';
      case RouteNames.checklist:
        return 'Checklist Diario';
      case RouteNames.chatList:
        return 'Mensagens';
      case RouteNames.vacinacoes:
        return 'Vacinacoes';
      case RouteNames.medicamentos:
        return 'Medicamentos';
      case RouteNames.visitantes:
        return 'Visitantes';
      case RouteNames.gta:
        return 'GTA';
      case RouteNames.vacinasProgramadas:
        return 'Vacinas Programadas';
      case RouteNames.biosseguridade:
        return 'Biosseguridade';
      case RouteNames.trilhaAuditoria:
        return 'Trilha de Auditoria';
      case RouteNames.privacidade:
        return 'Privacidade';
      case RouteNames.meusDados:
        return 'Meus Dados';
      case RouteNames.financeiroResumo:
        return 'Financeiro';
      case RouteNames.custos:
        return 'Custos';
      case RouteNames.remuneracao:
        return 'Remuneracao';
      case RouteNames.relatorios:
        return 'Relatorios';
      case RouteNames.comparativoLotes:
        return 'Comparativo de Lotes';
      case RouteNames.relatorioPesagens:
        return 'Relatorio de Pesagens';
      case RouteNames.relatorioMortalidade:
        return 'Relatorio de Mortalidade';
      case RouteNames.relatorioConversao:
        return 'Conversao Alimentar';
      case RouteNames.relatorioConsumo:
        return 'Relatorio de Consumo';
      case RouteNames.iaAssistente:
        return 'Assistente IA';
      case RouteNames.iaAnalise:
        return 'Analise IA';
      case RouteNames.iotDashboard:
        return 'Sensores IoT';
      case RouteNames.iotHistorico:
        return 'Historico Sensores';
      case RouteNames.iotConfig:
        return 'Configuracao IoT';
      case RouteNames.clima:
        return 'Previsao do Tempo';
      case RouteNames.mapaGalpoes:
        return 'Mapa de Galpões';
      case RouteNames.painel:
        return 'Painel e Comparativo';
      case RouteNames.granjaList:
        return 'Granjas';
      case RouteNames.configuracoes:
        return 'Configuracoes';
      case RouteNames.editarPerfil:
        return 'Editar Perfil';
      case RouteNames.preferenciasNotificacao:
        return 'Preferencias de notificacao';
      case RouteNames.notificacoes:
        return 'Alertas';
      case RouteNames.produtores:
        return 'Produtores';
      case RouteNames.novoLote:
        return 'Novo Lote';
      case RouteNames.loteDetail:
        return 'Detalhe do Lote';
      case RouteNames.novaPesagem:
        return 'Nova Pesagem';
      case RouteNames.novaMortalidade:
        return 'Nova Mortalidade';
      case RouteNames.novoRecebimento:
        return 'Novo Recebimento';
      case RouteNames.novoConsumo:
        return 'Consumo de Racao';
      case RouteNames.novoConsumoAgua:
        return 'Consumo de Agua';
      case RouteNames.finalizarLote:
        return 'Finalizar Lote';
      case RouteNames.chat:
        return 'Chat';
      case RouteNames.novaVacinacao:
        return 'Nova Vacinacao';
      case RouteNames.novoMedicamento:
        return 'Novo Medicamento';
      case RouteNames.novoVisitante:
        return 'Registrar Visitante';
      case RouteNames.novoCusto:
        return 'Novo Custo';
      case RouteNames.galpaoDetalhe:
        return 'Detalhe do Galpao';
      case RouteNames.granjaDetail:
        return 'Detalhe da Granja';
      case RouteNames.granjaForm:
        return 'Nova Granja';
      case RouteNames.granjaFormEdit:
        return 'Editar Granja';
      default:
        return tituloOperacional(routeName) ?? tituloConta(routeName) ?? 'eGranja';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Titulo dinamico — recebido diretamente do ShellRoute builder.
    final title = routeName.isNotEmpty ? _titleForRoute(routeName) : 'eGranja';

    // Badge de alertas
    int alertCount = 0;
    try {
      alertCount = ref.watch(alertasCountProvider);
    } catch (_) {
      // Provider chain nao pronta.
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          _NotificationBell(alertCount: alertCount),
        ],
      ),
      drawer: const _AppDrawer(),
      // Avisos de cobrança: 402 (escrita bloqueada / limite de galpões) e
      // banner da situação do plano em todas as telas autenticadas.
      body: CobrancaListener(
        child: Column(
          children: [
            PlanoBanner(esconder: routeName == RouteNames.meuPlano),
            Expanded(child: child),
          ],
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
          tooltip: 'Notificacoes',
          onPressed: () => context.goNamed(RouteNames.notificacoes),
        ),
        if (alertCount > 0)
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              padding: const EdgeInsets.all(2),
              constraints: const BoxConstraints(
                minWidth: 18,
                minHeight: 18,
              ),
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
    String userName = 'Usuario';
    String userEmail = '';
    String userInitial = 'U';
    String userTipo = 'produtor';

    try {
      final authState = ref.watch(authNotifierProvider);
      final user = authState.user;
      if (user != null) {
        userName = user.nome.isNotEmpty ? user.nome : 'Usuario';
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
    final tipoLabel = isTecnico ? 'Tecnico' : 'Produtor';
    final organizacoes = ref.watch(perfilContaProvider).valueOrNull?.organizacoes ?? const <OrganizacaoResumo>[];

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
                        style:
                            Theme.of(context).textTheme.titleLarge?.copyWith(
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
                        style:
                            Theme.of(context).textTheme.labelSmall?.copyWith(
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

          // ── Tarefas Diarias ──────────────────────────────────────────
          _DrawerSectionHeader(
            label: isTecnico ? 'Painel Tecnico' : 'Tarefas Diarias',
          ),
          _DrawerItem(
            icon: Icons.home_outlined,
            label: 'Inicio',
            onTap: () => _navigate(context, RouteNames.home),
          ),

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
            label: 'Checklist Diario',
            onTap: () => _navigate(context, RouteNames.checklist),
          ),

          if (!isTecnico)
            _DrawerItem(
              icon: Icons.inventory_2_outlined,
              label: 'Novo Lote',
              onTap: () => _navigate(context, RouteNames.novoLote),
            ),

          _DrawerItem(
            icon: Icons.notifications_outlined,
            label: 'Alertas',
            onTap: () => _navigate(context, RouteNames.notificacoes),
          ),

          const Divider(),

          // ── Monitoramento ───────────────────────────────────────────
          _DrawerSectionHeader(label: 'Monitoramento'),
          _DrawerItem(
            icon: Icons.sensors_outlined,
            label: 'IoT Sensores',
            onTap: () => _navigate(context, RouteNames.iotDashboard),
          ),
          _DrawerItem(
            icon: Icons.settings_input_antenna_outlined,
            label: 'IoT Configuracao',
            onTap: () => _navigate(context, RouteNames.iotConfig),
          ),
          _DrawerItem(
            icon: Icons.cloud_outlined,
            label: 'Clima',
            onTap: () => _navigate(context, RouteNames.clima),
          ),
          _DrawerItem(
            icon: Icons.map_outlined,
            label: 'Mapa Galpoes',
            onTap: () => _navigate(context, RouteNames.mapaGalpoes),
          ),

          const Divider(),

          // ── Sanidade ────────────────────────────────────────────────
          _DrawerSectionHeader(label: 'Sanidade'),
          _DrawerItem(
            icon: Icons.vaccines_outlined,
            label: 'Vacinacoes',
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

          const Divider(),

          // ── Operacional (P3-D) ──────────────────────────────────────
          _DrawerSectionHeader(label: 'Operacional'),
          _DrawerItem(
            icon: Icons.task_alt_outlined,
            label: 'Tarefas',
            onTap: () => _navigate(context, RouteNames.tarefas),
          ),
          _DrawerItem(
            icon: Icons.water_drop_outlined,
            label: "Cloro e caixa d'agua",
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
            label: 'Ciclo do galpao',
            onTap: () => _navigate(context, RouteNames.cicloGalpao),
          ),
          _DrawerItem(
            icon: Icons.mic_none,
            label: 'Registro por voz',
            onTap: () => _navigate(context, RouteNames.registroVoz),
          ),
          _DrawerItem(
            icon: Icons.picture_as_pdf_outlined,
            label: 'Auditoria sanitaria (PDF)',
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

          const Divider(),

          // ── Analise & Relatorios ────────────────────────────────────
          _DrawerSectionHeader(label: 'Analise'),
          _DrawerItem(
            icon: Icons.dashboard_outlined,
            label: 'Painel e Comparativo',
            onTap: () => _navigate(context, RouteNames.painel),
          ),
          _DrawerItem(
            icon: Icons.bar_chart_outlined,
            label: 'Relatorios',
            onTap: () => _navigate(context, RouteNames.relatorios),
          ),
          _DrawerItem(
            icon: Icons.smart_toy_outlined,
            label: 'IA Assistente',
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

          const Divider(),

          // ── Conta e cobrança ────────────────────────────────────────
          ..._itensConta(context, userTipo, organizacoes),

          // ── Administração da cobrança (só admin) ────────────────────
          if (userTipo == 'admin') ...[
            const _DrawerSectionHeader(label: 'Administração'),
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
            const Divider(),
          ],

          // ── Comunicacao ─────────────────────────────────────────────
          _DrawerItem(
            icon: Icons.chat_outlined,
            label: 'Mensagens',
            onTap: () => _navigate(context, RouteNames.chatList),
          ),

          const Divider(),

          // ── Configuracoes & Sair ────────────────────────────────────
          _DrawerItem(
            icon: Icons.settings_outlined,
            label: 'Configuracoes',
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

  void _navigate(BuildContext context, String routeName, {Map<String, String> params = const {}}) {
    Navigator.of(context).pop(); // fecha drawer
    context.goNamed(routeName, pathParameters: params);
  }

  /// Itens de conta/cobrança por perfil: produtor vê o plano; técnico vê
  /// cooperados, patrocínios e faturas; membros de organização veem a
  /// organização. Admin e terminal não têm conta própria.
  List<Widget> _itensConta(BuildContext context, String tipo, List<OrganizacaoResumo> organizacoes) {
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
          onTap: () => _navigate(context, RouteNames.organizacao, params: {'orgId': o.id}),
        ),
    ];
    if (itens.isEmpty) return const [];
    return [const _DrawerSectionHeader(label: 'Conta e cobrança'), ...itens, const Divider()];
  }

  void _handleLogout(BuildContext context, WidgetRef ref) {
    // Contexto estavel (o do drawer some ao fechar).
    final rootContext = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop(); // fecha drawer
    // Tenta enviar as pendencias; descarte so com confirmacao explicita (D32).
    sairComPendencias(rootContext, ref);
  }
}

/// Cabecalho de secao no drawer.
class _DrawerSectionHeader extends StatelessWidget {
  const _DrawerSectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        label.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.gray500,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
              fontSize: 11,
            ),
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
      leading: Icon(icon, color: iconColor ?? AppColors.gray700),
      title: Text(label),
      onTap: onTap,
      dense: true,
    );
  }
}
