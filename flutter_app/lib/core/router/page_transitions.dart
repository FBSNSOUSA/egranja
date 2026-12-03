import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../config/app_config.dart';

/// Builds a [CustomTransitionPage] with a combined fade + slight slide-from-right
/// transition. Used by [GoRouter] routes for smooth navigation.
///
/// The slide offset starts at 0.1 (10% from the right) and fades in
/// simultaneously over 300ms with an [Curves.easeInOut] curve.
/// Com `--dart-define=E2E=true` a transição é instantânea ([AppConfig]).
CustomTransitionPage<void> buildFadeSlideTransition({
  required GoRouterState state,
  required Widget child,
}) {
  final duration = AppConfig.disableAnimations
      ? Duration.zero
      : const Duration(milliseconds: 300);
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeInOut,
      );

      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
