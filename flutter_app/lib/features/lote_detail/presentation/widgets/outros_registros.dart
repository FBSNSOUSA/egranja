import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';

/// Um atalho de registro do lote (rota com `loteId`).
typedef AtalhoLote = ({String label, IconData icon, String route});

/// Registros além dos três do dia a dia (usados pelo + do lote e pela folha
/// "Outros registros" do produtor no celular).
const List<AtalhoLote> kOutrosRegistrosLote = [
  (label: 'Consumo de ração', icon: Icons.grain, route: RouteNames.novoConsumo),
  (label: 'Água', icon: Icons.water_drop_outlined, route: RouteNames.novoConsumoAgua),
  (label: 'Foto de anotação', icon: Icons.document_scanner_outlined, route: RouteNames.fotoAnotacao), // D101
];

/// Visita técnica (D126): técnico ou dono.
const AtalhoLote kVisitaTecnicaLote = (
  label: 'Visita técnica',
  icon: Icons.fact_check_outlined,
  route: RouteNames.visitaTecnica,
);

/// Enviar o lote pelo WhatsApp (P2-D).
const AtalhoLote kWhatsAppLote = (label: 'WhatsApp', icon: Icons.share, route: RouteNames.whatsapp);

/// Folha com os outros registros do lote, em linhas grandes. No Resumo do
/// produtor no celular ela substitui o + flutuante, que cobria os cartões.
Future<void> mostrarOutrosRegistros(BuildContext context, {required String loteId, required bool podeVisita}) {
  final itens = [...kOutrosRegistrosLote, if (podeVisita) kVisitaTecnicaLote, kWhatsAppLote];
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      top: false,
      child: ListView(
        key: const Key('outros_registros_folha'),
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, 0, GranjexEspaco.lg, GranjexEspaco.sm),
            child: Text('Outros registros', style: Theme.of(ctx).textTheme.titleLarge),
          ),
          for (final a in itens)
            ListTile(
              key: Key('outro_registro_${a.route}'),
              minTileHeight: 56,
              leading: Icon(a.icon, color: GranjexCores.verdeCampo),
              title: Text(a.label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(ctx).pop();
                context.pushNamed(a.route, pathParameters: {'loteId': loteId});
              },
            ),
        ],
      ),
    ),
  );
}
