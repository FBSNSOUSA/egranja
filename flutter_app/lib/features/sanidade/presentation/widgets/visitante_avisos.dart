import 'package:flutter/material.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';

import '../../domain/entities/visitante.dart';

/// Avisos de um visitante: alerta de 48 h (REQ-006) e dados mascarados (D62).
class VisitanteAvisos extends StatelessWidget {
  const VisitanteAvisos({super.key, required this.visitante});

  final Visitante visitante;

  @override
  Widget build(BuildContext context) {
    final avisos = <Widget>[];
    if (visitante.alerta48h) {
      final h = visitante.horasDesdeContato;
      avisos.add(_Aviso(
        key: const Key('visitante_alerta_48h'),
        icone: Icons.warning_amber_rounded,
        cor: AppColors.danger,
        fundo: AppColors.dangerLight,
        texto: h == null
            ? 'Menos de 48 h desde o contato com aves'
            : 'Contato com aves ha ${h.round()} h (minimo 48 h)',
      ));
    }
    if (visitante.mascarado) {
      avisos.add(const _Aviso(
        key: Key('visitante_mascarado'),
        icone: Icons.visibility_off_outlined,
        cor: AppColors.gray700,
        fundo: AppColors.gray200,
        texto: 'Placa oculta para o seu perfil',
      ));
    }
    if (avisos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(spacing: 8, runSpacing: 4, children: avisos),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({
    super.key,
    required this.icone,
    required this.cor,
    required this.fundo,
    required this.texto,
  });

  final IconData icone;
  final Color cor;
  final Color fundo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: texto,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icone, size: 14, color: cor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(texto,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: cor)),
          ),
        ]),
      ),
    );
  }
}
