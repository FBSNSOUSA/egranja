import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'granjex_tokens.dart';

/// Tema único (Material 3) da marca Granjex.
///
/// Tokens de `brand/tokens.json` (ver [GranjexCores]); títulos em Barlow e
/// texto em Inter, ambas embutidas como asset (o app funciona sem internet).
/// Feito para o campo: corpo mínimo de 16 sp, alvos de 48 dp ou mais,
/// densidade padrão (luva e dedo grosso), bordas de campo com 3,6:1 e
/// contraste AA/AAA nos pares de texto.
class AppTheme {
  AppTheme._();

  static const ColorScheme colorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: GranjexCores.verdeCampo,
    onPrimary: GranjexCores.branco,
    primaryContainer: GranjexCores.verdeBroto,
    onPrimaryContainer: GranjexCores.verdeMata,
    secondary: GranjexCores.ambarCampanula,
    onSecondary: GranjexCores.tinta,
    secondaryContainer: GranjexCores.ambarClaro,
    onSecondaryContainer: GranjexCores.ambarQueimado,
    tertiary: GranjexCores.info,
    onTertiary: GranjexCores.branco,
    tertiaryContainer: GranjexCores.infoFundo,
    onTertiaryContainer: GranjexCores.info,
    error: GranjexCores.erro,
    onError: GranjexCores.branco,
    errorContainer: GranjexCores.erroFundo,
    onErrorContainer: GranjexCores.erro,
    surface: GranjexCores.branco,
    onSurface: GranjexCores.tinta,
    onSurfaceVariant: GranjexCores.cinzaTexto,
    surfaceContainerLowest: GranjexCores.branco,
    surfaceContainerLow: Color(0xFFFAFBF8),
    surfaceContainer: Color(0xFFEEF1EC),
    surfaceContainerHigh: Color(0xFFE8ECE6),
    surfaceContainerHighest: Color(0xFFE1E6DF),
    outline: GranjexCores.cinzaBorda,
    outlineVariant: GranjexCores.linha,
    inverseSurface: GranjexCores.verdeMata,
    onInverseSurface: GranjexCores.branco,
    inversePrimary: GranjexCores.ambarCampanula,
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Colors.transparent,
  );

  static TextTheme _textTheme() {
    const t = GranjexFontes.titulo;
    const c = GranjexFontes.texto;
    TextStyle s(String f, double size, FontWeight w,
            {double height = 1.3, Color color = AppColors.textPrimary}) =>
        TextStyle(
          fontFamily: f,
          fontFamilyFallback: GranjexFontes.fallback,
          fontSize: size,
          fontWeight: w,
          height: height,
          color: color,
        );
    return TextTheme(
      displayLarge: s(t, 48, FontWeight.w700, height: 1.1),
      displayMedium: s(t, 40, FontWeight.w700, height: 1.1),
      displaySmall: s(t, 32, FontWeight.w700, height: 1.15),
      headlineLarge: s(t, 28, FontWeight.w700, height: 1.2),
      headlineMedium: s(t, 24, FontWeight.w700, height: 1.2),
      headlineSmall: s(t, 22, FontWeight.w700, height: 1.2),
      titleLarge: s(t, 20, FontWeight.w600, height: 1.25),
      titleMedium: s(c, 17, FontWeight.w600, height: 1.35),
      titleSmall: s(c, 16, FontWeight.w600, height: 1.35),
      bodyLarge: s(c, 18, FontWeight.w400, height: 1.45),
      bodyMedium: s(c, 16, FontWeight.w400, height: 1.45),
      // Legenda: nunca para valor (valor é bodyMedium ou maior).
      bodySmall: s(c, 14, FontWeight.w400,
          height: 1.4, color: AppColors.textSecondary),
      labelLarge: s(c, 16, FontWeight.w600, height: 1.2), // botões
      labelMedium: s(c, 14, FontWeight.w600,
          height: 1.25, color: AppColors.textSecondary),
      labelSmall: s(c, 13, FontWeight.w600,
          height: 1.25, color: AppColors.textSecondary),
    );
  }

  static ThemeData get lightTheme {
    final text = _textTheme();
    const raio = BorderRadius.all(Radius.circular(GranjexEspaco.raioMedio));
    const buttonText = TextStyle(
      fontFamily: GranjexFontes.texto,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      fontFamily: GranjexFontes.texto,
      fontFamilyFallback: GranjexFontes.fallback,
      textTheme: text,
      primaryTextTheme: text.apply(
        bodyColor: AppColors.white,
        displayColor: AppColors.white,
      ),
      scaffoldBackgroundColor: AppColors.background,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,

      // ── Card: branco, sem sombra pesada, borda fina ──────────────────
      cardTheme: CardThemeData(
        elevation: 0,
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.all(Radius.circular(GranjexEspaco.raioGrande)),
          side: BorderSide(color: GranjexCores.linha),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),

      // ── Botões: 52 dp de altura ──────────────────────────────────────
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 52),
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textOnPrimary,
          disabledBackgroundColor: AppColors.gray200,
          disabledForegroundColor: AppColors.gray600,
          shape: const RoundedRectangleBorder(borderRadius: raio),
          textStyle: buttonText,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          elevation: 0,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(double.infinity, 52),
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.textOnPrimary,
          shape: const RoundedRectangleBorder(borderRadius: raio),
          textStyle: buttonText,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(double.infinity, 52),
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.primary, width: 1.5),
          shape: const RoundedRectangleBorder(borderRadius: raio),
          textStyle: buttonText,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: AppColors.primary,
          shape: const RoundedRectangleBorder(borderRadius: raio),
          textStyle: buttonText,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(48, 48),
          selectedBackgroundColor: GranjexCores.verdeBroto,
          selectedForegroundColor: GranjexCores.verdeMata,
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: GranjexCores.cinzaBorda),
          textStyle: buttonText.copyWith(fontSize: 15),
        ),
      ),

      // Destaque: tinta sobre âmbar (8:1).
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: GranjexCores.ambarCampanula,
        foregroundColor: GranjexCores.tinta,
        elevation: 2,
        focusElevation: 3,
        hoverElevation: 3,
        highlightElevation: 1,
        iconSize: 24,
        extendedTextStyle: buttonText,
        shape: RoundedRectangleBorder(
          borderRadius:
              BorderRadius.all(Radius.circular(GranjexEspaco.raioGrande)),
        ),
      ),

      // ── Campos: borda 3,6:1, foco de 2 dp ────────────────────────────
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: raio,
          borderSide: BorderSide(color: GranjexCores.cinzaBorda),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: raio,
          borderSide: BorderSide(color: GranjexCores.cinzaBorda),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: raio,
          borderSide: BorderSide(color: GranjexCores.linha),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: raio,
          borderSide: BorderSide(color: AppColors.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: raio,
          borderSide: BorderSide(color: AppColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: raio,
          borderSide: BorderSide(color: AppColors.danger, width: 2),
        ),
        labelStyle: TextStyle(fontSize: 16, color: AppColors.textSecondary),
        hintStyle: TextStyle(fontSize: 16, color: AppColors.gray600),
        helperStyle: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        // ajuda e erro em até 3 linhas: nada de "...em ..." cortado no celular
        helperMaxLines: 3,
        errorMaxLines: 3,
        errorStyle: TextStyle(
          fontSize: 14,
          color: AppColors.danger,
          fontWeight: FontWeight.w600,
        ),
        floatingLabelStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: AppColors.primary,
        ),
      ),

      // ── Barra do app: verde campo ────────────────────────────────────
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 2,
        centerTitle: false,
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.textOnPrimary,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: AppColors.white, size: 24),
        actionsIconTheme: IconThemeData(color: AppColors.white, size: 24),
        titleTextStyle: TextStyle(
          fontFamily: GranjexFontes.titulo,
          fontSize: 21,
          fontWeight: FontWeight.w600,
          color: AppColors.white,
          height: 1.2,
        ),
        toolbarHeight: 60,
      ),

      drawerTheme: const DrawerThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
      ),

      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.gray700,
        selectedLabelStyle:
            TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontSize: 14),
        type: BottomNavigationBarType.fixed,
        elevation: 4,
      ),

      // Ícone + texto sempre.
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: GranjexCores.verdeBroto,
        elevation: 2,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? GranjexCores.verdeMata : AppColors.gray700,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? GranjexCores.verdeMata : AppColors.gray700,
            size: 24,
          );
        }),
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: AppColors.surface,
        indicatorColor: GranjexCores.verdeBroto,
        selectedIconTheme: IconThemeData(color: GranjexCores.verdeMata),
        unselectedIconTheme: IconThemeData(color: AppColors.gray700),
      ),

      snackBarTheme: const SnackBarThemeData(
        backgroundColor: GranjexCores.verdeMata,
        contentTextStyle: TextStyle(
          fontFamily: GranjexFontes.texto,
          fontFamilyFallback: GranjexFontes.fallback,
          fontSize: 16,
          color: AppColors.white,
        ),
        actionTextColor: GranjexCores.ambarCampanula,
        shape: RoundedRectangleBorder(borderRadius: raio),
        behavior: SnackBarBehavior.floating,
        elevation: 2,
      ),

      dividerTheme: const DividerThemeData(
        color: AppColors.divider,
        thickness: 1,
        space: 1,
      ),

      chipTheme: const ChipThemeData(
        backgroundColor: AppColors.surface,
        selectedColor: GranjexCores.verdeBroto,
        // Família explícita, como no diálogo: sem ela o rótulo do chip caía
        // na fonte do sistema em vez da Inter.
        labelStyle: TextStyle(
          fontFamily: GranjexFontes.texto,
          fontFamilyFallback: GranjexFontes.fallback,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        side: BorderSide(color: GranjexCores.cinzaBorda),
        shape: StadiumBorder(),
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        checkmarkColor: GranjexCores.verdeMata,
      ),

      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        titleTextStyle: TextStyle(
          fontFamily: GranjexFontes.titulo,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
        // Família explícita: estilos de componente não herdam
        // ThemeData.fontFamily (sem ela o corpo do diálogo cairia na fonte
        // do sistema).
        contentTextStyle: TextStyle(
          fontFamily: GranjexFontes.texto,
          fontFamilyFallback: GranjexFontes.fallback,
          fontSize: 16,
          color: AppColors.textPrimary,
          height: 1.5,
        ),
      ),

      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        titleTextStyle: TextStyle(
          fontFamily: GranjexFontes.texto,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: GranjexFontes.texto,
          fontSize: 14,
          color: AppColors.textSecondary,
        ),
        iconColor: AppColors.gray700,
      ),

      // Abas sobre a barra verde.
      tabBarTheme: TabBarThemeData(
        labelColor: AppColors.white,
        unselectedLabelColor: AppColors.white.withValues(alpha: 0.78),
        labelStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
        indicator: const UnderlineTabIndicator(
          borderSide:
              BorderSide(color: GranjexCores.ambarCampanula, width: 3),
        ),
        indicatorSize: TabBarIndicatorSize.label,
        dividerHeight: 0,
      ),

      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: GranjexCores.verdeBroto,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? AppColors.white : null),
        trackColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? AppColors.primary : null),
      ),
    );
  }

  /// Variante com botões do tamanho do conteúdo (alvo mínimo 44 dp).
  ///
  /// O tema principal estica botões preenchidos/contornados na largura toda,
  /// pensado para formulários do campo. Telas com botões em linhas, cartões
  /// e diálogos (conta, cobrança, cooperados) usam esta variante; quem quer
  /// largura total usa `SizedBox(width: double.infinity)`.
  static ThemeData compacto(ThemeData t) => t.copyWith(
        filledButtonTheme: FilledButtonThemeData(style: _botaoCompacto(t.filledButtonTheme.style)),
        elevatedButtonTheme: ElevatedButtonThemeData(style: _botaoCompacto(t.elevatedButtonTheme.style)),
        outlinedButtonTheme: OutlinedButtonThemeData(style: _botaoCompacto(t.outlinedButtonTheme.style)),
      );

  static ButtonStyle _botaoCompacto(ButtonStyle? s) => (s ?? const ButtonStyle()).copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 12)),
        textStyle: WidgetStatePropertyAll(
          (s?.textStyle?.resolve(const <WidgetState>{}) ?? const TextStyle())
              .copyWith(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      );
}

/// Aplica [AppTheme.compacto] à subárvore (diálogos abertos dentro dela
/// herdam o tema, porque `showDialog` captura os temas do contexto).
class TemaCompacto extends StatelessWidget {
  const TemaCompacto({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(data: AppTheme.compacto(Theme.of(context)), child: child);
}
