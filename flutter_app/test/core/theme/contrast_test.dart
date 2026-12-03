import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/offline_indicator.dart';

/// Razao de contraste WCAG 2.x entre duas cores opacas.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('Contraste do banner de conectividade [UX-006]', () {
    test('texto branco sobre offline >= 4,5:1', () {
      expect(contrastRatio(AppColors.onOffline, AppColors.offline),
          greaterThanOrEqualTo(4.5));
    });

    test('texto branco sobre syncing >= 4,5:1', () {
      expect(contrastRatio(AppColors.white, AppColors.syncing),
          greaterThanOrEqualTo(4.5));
    });

    test('a cor antiga reprovaria (sanidade do calculo)', () {
      expect(contrastRatio(Colors.white, const Color(0xFFEF6C00)),
          lessThan(4.5));
    });

    testWidgets('banner offline usa cores opacas que passam no AA',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          connectivityProvider.overrideWith((ref) => Stream.value(false)),
          syncProvider.overrideWith((_) => SyncNotifier(null)),
        ],
        child: const MaterialApp(home: Scaffold(body: OfflineIndicator())),
      ));
      await tester.pumpAndSettle();

      final material = tester.widget<Material>(find
          .ancestor(
              of: find.text('Sem conexão com a internet'),
              matching: find.byType(Material))
          .first);
      final background = material.color!;

      for (final text in tester.widgetList<Text>(find.descendant(
          of: find.byType(OfflineIndicator), matching: find.byType(Text)))) {
        final color = text.style!.color!;
        expect(color.a, 1.0, reason: 'texto sem transparencia');
        expect(contrastRatio(color, background), greaterThanOrEqualTo(4.5),
            reason: '"${text.data}"');
      }
      // Nao promete sincronizar o que nao foi salvo.
      expect(find.textContaining('sincronizados'), findsNothing);
    });
  });
}
