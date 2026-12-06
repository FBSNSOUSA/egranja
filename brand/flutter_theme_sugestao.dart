// Sugestão de tema Flutter da marca Granjex (Material 3, Flutter 3.38).
// Para o agente da troca de nome aplicar em flutter_app/. Não é importado por nada ainda.
//
// Fontes (SIL OFL 1.1): empacote os arquivos no app em vez de usar o pacote
// google_fonts, que baixa a fonte em tempo de execução e falha sem internet
// (o app é offline-first). No pubspec.yaml:
//
//   flutter:
//     fonts:
//       - family: Barlow
//         fonts:
//           - asset: assets/fonts/Barlow-SemiBold.ttf
//             weight: 600
//           - asset: assets/fonts/Barlow-Bold.ttf
//             weight: 700
//       - family: Inter
//         fonts:
//           - asset: assets/fonts/Inter-Variable.ttf
//
// Copie também os arquivos OFL.txt das duas famílias para assets/fonts/ (a licença exige).
// Os valores vêm de brand/tokens.json; o contraste está conferido por brand/src/contraste.mjs.

import 'package:flutter/material.dart';

abstract final class GranjexCores {
  // Marca
  static const verdeCampo = Color(0xFF1B6E3A); // primária
  static const verdeMata = Color(0xFF0E3B21); // pressionado, negativo
  static const verdeBroto = Color(0xFFE3F1E6); // superfície de destaque
  static const ambarCampanula = Color(0xFFF2A51A); // destaque (nunca texto sobre branco)
  static const ambarQueimado = Color(0xFF8F4A00); // âmbar para texto
  static const ambarClaro = Color(0xFFFFF1D6);
  // Neutros
  static const tinta = Color(0xFF17201B);
  static const cinzaTexto = Color(0xFF525D56);
  static const cinzaBorda = Color(0xFF7A847E); // borda de campo, 3,6:1 sobre papel
  static const linha = Color(0xFFD3DAD5); // só divisória decorativa
  static const papel = Color(0xFFF6F7F3);
  static const branco = Color(0xFFFFFFFF);
  // Estados: SEMPRE com ícone e texto, nunca só a cor (daltonismo, sol forte)
  static const erro = Color(0xFFB42318);
  static const erroFundo = Color(0xFFFDECEA);
  static const info = Color(0xFF1D5FA6);
  static const infoFundo = Color(0xFFE7F0FA);
}

/// Estado de um indicador ou alerta. A cor nunca é a única pista: cada estado
/// tem ícone de forma diferente e um rótulo em texto.
enum GranjexEstado {
  ok(GranjexCores.verdeCampo, GranjexCores.verdeBroto, Icons.check_circle, 'Dentro do esperado'),
  atencao(GranjexCores.ambarQueimado, GranjexCores.ambarClaro, Icons.warning_amber_rounded, 'Atenção'),
  critico(GranjexCores.erro, GranjexCores.erroFundo, Icons.cancel, 'Fora do esperado'),
  info(GranjexCores.info, GranjexCores.infoFundo, Icons.info, 'Informação');

  const GranjexEstado(this.cor, this.fundo, this.icone, this.rotulo);
  final Color cor;
  final Color fundo;
  final IconData icone;
  final String rotulo;
}

const _corScheme = ColorScheme(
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
  error: GranjexCores.erro,
  onError: GranjexCores.branco,
  errorContainer: GranjexCores.erroFundo,
  onErrorContainer: GranjexCores.erro,
  surface: GranjexCores.papel,
  onSurface: GranjexCores.tinta,
  onSurfaceVariant: GranjexCores.cinzaTexto,
  surfaceContainerLowest: GranjexCores.branco,
  surfaceContainerLow: GranjexCores.branco,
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
);

const _corSchemeEscuro = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFF8FD3A3), // verde claro: 10,4:1 sobre o fundo escuro
  onPrimary: GranjexCores.verdeMata,
  primaryContainer: Color(0xFF145530),
  onPrimaryContainer: GranjexCores.verdeBroto,
  secondary: GranjexCores.ambarCampanula,
  onSecondary: GranjexCores.tinta,
  secondaryContainer: Color(0xFF5C3A00),
  onSecondaryContainer: GranjexCores.ambarClaro,
  tertiary: Color(0xFF9CC3F0),
  onTertiary: Color(0xFF0B2A4A),
  error: Color(0xFFFFB4AB),
  onError: Color(0xFF690005),
  errorContainer: Color(0xFF93000A),
  onErrorContainer: Color(0xFFFFDAD6),
  surface: Color(0xFF101713),
  onSurface: Color(0xFFE2E8E3),
  onSurfaceVariant: Color(0xFFBAC4BD),
  outline: Color(0xFF85908A),
  outlineVariant: Color(0xFF3C4741),
  inverseSurface: Color(0xFFE2E8E3),
  onInverseSurface: GranjexCores.tinta,
  inversePrimary: GranjexCores.verdeCampo,
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
);

