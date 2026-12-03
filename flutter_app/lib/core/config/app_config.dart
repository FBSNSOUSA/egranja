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

  /// `true` quando as animações devem ser desligadas.
  static bool get disableAnimations => isE2E;
}
