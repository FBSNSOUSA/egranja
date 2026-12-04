import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/page_transitions.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

import 'presentation/screens/terminal_registro_screen.dart';
import 'presentation/screens/terminal_screen.dart';

/// Tipo de usuário gravado na sessão aberta por PIN no tablet.
const String kTipoSessaoTerminal = 'terminal';

/// Rotas do modo terminal (L7), fora do shell: tela cheia, sem menu.
List<RouteBase> terminalRoutes() => [
      GoRoute(
        path: '/terminal',
        name: RouteNames.terminal,
        pageBuilder: (context, state) => buildFadeSlideTransition(state: state, child: const TerminalScreen()),
      ),
      GoRoute(
        path: '/terminal/registro',
        name: 'terminal-registro',
        pageBuilder: (context, state) => buildFadeSlideTransition(state: state, child: const TerminalRegistroScreen()),
      ),
    ];

/// Regra do terminal sobre o destino que o [RouteGuard] já calculou
/// ([destino]; `null` = seguir). Função pura, testável:
///
/// - sessão de terminal só enxerga `/terminal/*` (o app inteiro fica fora);
/// - sem sessão, `/terminal/registro` volta para o PIN, não para o login.
String? redirectTerminal({required AuthState auth, required String location, required String? destino}) {
  final autenticado = auth.status == AuthStatus.authenticated;
  final terminal = autenticado && auth.user?.tipo == kTipoSessaoTerminal;
  if (terminal) {
    return location == '/terminal/registro' ? null : '/terminal/registro';
  }
  if (location == '/terminal/registro') {
    if (!autenticado && destino != null && destino.startsWith('/splash')) return destino;
    return '/terminal';
  }
  return destino;
}
