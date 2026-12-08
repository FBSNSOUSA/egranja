import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/page_transitions.dart';
import 'package:egranja_flutter/core/router/route_names.dart';

import 'presentation/screens/agua_screen.dart';
import 'presentation/screens/auditoria_screen.dart';
import 'presentation/screens/ciclo_screen.dart';
import 'presentation/screens/terminais_admin_screen.dart';
import 'presentation/screens/voz_screen.dart';
import 'presentation/screens/caixa_screen.dart';
import 'presentation/screens/equipe_screen.dart';
import 'presentation/screens/linha_do_tempo_screen.dart';
import 'presentation/screens/nfe_screen.dart';
import 'presentation/screens/pragas_screen.dart';
import 'presentation/screens/romaneio_screen.dart';
import 'presentation/screens/simulador_screen.dart';
import 'presentation/screens/tarefas_screen.dart';

/// Rotas do operacional (P3-D), dentro do shell autenticado.
List<RouteBase> operacionalRoutes() => [
      GoRoute(
        path: '/operacional/agua',
        name: RouteNames.agua,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: AguaScreen(galpaoId: state.uri.queryParameters['galpaoId']),
        ),
      ),
      GoRoute(
        path: '/operacional/pragas',
        name: RouteNames.pragas,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: PragasScreen(galpaoId: state.uri.queryParameters['galpaoId']),
        ),
      ),
      GoRoute(
        path: '/operacional/tarefas',
        name: RouteNames.tarefas,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: TarefasScreen(granjaId: state.uri.queryParameters['granjaId']),
        ),
      ),
      GoRoute(
        path: '/operacional/simulador',
        name: RouteNames.simulador,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: SimuladorScreen(loteId: state.uri.queryParameters['loteId']),
        ),
      ),
      GoRoute(
        path: '/operacional/linha-do-tempo',
        name: RouteNames.linhaDoTempo,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: LinhaDoTempoScreen(loteId: state.uri.queryParameters['loteId']),
        ),
      ),
      GoRoute(
        path: '/operacional/caixa',
        name: RouteNames.caixa,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: CaixaScreen(granjaId: state.uri.queryParameters['granjaId']),
        ),
      ),
      GoRoute(
        path: '/operacional/notas',
        name: RouteNames.notasFiscais,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: NfeScreen(granjaId: state.uri.queryParameters['granjaId']),
        ),
      ),
      GoRoute(
        path: '/operacional/romaneio',
        name: RouteNames.romaneio,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: RomaneioScreen(loteId: state.uri.queryParameters['loteId']),
        ),
      ),
      GoRoute(
        path: '/operacional/equipe',
        name: RouteNames.equipe,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: EquipeScreen(granjaId: state.uri.queryParameters['granjaId']),
        ),
      ),
      GoRoute(
        path: '/operacional/ciclo',
        name: RouteNames.cicloGalpao,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: CicloScreen(galpaoId: state.uri.queryParameters['galpaoId']),
        ),
      ),
      GoRoute(
        path: '/operacional/auditoria',
        name: RouteNames.auditoriaSanitaria,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: AuditoriaScreen(granjaId: state.uri.queryParameters['granjaId']),
        ),
      ),
      GoRoute(
        path: '/operacional/terminais',
        name: RouteNames.terminaisAdmin,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: TerminaisAdminScreen(galpaoId: state.uri.queryParameters['galpaoId']),
        ),
      ),
      GoRoute(
        path: '/operacional/voz',
        name: RouteNames.registroVoz,
        pageBuilder: (context, state) => buildFadeSlideTransition(
          state: state,
          child: VozScreen(loteId: state.uri.queryParameters['loteId']),
        ),
      ),
    ];

/// Títulos da AppBar das rotas do operacional.
String? tituloOperacional(String routeName) => switch (routeName) {
      RouteNames.agua => "Cloro e caixa d'água",
      RouteNames.pragas => 'Pragas e roedores',
      RouteNames.tarefas => 'Tarefas',
      RouteNames.simulador => 'Simulador do lote',
      RouteNames.linhaDoTempo => 'Linha do tempo',
      RouteNames.caixa => 'Caixa da propriedade',
      RouteNames.notasFiscais => 'Notas fiscais',
      RouteNames.romaneio => 'Romaneio de entrega',
      RouteNames.equipe => 'Equipe',
      RouteNames.cicloGalpao => 'Ciclo do galpão',
      RouteNames.registroVoz => 'Registro por voz',
      RouteNames.auditoriaSanitaria => 'Auditoria sanitária',
      RouteNames.terminaisAdmin => 'Tablets e PIN',
      _ => null,
    };
