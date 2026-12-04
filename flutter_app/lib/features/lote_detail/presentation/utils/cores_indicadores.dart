import 'dart:ui';

import 'package:egranja_flutter/core/theme/app_colors.dart';

/// Cores semanticas dos indicadores do lote (P2-A).
///
/// DOM-017: a mortalidade ACUMULADA e colorida pela tabela 5.6 da semana
/// (o backend envia o limite em `mortalidade_aceitavel_pct`), nunca pelos
/// limiares diarios. DOM-020: o IEP usa a classificacao calculada no backend.
class CoresIndicadores {
  CoresIndicadores._();

  /// Mortalidade acumulada: verde ate o aceitavel da semana; laranja ate 25%
  /// acima; vermelho alem disso. Sem limite conhecido, usa 3% (alerta §4.10).
  static Color mortalidadeAcumulada(double pct, double? aceitavelPct) {
    final limite = (aceitavelPct != null && aceitavelPct > 0) ? aceitavelPct : 3.0;
    if (pct <= limite) return AppColors.success;
    if (pct <= limite * 1.25) return AppColors.warning;
    return AppColors.danger;
  }

  /// Mortalidade do dia: > 0,5% e critico (§4.10); acima de 0,3% atencao.
  static Color mortalidadeDia(double pctDia) {
    if (pctDia > 0.5) return AppColors.danger;
    if (pctDia > 0.3) return AppColors.warning;
    return AppColors.success;
  }

  /// IEP pela classificacao do backend (400 exato e "Bom").
  static Color? iep(String? classificacao) {
    switch (classificacao) {
      case 'Excelente':
        return AppColors.iepExcelente;
      case 'Bom':
        return AppColors.iepBom;
      case 'Regular':
        return AppColors.iepRegular;
      case 'Ruim':
        return AppColors.iepRuim;
    }
    return null;
  }

  /// Peso vs padrao pelo desvio: >= -5% verde; -5 a -10% laranja; < -10% vermelho
  /// (o alerta ALTA do backend dispara abaixo de 90% do padrao).
  static Color? desvioPeso(double? desvioPct) {
    if (desvioPct == null) return null;
    if (desvioPct >= -5) return AppColors.success;
    if (desvioPct >= -10) return AppColors.warning;
    return AppColors.danger;
  }

  /// CV da pesagem ave a ave: < 10% bom (§5.1), ate 12% atencao.
  static Color? cv(double? cvPct) {
    if (cvPct == null) return null;
    if (cvPct < 10) return AppColors.success;
    if (cvPct <= 12) return AppColors.warning;
    return AppColors.danger;
  }

  /// Relacao agua/racao: 1,6 a 2,0 (§4.10).
  static Color relacaoAguaRacao(double r) =>
      (r >= 1.6 && r <= 2.0) ? AppColors.success : AppColors.warning;

  /// Estoque de racao: < 2 dias critico (alerta ALTA), < 4 atencao.
  static Color? estoqueRacao(double? dias) {
    if (dias == null) return null;
    if (dias < 2) return AppColors.danger;
    if (dias < 4) return AppColors.warning;
    return null;
  }
}
