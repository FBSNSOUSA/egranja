import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/features/ajuda/presentation/ajuda_screen.dart';
import 'package:egranja_flutter/features/ajuda/presentation/manual_screen.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos_screen.dart';

/// Ajuda, manual e primeiros passos (D143). Fora do shell: cada tela tem a
/// própria barra com a seta de voltar e cuida da área segura do Android.
List<RouteBase> ajudaRoutes() => [
  GoRoute(path: '/ajuda', name: RouteNames.ajuda, builder: (context, state) => const AjudaScreen()),
  GoRoute(path: '/ajuda/manual', name: RouteNames.manual, builder: (context, state) => const ManualScreen()),
  GoRoute(
    path: '/primeiros-passos',
    name: RouteNames.primeirosPassos,
    builder: (context, state) => const PrimeirosPassosScreen(),
  ),
];
