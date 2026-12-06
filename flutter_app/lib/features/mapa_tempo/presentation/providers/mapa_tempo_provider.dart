import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/features/mapa_tempo/data/mapa_tempo_api.dart';
import 'package:egranja_flutter/features/mapa_tempo/domain/mapa_models.dart';

/// Estado da tela do mapa de tempo.
/// Aviso quando a conta não tem granja: não adianta tentar de novo.
const kErroSemGranja = 'Nenhuma granja encontrada. Cadastre uma granja com localização.';

class MapaTempoState {
  final String? granjaId;
  final List<GranjaResumo> granjas;
  final ManifestMapa? manifest;
  final GradeMapa? grade;
  final List<AlertaAproximacao> alertas;

  /// Camada raster principal (nuvens ou campo do modelo); no maximo uma.
  final String? raster;
  final bool vento;
  final int frame;
  final bool tocando;
  final bool internetRuim;
  final bool carregando;
  final String? erro;
  final String? erroGrade;

  const MapaTempoState({
    this.granjaId,
    this.granjas = const [],
    this.manifest,
    this.grade,
    this.alertas = const [],
    this.raster = 'nuvens_geocolor',
    this.vento = true,
    this.frame = 0,
    this.tocando = false,
    this.internetRuim = false,
    this.carregando = false,
    this.erro,
    this.erroGrade,
  });

  MapaTempoState copyWith({
    String? granjaId,
    List<GranjaResumo>? granjas,
    ManifestMapa? manifest,
    GradeMapa? grade,
    bool limparGrade = false,
    List<AlertaAproximacao>? alertas,
    String? raster,
    bool limparRaster = false,
    bool? vento,
    int? frame,
    bool? tocando,
    bool? internetRuim,
    bool? carregando,
    String? erro,
    String? erroGrade,
  }) {
    return MapaTempoState(
      granjaId: granjaId ?? this.granjaId,
      granjas: granjas ?? this.granjas,
      manifest: manifest ?? this.manifest,
      grade: limparGrade ? null : (grade ?? this.grade),
      alertas: alertas ?? this.alertas,
      raster: limparRaster ? null : (raster ?? this.raster),
      vento: vento ?? this.vento,
      frame: frame ?? this.frame,
      tocando: tocando ?? this.tocando,
      internetRuim: internetRuim ?? this.internetRuim,
      carregando: carregando ?? this.carregando,
      erro: erro,
      erroGrade: erroGrade,
    );
  }

  CamadaMapa? get camadaRaster =>
      raster == null ? null : manifest?.camada(raster!);

  /// Particulas so com o vento ligado, grade disponivel e fora do modo
  /// internet ruim.
  bool get particulasAtivas =>
      vento && grade != null && (manifest?.particulas ?? false) && !internetRuim;

  /// A linha do tempo segue a camada de satelite (frames de 10 min) ou, sem
  /// ela, a grade do modelo (horaria, passado e previsao).
  bool get linhaDoSatelite => camadaRaster?.grupo == 'nuvens';

  List<FrameMapa> get framesNuvens {
    final c = camadaRaster;
    if (c == null || c.grupo != 'nuvens') return const [];
    final max = manifest?.maxFrames ?? c.frames.length;
    return c.frames.length > max
        ? c.frames.sublist(c.frames.length - max)
        : c.frames;
  }

  List<DateTime> get linhaDoTempo {
    if (linhaDoSatelite) return framesNuvens.map((f) => f.t).toList();
    if ((camadaRaster?.grupo == 'campo' || vento) && grade != null) {
      return grade!.tempos;
    }
    return const [];
  }

  int get frameValido {
    final n = linhaDoTempo.length;
    if (n == 0) return 0;
    return frame.clamp(0, n - 1);
  }

  FrameMapa? get frameNuvens {
    final fs = framesNuvens;
    return fs.isEmpty ? null : fs[frameValido.clamp(0, fs.length - 1)];
  }

  /// Indice da grade correspondente ao instante exibido.
  int get indiceGrade {
    final g = grade;
    if (g == null || g.tempos.isEmpty) return 0;
    if (!linhaDoSatelite) return frameValido.clamp(0, g.tempos.length - 1);
    final alvo = frameNuvens?.t ?? DateTime.now().toUtc();
    var melhor = 0;
    for (var i = 0; i < g.tempos.length; i++) {
      if (g.tempos[i].difference(alvo).abs() <
          g.tempos[melhor].difference(alvo).abs()) {
        melhor = i;
      }
    }
    return melhor;
  }

  /// Pode animar: o manifest permite (nao no modo internet ruim) e ha frames.
  bool get podeAnimar =>
      (manifest?.animar ?? false) && !internetRuim && linhaDoTempo.length > 1;
}

/// Controla a tela: carrega manifest, grade e alertas, camadas, linha do
/// tempo e animacao. Nunca simula dado (MET-001): em falha, mostra o erro.
class MapaTempoNotifier extends StateNotifier<MapaTempoState> {
  final MapaTempoApi _api;
  Timer? _timer;

