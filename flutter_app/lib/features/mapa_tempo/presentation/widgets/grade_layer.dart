import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:egranja_flutter/features/mapa_tempo/domain/mapa_models.dart';

/// Camada colorida de um campo do modelo (chuva, temperatura, umidade):
/// celulas interpoladas da grade pintadas com a paleta da legenda. Pontos
/// sem dado ficam transparentes.
class GradeLayer extends StatelessWidget {
  final GradeMapa grade;
  final String variavel;
  final int tempo;
  final Legenda legenda;
  final double opacidade;

  /// Subdivisoes por celula da grade (suaviza a imagem).
  final int sub;

  const GradeLayer({
    super.key,
    required this.grade,
    required this.variavel,
    required this.tempo,
    required this.legenda,
    this.opacidade = 0.55,
    this.sub = 4,
  });

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _GradePainter(
          grade: grade,
          variavel: variavel,
          tempo: tempo,
          legenda: legenda,
          opacidade: opacidade,
          sub: sub,
          projetar: camera.latLngToScreenOffset,
          versao: Object.hash(camera.center, camera.zoom, camera.size),
        ),
      ),
    );
  }
}

class _GradePainter extends CustomPainter {
  final GradeMapa grade;
  final String variavel;
  final int tempo;
  final Legenda legenda;
  final double opacidade;
  final int sub;
  final Offset Function(LatLng) projetar;
  final int versao;

  _GradePainter({
    required this.grade,
    required this.variavel,
    required this.tempo,
    required this.legenda,
    required this.opacidade,
    required this.sub,
    required this.projetar,
    required this.versao,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (grade.nx < 2 || grade.ny < 2) return;
    final nLon = (grade.nx - 1) * sub, nLat = (grade.ny - 1) * sub;
    final dLon = (grade.leste - grade.oeste) / nLon;
    final dLat = (grade.norte - grade.sul) / nLat;
    final paint = Paint()..isAntiAlias = false;
    final alpha = (opacidade * 255).round();
    for (var j = 0; j < nLat; j++) {
      final lat0 = grade.sul + j * dLat, lat1 = lat0 + dLat;
      for (var i = 0; i < nLon; i++) {
        final lon0 = grade.oeste + i * dLon, lon1 = lon0 + dLon;
        final v = grade.valor(variavel, tempo, (lat0 + lat1) / 2, (lon0 + lon1) / 2);
        if (v == null) continue;
        if (variavel == 'chuva' && v < (legenda.paradas.firstOrNull?.valor ?? 0)) {
          continue; // sem chuva: transparente
        }
        final a = projetar(LatLng(lat1, lon0));
        final b = projetar(LatLng(lat0, lon1));
        final rect = Rect.fromPoints(a, b).inflate(0.5);
        if (!rect.overlaps(Offset.zero & size)) continue;
        paint.color = legenda.corPara(v).withAlpha(alpha);
        canvas.drawRect(rect, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GradePainter old) =>
      old.versao != versao ||
      old.tempo != tempo ||
      old.variavel != variavel ||
      !identical(old.grade, grade) ||
      old.opacidade != opacidade;
}
