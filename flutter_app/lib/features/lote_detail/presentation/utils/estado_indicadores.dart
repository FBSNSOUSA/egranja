import 'dart:ui';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';

/// Converte a cor semântica de [CoresIndicadores]/[IndicatorColors] no
/// estado da marca (cor + ícone + texto). Os limiares continuam num lugar só:
/// aqui só se traduz verde/âmbar/vermelho em ok/atenção/crítico.
/// Sem referência (cor nula ou neutra) devolve `null`: o cartão não inventa
/// um julgamento.
GranjexEstado? estadoDaCor(Color? cor) {
  if (cor == null) return null;
  if (cor == AppColors.danger) return GranjexEstado.critico;
  if (cor == AppColors.warning) return GranjexEstado.atencao;
  if (cor == AppColors.success || cor == AppColors.iepExcelente) {
    return GranjexEstado.ok;
  }
  return null;
}

/// O pior estado da lista (crítico > atenção > ok); `null` se nenhum.
GranjexEstado? piorEstado(Iterable<GranjexEstado?> estados) {
  GranjexEstado? pior;
  for (final e in estados) {
    if (e == null || e == GranjexEstado.info) continue;
    if (e == GranjexEstado.critico) return e;
    if (e == GranjexEstado.atencao || pior == null) pior = e;
  }
  return pior;
}
