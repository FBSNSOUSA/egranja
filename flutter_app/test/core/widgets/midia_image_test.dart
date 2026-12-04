import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/widgets/midia_image.dart';
import 'package:egranja_flutter/features/checklist/domain/entities/checklist_item.dart';
import 'package:egranja_flutter/features/granja/data/models/granja_model.dart';

/// Fotos guardadas por midia_id (000301): a URL pré-assinada expira e é pedida
/// na hora de exibir. [INT-001]
void main() {
  group('ChecklistItem', () {
    test('guarda midia_id e nunca envia a previa (URL que expira)', () {
      const item = ChecklistItem(descricao: 'Bebedouros', completado: true, midiaId: 'm1', fotoUrl: 'https://s3/x?sig=1');
      expect(item.toJson(), {'descricao': 'Bebedouros', 'completado': true, 'midia_id': 'm1'});
      expect(item.temFoto, isTrue);
      final lido = ChecklistItem.fromJson({'descricao': 'Bebedouros', 'completado': true, 'midia_id': 'm1'});
      expect(lido.midiaId, 'm1');
      expect(lido.fotoUrl, isNull);
      expect(item.copyWith(clearFoto: true).temFoto, isFalse);
    });
  });

  test('Granja le foto_midia_id', () {
    final g = GranjaModel.fromJson({'id': 'g1', 'usuario_id': 'u1', 'nome': 'Sitio', 'foto_midia_id': 'm9'});
    expect(g.fotoMidiaId, 'm9');
    expect(g.toJson()['foto_midia_id'], 'm9');
  });

  group('MidiaImage', () {
    testWidgets('sem midia mostra o placeholder sem consultar o servidor', (tester) async {
      var chamadas = 0;
      await tester.pumpWidget(ProviderScope(
        overrides: [midiaUrlProvider.overrideWith((ref, id) async { chamadas++; return ''; })],
        child: const MaterialApp(home: MidiaImage(midiaId: null, placeholder: Text('sem foto'))),
      ));
      expect(find.text('sem foto'), findsOneWidget);
      expect(chamadas, 0);
    });

    testWidgets('pede a URL atual pelo midia_id', (tester) async {
      final pedidos = <String>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          midiaUrlProvider.overrideWith((ref, id) async {
            pedidos.add(id);
            return '';
          }),
        ],
        child: const MaterialApp(home: MidiaImage(midiaId: 'm1', placeholder: Text('vazio'))),
      ));
      await tester.pump();
      expect(pedidos, ['m1']);
      expect(find.text('vazio'), findsOneWidget, reason: 'URL vazia cai no placeholder');
    });
  });
}
