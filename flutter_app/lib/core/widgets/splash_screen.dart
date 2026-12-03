import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Tela exibida enquanto a sessão salva é verificada no boot do app
/// (inclusive no reload e em deep links da web). [FLT-004]
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: Center(
        child: Semantics(
          key: const Key('splash_screen'),
          label: 'Carregando o eGranja',
          liveRegion: true,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'eGranja',
                style: TextStyle(
                  color: AppColors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 24),
              CircularProgressIndicator(color: AppColors.white),
            ],
          ),
        ),
      ),
    );
  }
}