  /// Tempo do manifest acima do qual o modo internet ruim liga sozinho.
  static const limiteLento = Duration(seconds: 4);
  static const passoAnimacao = Duration(milliseconds: 700);
  bool _escolhaManual = false;

  MapaTempoNotifier(this._api) : super(const MapaTempoState());

  /// Abre o mapa pela granja ou pelo galpao (tela de clima).
  Future<void> iniciar({String? granjaId, String? galpaoId}) async {
    state = state.copyWith(carregando: true);
    var id = (granjaId != null && granjaId.isNotEmpty) ? granjaId : null;
    List<GranjaResumo> granjas = const [];
    try {
      granjas = await _api.granjas();
      if (id == null && galpaoId != null && galpaoId.isNotEmpty) {
        id = await _api.granjaDoGalpao(galpaoId);
      }
    } catch (_) {
      // Sem a lista, o mapa ainda abre se a granja veio na rota.
    }
    if (!mounted) return;
    id ??= granjas
        .where((g) => g.lat != null && g.lon != null)
        .map((g) => g.id)
        .firstOrNull;
    id ??= granjas.map((g) => g.id).firstOrNull;
    if (id == null) {
      state = state.copyWith(
        carregando: false,
        granjas: granjas,
        erro: kErroSemGranja,
      );
      return;
    }
    state = state.copyWith(granjaId: id, granjas: granjas);
    await carregar();
  }

  Future<void> carregar() async {
    final id = state.granjaId;
    if (id == null) return;
    _pararTimer();
    state = state.copyWith(carregando: true, tocando: false, limparGrade: true);
    final sw = Stopwatch()..start();
    ManifestMapa man;
    try {
      man = await _api.manifest(id, baixa: state.internetRuim);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(carregando: false, erro: _mensagem(e));
      return;
    }
    sw.stop();
    if (!mounted) return;
    if (!state.internetRuim && !_escolhaManual && sw.elapsed > limiteLento) {
      // Rede lenta: recarrega com menos frames e tiles menores.
      state = state.copyWith(internetRuim: true);
      return carregar();
    }
    state = state.copyWith(manifest: man, carregando: false);
    state = state.copyWith(frame: _frameAgora());
    await Future.wait([_carregarGrade(id), _carregarAlertas(id)]);
  }

  Future<void> _carregarGrade(String id) async {
    try {
      final g = await _api.grade(id, baixa: state.internetRuim);
      if (!mounted) return;
      state = state.copyWith(grade: g);
      if (!state.linhaDoSatelite) state = state.copyWith(frame: _frameAgora());
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(erroGrade: _mensagem(e));
    }
  }

  Future<void> _carregarAlertas(String id) async {
    try {
      final a = await _api.alertas(id);
      if (mounted) state = state.copyWith(alertas: a);
    } catch (_) {
      // Os alertas nao bloqueiam o mapa.
    }
  }

  String _mensagem(Object e) {
    if (e is NetworkException) return 'Sem conexão. Tente novamente.';
    if (e is ServerException && e.message.isNotEmpty) return e.message;
    return 'Mapa de tempo indisponível no momento.';
  }

  int _frameAgora() {
    if (state.linhaDoSatelite) return state.linhaDoTempo.length - 1;
    return state.grade?.indiceAgora ?? 0;
  }

  Future<void> selecionarGranja(String id) async {
    if (id == state.granjaId) return;
    state = state.copyWith(granjaId: id, alertas: const []);
    await carregar();
  }

  /// Seleciona a camada raster principal (null desliga). So uma por vez.
  void selecionarRaster(String? id) {
    _pararTimer();
    state = id == null || id == state.raster
        ? state.copyWith(limparRaster: true, tocando: false)
        : state.copyWith(raster: id, tocando: false);
    state = state.copyWith(frame: _frameAgora());
  }

  void alternarVento() {
    state = state.copyWith(vento: !state.vento);
    if (!state.linhaDoSatelite) state = state.copyWith(frame: _frameAgora());
  }

  void definirFrame(int i) {
    state = state.copyWith(frame: i);
  }

  void alternarPlay() {
    if (state.tocando) {
      _pararTimer();
      state = state.copyWith(tocando: false);
      return;
    }
    if (!state.podeAnimar) return;
    state = state.copyWith(tocando: true);
    _timer = Timer.periodic(passoAnimacao, (_) => avancar());
  }

  /// Avanca um frame (volta ao inicio no fim).
  void avancar() {
    final n = state.linhaDoTempo.length;
    if (n == 0) return;
    state = state.copyWith(frame: (state.frameValido + 1) % n);
  }

  Future<void> definirInternetRuim(bool v) async {
    _escolhaManual = true;
    if (v == state.internetRuim) return;
    state = state.copyWith(internetRuim: v);
    await carregar();
  }

  void _pararTimer() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _pararTimer();
    super.dispose();
  }
}

final mapaTempoProvider =
    StateNotifierProvider.autoDispose<MapaTempoNotifier, MapaTempoState>(
  (ref) => MapaTempoNotifier(ref.watch(mapaTempoApiProvider)),
);
