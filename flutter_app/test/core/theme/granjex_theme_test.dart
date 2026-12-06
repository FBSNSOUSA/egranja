import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';

double _ratio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('Tema Granjex', () {
    final tema = AppTheme.lightTheme;

    test('usa as cores da marca (brand/tokens.json)', () {
      expect(tema.colorScheme.primary, const Color(0xFF1B6E3A));
      expect(tema.colorScheme.secondary, const Color(0xFFF2A51A));
      expect(tema.colorScheme.inverseSurface, const Color(0xFF0E3B21));
      expect(tema.colorScheme.onSecondaryContainer, const Color(0xFF8F4A00));
    });

    test('títulos em Barlow e texto em Inter', () {
      expect(tema.textTheme.headlineMedium?.fontFamily, 'Barlow');
      expect(tema.textTheme.titleLarge?.fontFamily, 'Barlow');
      expect(tema.textTheme.bodyMedium?.fontFamily, 'Inter');
      expect(tema.textTheme.bodyMedium?.fontSize, greaterThanOrEqualTo(16));
    });

    test('pares de contraste aprovados no manual', () {
      const c = GranjexCores.tinta;
      expect(_ratio(c, GranjexCores.papel), greaterThanOrEqualTo(7));
      expect(_ratio(GranjexCores.branco, GranjexCores.verdeCampo),
          greaterThanOrEqualTo(4.5));
      expect(_ratio(GranjexCores.cinzaTexto, GranjexCores.branco),
          greaterThanOrEqualTo(4.5));
      expect(_ratio(GranjexCores.ambarQueimado, GranjexCores.ambarClaro),
          greaterThanOrEqualTo(4.5));
      expect(_ratio(c, GranjexCores.ambarCampanula), greaterThanOrEqualTo(7));
      expect(_ratio(GranjexCores.cinzaBorda, GranjexCores.papel),
          greaterThanOrEqualTo(3));
    });

    test('âmbar campânula sobre branco é proibido para texto', () {
      expect(_ratio(GranjexCores.ambarCampanula, GranjexCores.branco),
          lessThan(3));
    });

    test('cada estado tem ícone e rótulo próprios', () {
      final icones = GranjexEstado.values.map((e) => e.icone).toSet();
      expect(icones.length, GranjexEstado.values.length);
      for (final e in GranjexEstado.values) {
        expect(e.rotulo, isNotEmpty);
      }
    });
  });
}
