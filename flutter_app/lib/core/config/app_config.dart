/// Flags de compilação do app (`--dart-define`).
class AppConfig {
  AppConfig._();

  /// `--dart-define=E2E=true`: modo para os testes de uso humano
  /// (Playwright sobre o Flutter web, D52).
  ///
  /// - Liga a árvore de semântica desde o boot
  ///   (`SemanticsBinding.instance.ensureSemantics()`), para o Playwright
  ///   achar campos e botões pelos rótulos.
  /// - Desliga animações e transições de página, para os passos serem
  ///   determinísticos.
  static const bool isE2E = bool.fromEnvironment('E2E');

  /// `--dart-define=IA_CAMPO=true`: mostra as entradas da IA de campo (Beta)
  /// para o produtor (ação rápida do lote e tile da granja). Desligada por
  /// padrão (D141): depende do serviço de inferência, que ainda não roda em
  /// produção. As rotas continuam existindo (testes E2E e acesso direto).
  static const bool iaCampo = bool.fromEnvironment('IA_CAMPO');

  /// `true` quando as animações devem ser desligadas.
  static bool get disableAnimations => isE2E;

  /// Escala de texto forçada, para conferir as telas com fonte grande sem
  /// mexer no celular: `--dart-define=ESCALA_TEXTO=1.5` ou, no build E2E da
  /// web, `?escala_texto=1.5` no endereço da primeira página. `null` = a do
  /// sistema.
  static final double? escalaTextoDebug = _lerEscala();

  static double? _lerEscala() {
    const definida = String.fromEnvironment('ESCALA_TEXTO');
    final texto = definida.isNotEmpty ? definida : (isE2E ? Uri.base.queryParameters['escala_texto'] : null);
    final v = double.tryParse(texto ?? '');
    return (v == null || v < 0.8 || v > 3) ? null : v;
  }
}

/// Teto da escala de texto do sistema (Android permite até 2.0). Ver o
/// `builder` do MaterialApp em `app.dart`.
const double kEscalaTextoMaxima = 1.6;
