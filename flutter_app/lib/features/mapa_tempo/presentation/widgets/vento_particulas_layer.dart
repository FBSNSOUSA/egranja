import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:egranja_flutter/features/mapa_tempo/domain/mapa_models.dart';

/// Particula de vento em lat/lon, com a posicao anterior (rastro).
class Particula {
  double lat, lon, latAnt, lonAnt;
  int idade;
  Particula(this.lat, this.lon, this.idade)
      : latAnt = lat,
        lonAnt = lon;
}

/// Simulador das particulas: velocidade pela grade U/V (interpolacao
/// bilinear), renascimento aleatorio dentro da grade ao sair dela, ao passar
/// da idade maxima ou em ponto sem dado. Puro (testavel sem widget).
class SimuladorVento {
  final math.Random _rnd;
  final int idadeMax;
  final List<Particula> particulas = [];

  SimuladorVento({int quantidade = 800, this.idadeMax = 80, math.Random? rnd})
      : _rnd = rnd ?? math.Random() {
    _quantidade = quantidade;
  }

  late int _quantidade;
  int get quantidade => _quantidade;

  /// Reduz a quantidade (aparelho lento).
  void reduzir() {
    _quantidade = math.max(100, _quantidade ~/ 2);
    if (particulas.length > _quantidade) {
      particulas.removeRange(_quantidade, particulas.length);
    }
  }

  void _nascer(Particula p, GradeMapa g) {
    p.lat = g.sul + _rnd.nextDouble() * (g.norte - g.sul);
    p.lon = g.oeste + _rnd.nextDouble() * (g.leste - g.oeste);
    p.latAnt = p.lat;
    p.lonAnt = p.lon;
    p.idade = _rnd.nextInt(idadeMax);
  }

  /// Avanca um passo. [grausPorMs] converte m/s em graus por passo.
  void passo(GradeMapa g, int tempo, double grausPorMs) {
    while (particulas.length < _quantidade) {
      final p = Particula(0, 0, 0);
      _nascer(p, g);
      particulas.add(p);
    }
    for (final p in particulas) {
      p.idade++;
      final u = g.valor('u', tempo, p.lat, p.lon);
      final v = g.valor('v', tempo, p.lat, p.lon);
      if (u == null || v == null || p.idade > idadeMax) {
        _nascer(p, g);
        continue;
      }
      p.latAnt = p.lat;
      p.lonAnt = p.lon;
      final cosLat = math.cos(p.lat * math.pi / 180).abs().clamp(0.2, 1.0);
      p.lat += v * grausPorMs;
      p.lon += u * grausPorMs / cosLat;
      if (!g.contem(p.lat, p.lon)) _nascer(p, g);
    }
  }

  /// Velocidade (m/s) no ponto, para colorir.
  static double? velocidade(GradeMapa g, int tempo, double lat, double lon) {
    final u = g.valor('u', tempo, lat, lon), v = g.valor('v', tempo, lat, lon);
    if (u == null || v == null) return null;
    return math.sqrt(u * u + v * v);
  }
}

/// Camada animada de particulas de vento (CustomPainter + Ticker). Reduz as
/// particulas quando os quadros ficam lentos.
class VentoParticulasLayer extends StatefulWidget {
  final GradeMapa grade;
  final int tempo;
  final Legenda legenda;
  final int quantidade;

  /// Desliga a animacao (testes e modo internet ruim): desenha um passo.
  final bool animar;

  const VentoParticulasLayer({
    super.key,
    required this.grade,
    required this.tempo,
    required this.legenda,
    this.quantidade = 800,
    this.animar = true,
  });

  @override
  State<VentoParticulasLayer> createState() => _VentoParticulasLayerState();
}

class _VentoParticulasLayerState extends State<VentoParticulasLayer>
    with SingleTickerProviderStateMixin {
  late SimuladorVento _sim;
  Ticker? _ticker;
  final _repaint = ValueNotifier<int>(0);
  Duration _ultimo = Duration.zero;
  int _lentos = 0;
  double _grausPorMs = 0.0005;

  @override
  void initState() {
    super.initState();
    _sim = SimuladorVento(quantidade: widget.quantidade);
    if (widget.animar) {
      _ticker = createTicker(_tick)..start();
    } else {
      _sim.passo(widget.grade, widget.tempo, _grausPorMs);
    }
  }

  void _tick(Duration t) {
    final dt = t - _ultimo;
    _ultimo = t;
    if (dt > const Duration(milliseconds: 25)) {
      if (++_lentos > 60) {
        _sim.reduzir();
        _lentos = 0;
      }
    } else {
      _lentos = 0;
    }
    _sim.passo(widget.grade, widget.tempo, _grausPorMs);
    _repaint.value++;
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    // ~1,5 px por passo para 10 m/s em qualquer zoom.
    final grausPorPixel = 360 / (256 * math.pow(2, camera.zoom));
    _grausPorMs = grausPorPixel * 0.15;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _VentoPainter(
            sim: _sim,
            grade: widget.grade,
            tempo: widget.tempo,
            legenda: widget.legenda,
            projetar: camera.latLngToScreenOffset,
            repaint: _repaint,
          ),
        ),
      ),
    );
  }
}

class _VentoPainter extends CustomPainter {
  final SimuladorVento sim;
  final GradeMapa grade;
  final int tempo;
  final Legenda legenda;
  final Offset Function(LatLng) projetar;

  _VentoPainter({
    required this.sim,
    required this.grade,
    required this.tempo,
    required this.legenda,
    required this.projetar,
    required Listenable repaint,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final area = (Offset.zero & size).inflate(8);
    for (final p in sim.particulas) {
      final a = projetar(LatLng(p.latAnt, p.lonAnt));
      final b = projetar(LatLng(p.lat, p.lon));
      if (!area.contains(b)) continue;
      final vel = SimuladorVento.velocidade(grade, tempo, p.lat, p.lon) ?? 0;
      final fade = 1 - p.idade / sim.idadeMax;
      paint.color = legenda.corPara(vel * 3.6).withValues(alpha: 0.35 + 0.6 * fade.clamp(0, 1));
      if ((a - b).distanceSquared < 0.25) {
        canvas.drawCircle(b, 0.9, paint);
      } else {
        canvas.drawLine(a, b, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_VentoPainter old) => true;
}
