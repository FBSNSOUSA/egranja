import 'dart:ui';

import 'granjex_tokens.dart';

/// Paleta do app, ligada aos tokens da marca Granjex (`brand/tokens.json`).
///
/// Os nomes antigos continuam valendo para não espalhar mudança pelas telas,
/// mas todos apontam para [GranjexCores]. Regras da marca:
/// - âmbar campânula é destaque (barra, selo, FAB): nunca texto sobre branco;
///   para texto e ícone fino de alerta use [warning] (âmbar queimado);
/// - estado nunca só pela cor: sempre com ícone e texto (sol forte, daltonismo).
class AppColors {
  AppColors._();

  // ── Identidade visual ────────────────────────────────────────────────
  static const Color primary = GranjexCores.verdeCampo;
  static const Color primaryDark = GranjexCores.verdeMata;
  static const Color primaryLight = Color(0xFF4E9A66);

  static const Color secondary = GranjexCores.ambarCampanula;
  static const Color secondaryDark = GranjexCores.ambarQueimado;
  static const Color secondaryLight = GranjexCores.ambarClaro;

  static const Color tertiary = GranjexCores.info;
  static const Color tertiaryDark = Color(0xFF134A85);
  static const Color tertiaryLight = Color(0xFF5B8FCB);

  static const Color white = GranjexCores.branco;
  static const Color black = Color(0xFF000000);

  // ── Cores semânticas (indicadores zootécnicos) ───────────────────────
  static const Color success = GranjexCores.verdeCampo;
  static const Color successLight = GranjexCores.verdeBroto;
  static const Color warning = GranjexCores.ambarQueimado;
  static const Color warningLight = GranjexCores.ambarClaro;
  static const Color danger = GranjexCores.erro;
  static const Color dangerLight = GranjexCores.erroFundo;
  static const Color info = GranjexCores.info;
  static const Color infoLight = GranjexCores.infoFundo;

  // ── Escala de cinza (neutros esverdeados da marca) ───────────────────
  static const Color gray50 = Color(0xFFFAFBF8);
  static const Color gray100 = Color(0xFFEEF1EC);
  static const Color gray200 = Color(0xFFE1E6DF);
  static const Color gray300 = GranjexCores.linha;
  static const Color gray400 = Color(0xFFA9B2AC);
  static const Color gray500 = GranjexCores.cinzaBorda;
  static const Color gray600 = Color(0xFF636D67);
  static const Color gray700 = GranjexCores.cinzaTexto;
  static const Color gray800 = Color(0xFF353F39);
  static const Color gray900 = GranjexCores.tinta;

  // ── Cores funcionais ─────────────────────────────────────────────────
  static const Color background = GranjexCores.papel;
  static const Color surface = GranjexCores.branco;
  static const Color textPrimary = GranjexCores.tinta;
  static const Color textSecondary = GranjexCores.cinzaTexto;
  static const Color textOnPrimary = GranjexCores.branco;
  static const Color textOnSecondary = GranjexCores.tinta;
  static const Color divider = GranjexCores.linha;
  static const Color disabled = Color(0xFFA9B2AC);

  // ── Status de conexão ────────────────────────────────────────────────
  static const Color online = GranjexCores.verdeCampo;
  // Banner de conectividade: texto branco com contraste >= 4,5:1 (WCAG AA).
  // [UX-006] O laranja antigo (#EF6C00) dava 3,08:1.
  static const Color offline = GranjexCores.ambarQueimado; // 6,2:1 com branco
  static const Color onOffline = GranjexCores.branco;
  static const Color syncing = GranjexCores.info; // 6,3:1 com branco

  // ── Classificação IEP ────────────────────────────────────────────────
  static const Color iepRuim = GranjexCores.erro; // < 260
  static const Color iepRegular = GranjexCores.ambarQueimado; // 260-350
  static const Color iepBom = GranjexCores.verdeCampo; // 350-400
  static const Color iepExcelente = GranjexCores.verdeMata; // > 400
}