TextTheme _texto(Color cor) {
  // Corpo mínimo de 16 px; títulos em Barlow, texto em Inter.
  const t = 'Barlow';
  const c = 'Inter';
  TextStyle s(String f, double tam, FontWeight p, [double alt = 1.3]) =>
      TextStyle(fontFamily: f, fontSize: tam, fontWeight: p, height: alt, color: cor);
  return TextTheme(
    displaySmall: s(t, 32, FontWeight.w700, 1.15),
    headlineMedium: s(t, 28, FontWeight.w700, 1.2),
    headlineSmall: s(t, 24, FontWeight.w700, 1.2),
    titleLarge: s(t, 22, FontWeight.w600, 1.25),
    titleMedium: s(c, 18, FontWeight.w600),
    titleSmall: s(c, 16, FontWeight.w600),
    bodyLarge: s(c, 18, FontWeight.w400, 1.45),
    bodyMedium: s(c, 16, FontWeight.w400, 1.45),
    bodySmall: s(c, 14, FontWeight.w400, 1.4), // só para legenda, nunca para valor
    labelLarge: s(c, 16, FontWeight.w600, 1.2), // botões
    labelMedium: s(c, 14, FontWeight.w600, 1.2),
    labelSmall: s(c, 12, FontWeight.w500, 1.2),
  );
}

ThemeData _tema(ColorScheme cs) {
  final texto = _texto(cs.onSurface);
  const raioMedio = BorderRadius.all(Radius.circular(12));
  // Alvos de toque de 48 dp no mínimo (no modo terminal de galpão, use 64 dp).
  const alturaBotao = Size(64, 52);
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Roboto', 'Noto Sans'],
    textTheme: texto,
    scaffoldBackgroundColor: cs.surface,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard, // nada de compact: dedo grosso e luva
    appBarTheme: AppBarTheme(
      backgroundColor: cs.brightness == Brightness.light ? GranjexCores.verdeCampo : cs.surface,
      foregroundColor: cs.brightness == Brightness.light ? GranjexCores.branco : cs.onSurface,
      centerTitle: false,
      titleTextStyle: texto.titleLarge?.copyWith(
        color: cs.brightness == Brightness.light ? GranjexCores.branco : cs.onSurface,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: alturaBotao,
        textStyle: texto.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: raioMedio),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: alturaBotao,
        textStyle: texto.labelLarge,
        shape: const RoundedRectangleBorder(borderRadius: raioMedio),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: alturaBotao,
        textStyle: texto.labelLarge,
        side: BorderSide(color: cs.primary, width: 1.5),
        shape: const RoundedRectangleBorder(borderRadius: raioMedio),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), textStyle: texto.labelLarge),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: GranjexCores.ambarCampanula, // destaque: tinta sobre âmbar, 8:1
      foregroundColor: GranjexCores.tinta,
      extendedSizeConstraints: BoxConstraints.tightFor(height: 56),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: cs.surfaceContainerLowest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: const OutlineInputBorder(borderRadius: raioMedio),
      enabledBorder: OutlineInputBorder(
        borderRadius: raioMedio,
        borderSide: BorderSide(color: cs.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: raioMedio,
        borderSide: BorderSide(color: cs.primary, width: 2),
      ),
      labelStyle: texto.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      helperStyle: texto.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      errorStyle: texto.bodySmall?.copyWith(color: cs.error, fontWeight: FontWeight.w600),
    ),
    cardTheme: CardThemeData(
      color: cs.surfaceContainerLowest,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: cs.outlineVariant),
      ),
    ),
    chipTheme: ChipThemeData(
      selectedColor: cs.primaryContainer,
      labelStyle: texto.labelMedium,
      side: BorderSide(color: cs.outline),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      indicatorColor: cs.primaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow, // ícone + texto sempre
      labelTextStyle: WidgetStatePropertyAll(texto.labelMedium),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: cs.inverseSurface,
      contentTextStyle: texto.bodyMedium?.copyWith(color: cs.onInverseSurface),
      actionTextColor: GranjexCores.ambarCampanula,
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: DividerThemeData(color: cs.outlineVariant, thickness: 1),
  );
}

final ThemeData granjexTemaClaro = _tema(_corScheme);
final ThemeData granjexTemaEscuro = _tema(_corSchemeEscuro);

/// Faixa de estado acessível: cor + ícone + texto. Use em alertas do lote.
class GranjexFaixaEstado extends StatelessWidget {
  const GranjexFaixaEstado({super.key, required this.estado, required this.mensagem});

  final GranjexEstado estado;
  final String mensagem;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${estado.rotulo}: $mensagem',
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: estado.fundo,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          border: Border(left: BorderSide(color: estado.cor, width: 4)),
        ),
        child: Row(
          children: [
            Icon(estado.icone, color: estado.cor, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                mensagem,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: estado.cor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
