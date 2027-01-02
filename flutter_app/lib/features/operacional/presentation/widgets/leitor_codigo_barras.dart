import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../domain/regras_operacionais.dart';

/// Abre a câmera e devolve a chave de acesso (44 dígitos) lida do código de
/// barras do DANFE, ou `null` se o usuário fechar. Usa o `mobile_scanner`
/// (BSD-3). Quando a câmera não está disponível, a tela de NF-e continua com
/// a digitação da chave.
Future<String?> lerChaveDanfe(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const SafeArea(top: false, child: _LeitorSheet()),
  );
}

class _LeitorSheet extends StatefulWidget {
  const _LeitorSheet();

  @override
  State<_LeitorSheet> createState() => _LeitorSheetState();
}

class _LeitorSheetState extends State<_LeitorSheet> {
  bool _lido = false;

  void _onDetect(BarcodeCapture captura) {
    if (_lido) return;
    for (final b in captura.barcodes) {
      final digitos = soDigitos(b.rawValue ?? '');
      if (digitos.length == 44) {
        _lido = true;
        Navigator.of(context).pop(digitos);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.6,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            const Expanded(child: Text('Aponte para o código de barras do DANFE (44 dígitos)')),
            IconButton(
              key: const Key('leitor_fechar'),
              tooltip: 'Fechar leitor',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ]),
        ),
        Expanded(
          child: MobileScanner(
            onDetect: _onDetect,
            errorBuilder: (context, error) => const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Não foi possível abrir a câmera. Digite a chave da nota.'),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
