import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/constants/api_constants.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Release mobile sem API_BASE_URL (ou sem HTTPS) não sobe. [FLT-007]
  ApiConstants.validate();

  if (AppConfig.isE2E) {
    // Árvore de semântica ligada desde o boot para o Playwright (D52).
    SemanticsBinding.instance.ensureSemantics();
  }

  ErrorWidget.builder = (FlutterErrorDetails details) {
    debugPrint('ErrorWidget: ${details.exception}');
    debugPrint('Stack: ${details.stack}');
    // Em release não mostra a exceção crua ao usuário. [FLT-013]
    final message = kReleaseMode
        ? 'Algo deu errado ao mostrar esta parte da tela.'
        : '${details.exception}';
    return Material(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFB71C1C), size: 48),
            const SizedBox(height: 16),
            Text(
              message,
              style: const TextStyle(color: Color(0xFFB71C1C), fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  };

  runApp(const ProviderScope(child: EGranjaApp()));
}
