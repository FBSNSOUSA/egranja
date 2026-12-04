import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/features/mapa_tempo/domain/mapa_models.dart';

const _dias = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];

/// Rotulo do instante: "Qua 14:20 (há 30 min)", no fuso do aparelho.
String rotuloInstante(DateTime t, DateTime agora) {
  final l = t.toLocal();
  final hh = l.hour.toString().padLeft(2, '0');
  final mm = l.minute.toString().padLeft(2, '0');
  final dif = t.difference(agora);
  String rel;
  final min = dif.inMinutes.abs();
  if (min < 5) {
    rel = 'agora';
  } else if (min < 60) {
    rel = dif.isNegative ? 'há $min min' : 'em $min min';
  } else {
    final h = (min / 60).round();
    rel = dif.isNegative ? 'há $h h' : 'em $h h';
  }
  return '${_dias[l.weekday - 1]} $hh:$mm ($rel)';
}

/// Numero pt-BR (virgula decimal).
String numeroBR(double v) => NumberFormat('#,##0.#', 'pt_BR').format(v);

/// Legenda fixa da camada (paleta com unidade).
class LegendaMapa extends StatelessWidget {
  final String titulo;
  final Legenda legenda;
  const LegendaMapa({super.key, required this.titulo, required this.legenda});

  @override
  Widget build(BuildContext context) {
    final p = legenda.paradas;
    if (p.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: 'Legenda $titulo em ${legenda.unidade}',
      container: true,
      child: Card(
        key: const Key('mapa_legenda'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$titulo (${legenda.unidade})',
                  style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              SizedBox(
                width: 180,
                height: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    gradient: LinearGradient(colors: [for (final x in p) x.cor]),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                width: 180,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(numeroBR(p.first.valor),
                        style: Theme.of(context).textTheme.labelSmall),
                    if (p.length > 2)
                      Text(numeroBR(p[p.length ~/ 2].valor),
                          style: Theme.of(context).textTheme.labelSmall),
                    Text(numeroBR(p.last.valor),
                        style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra da linha do tempo com play/pause.
class LinhaDoTempoBar extends StatelessWidget {
  final List<DateTime> tempos;
  final int indice;
  final bool tocando;
  final bool podeAnimar;
  final String? motivoSemAnimacao;
  final ValueChanged<int> aoMudar;
  final VoidCallback aoPlay;
  final DateTime agora;

  const LinhaDoTempoBar({
    super.key,
    required this.tempos,
    required this.indice,
    required this.tocando,
    required this.podeAnimar,
    required this.aoMudar,
    required this.aoPlay,
    required this.agora,
    this.motivoSemAnimacao,
  });

  @override
  Widget build(BuildContext context) {
    if (tempos.isEmpty) return const SizedBox.shrink();
    final t = tempos[indice.clamp(0, tempos.length - 1)];
    final futuro = t.isAfter(agora.add(const Duration(minutes: 5)));
    return Material(
      elevation: 4,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
          child: Row(
            children: [
              Semantics(
                button: true,
                label: tocando ? 'Pausar animação' : 'Animar linha do tempo',
                child: IconButton(
                  key: const Key('mapa_btn_play'),
                  iconSize: 32,
                  tooltip: podeAnimar
                      ? (tocando ? 'Pausar' : 'Animar')
                      : (motivoSemAnimacao ?? 'Animação indisponível'),
                  onPressed: podeAnimar || tocando ? aoPlay : null,
                  icon: Icon(tocando ? Icons.pause_circle : Icons.play_circle),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(
                        '${rotuloInstante(t, agora)}${futuro ? ' · previsão' : ''}',
                        key: const Key('mapa_timeline_rotulo'),
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    Semantics(
                      label: 'Linha do tempo',
                      value: rotuloInstante(t, agora),
                      slider: true,
                      child: Slider(
                        key: const Key('mapa_timeline_slider'),
                        min: 0,
                        max: (tempos.length - 1).toDouble().clamp(0, double.infinity),
                        divisions: tempos.length > 1 ? tempos.length - 1 : null,
                        value: indice.clamp(0, tempos.length - 1).toDouble(),
                        onChanged: tempos.length > 1 ? (v) => aoMudar(v.round()) : null,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Faixa de alerta de aproximacao.
class AlertaBanner extends StatelessWidget {
  final AlertaAproximacao alerta;
  const AlertaBanner({super.key, required this.alerta});

  @override
  Widget build(BuildContext context) {
    final alta = alerta.severidade == 'alta';
    final cor = alta ? const Color(0xFFB3261E) : const Color(0xFFE8A317);
    return Semantics(
      liveRegion: true,
      label: 'Alerta: ${alerta.mensagem}',
      child: Card(
        key: Key('mapa_alerta_${alerta.tipo}'),
        color: cor,
        margin: const EdgeInsets.only(bottom: 6),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Icon(alerta.tipo == 'calor' ? Icons.thermostat : Icons.thunderstorm,
                  color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(alerta.mensagem,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
