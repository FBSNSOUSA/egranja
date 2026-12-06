import 'package:flutter/material.dart';

import '../theme/granjex_tokens.dart';
import 'granjex_marca.dart';

/// Abertura exibida enquanto a sessão salva é verificada no boot do app
/// (inclusive no reload e em deep links da web). [FLT-004]
///
/// Mesma cara da splash nativa do Android e da abertura HTML da web: verde
/// campo, símbolo em branco e âmbar, slogan e uma barra fina de progresso.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GranjexCores.verdeCampo,
      body: SafeArea(
        child: Center(
          child: Semantics(
            key: const Key('splash_screen'),
            label: 'Abrindo o Granjex',
            liveRegion: true,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GranjexLogo(
                    tipo: GranjexLogoTipo.empilhado,
                    negativo: true,
                    altura: 132,
                  ),
                  SizedBox(height: 28),
                  GranjexSlogan(cor: GranjexCores.branco),
                  SizedBox(height: 32),
                  SizedBox(
                    width: 140,
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        color: GranjexCores.ambarCampanula,
                        backgroundColor: Color(0x33FFFFFF),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
