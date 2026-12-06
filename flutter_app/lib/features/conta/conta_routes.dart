import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/page_transitions.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_assinaturas_screen.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_organizacoes_screen.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_parametros_screen.dart';
import 'package:egranja_flutter/features/admin_cobranca/presentation/screens/admin_planos_screen.dart';
import 'package:egranja_flutter/features/auth/presentation/screens/aceitar_convite_screen.dart';
import 'package:egranja_flutter/features/cooperados/presentation/screens/cooperados_screen.dart';
import 'package:egranja_flutter/features/cooperados/presentation/screens/novo_cooperado_screen.dart';
import 'package:egranja_flutter/features/organizacao/presentation/screens/organizacao_screen.dart';

import 'presentation/screens/fatura_detalhe_screen.dart';
import 'presentation/screens/meu_plano_screen.dart';
import 'presentation/widgets/patrocinios_view.dart';

/// Convite público (fora do shell, sem menu).
List<RouteBase> contaRoutesPublicas() => [
      GoRoute(
        path: '/convite/:token',
        name: RouteNames.aceitarConvite,
        builder: (context, state) => TemaCompacto(child: AceitarConviteScreen(token: state.pathParameters['token'] ?? '')),
      ),
    ];

GoRoute _rota(String path, String name, Widget Function(GoRouterState s) tela) => GoRoute(
      path: path,
      name: name,
      pageBuilder: (context, state) => buildFadeSlideTransition(state: state, child: TemaCompacto(child: tela(state))),
    );

/// Conta, cobrança, cooperados, organizações e administração (dentro do shell).
List<RouteBase> contaRoutes() => [
      _rota('/conta/plano', RouteNames.meuPlano, (_) => const MeuPlanoScreen()),
      _rota('/conta/faturas/:faturaId', RouteNames.faturaDetalhe,
          (s) => FaturaDetalheScreen(faturaId: s.pathParameters['faturaId'] ?? '')),
      _rota('/tecnico/cooperados', RouteNames.cooperados, (_) => const CooperadosScreen()),
      _rota('/tecnico/cooperados/novo', RouteNames.novoCooperado, (_) => const NovoCooperadoScreen()),
      _rota(
        '/tecnico/patrocinios',
        RouteNames.patrocinios,
        (_) => const ColoredBox(color: GranjexCores.papel, child: PatrociniosView(base: '/tecnico/patrocinios')),
      ),
      _rota('/organizacao/:orgId', RouteNames.organizacao,
          (s) => OrganizacaoScreen(organizacaoId: s.pathParameters['orgId'] ?? '')),
      _rota('/admin/planos', RouteNames.adminPlanos, (_) => const AdminPlanosScreen()),
      _rota('/admin/assinaturas', RouteNames.adminAssinaturas, (_) => const AdminAssinaturasScreen()),
      _rota('/admin/organizacoes', RouteNames.adminOrganizacoes, (_) => const AdminOrganizacoesScreen()),
      _rota('/admin/cobranca', RouteNames.adminCobranca, (_) => const AdminParametrosScreen()),
    ];

/// Título da AppBar do shell para as rotas acima (ou `null`).
String? tituloConta(String routeName) => switch (routeName) {
      RouteNames.meuPlano => 'Meu plano e faturas',
      RouteNames.faturaDetalhe => 'Fatura',
      RouteNames.cooperados => 'Cooperados',
      RouteNames.novoCooperado => 'Novo cooperado',
      RouteNames.patrocinios => 'Patrocínios',
      RouteNames.organizacao => 'Organização',
      RouteNames.adminPlanos => 'Planos',
      RouteNames.adminAssinaturas => 'Assinaturas',
      RouteNames.adminOrganizacoes => 'Organizações',
      RouteNames.adminCobranca => 'Parâmetros de cobrança',
      _ => null,
    };
