import 'dart:math' as math;
import 'dart:ui' show Color;

/// Modelos do mapa de tempo (D50, P3-A). Espelham o JSON de
/// `GET /granjas/{id}/clima/mapa/manifest`, `/grade` e `/aproximacao`.

double? _d(dynamic v) => (v as num?)?.toDouble();

/// Ponto da paleta da legenda.
class Parada {
  final double valor;
  final Color cor;
  const Parada(this.valor, this.cor);

  factory Parada.fromJson(Map<String, dynamic> j) =>
      Parada(_d(j['valor']) ?? 0, corHex(j['cor'] as String? ?? '#000000'));
}

/// Converte `#RRGGBB` em [Color] opaca.
Color corHex(String hex) {
  var h = hex.replaceFirst('#', '');
  if (h.length == 6) h = 'FF$h';
  return Color(int.tryParse(h, radix: 16) ?? 0xFF000000);
}

/// Paleta de uma camada. O backend manda as paradas; o app interpola.
class Legenda {
  final String unidade;
  final List<Parada> paradas;
  const Legenda({required this.unidade, required this.paradas});

  factory Legenda.fromJson(Map<String, dynamic> j) => Legenda(
        unidade: j['unidade'] as String? ?? '',
        paradas: ((j['paradas'] as List?) ?? const [])
            .map((e) => Parada.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  /// Cor do valor por interpolacao linear entre as paradas (satura nas pontas).
  Color corPara(double v) {
    if (paradas.isEmpty) return const Color(0x00000000);
    if (v <= paradas.first.valor) return paradas.first.cor;
    for (var i = 1; i < paradas.length; i++) {
      final a = paradas[i - 1], b = paradas[i];
      if (v <= b.valor) {
        final t = (v - a.valor) / (b.valor - a.valor);
        return Color.lerp(a.cor, b.cor, t)!;
      }
    }
    return paradas.last.cor;
  }
}

/// Instante de uma camada.
class FrameMapa {
  final DateTime t;
  final String kind; // obs | prev
  final String url;
  const FrameMapa({required this.t, required this.kind, this.url = ''});

  factory FrameMapa.fromJson(Map<String, dynamic> j) => FrameMapa(
        t: DateTime.parse(j['t'] as String).toUtc(),
        kind: j['kind'] as String? ?? 'obs',
        url: j['url'] as String? ?? '',
      );
}

/// Camada do mapa.
class CamadaMapa {
  final String id;
  final String titulo;
  final String tipo; // tiles | grade | particulas
  final String grupo; // nuvens | campo | vento | base
  final String? variavel;
  final int maxZoom;
  final List<FrameMapa> frames;
  final Legenda? legenda;
  final String atribuicao;
  final String? nota;

  const CamadaMapa({
    required this.id,
    required this.titulo,
    required this.tipo,
    required this.grupo,
    this.variavel,
    this.maxZoom = 19,
    this.frames = const [],
    this.legenda,
    this.atribuicao = '',
    this.nota,
  });

  bool get raster => grupo == 'nuvens' || grupo == 'campo';

  factory CamadaMapa.fromJson(Map<String, dynamic> j) => CamadaMapa(
        id: j['id'] as String? ?? '',
        titulo: j['titulo'] as String? ?? '',
        tipo: j['tipo'] as String? ?? '',
        grupo: j['grupo'] as String? ?? '',
        variavel: j['variavel'] as String?,
        maxZoom: (j['max_zoom'] as num?)?.toInt() ?? 19,
        frames: ((j['frames'] as List?) ?? const [])
            .map((e) => FrameMapa.fromJson(e as Map<String, dynamic>))
            .toList(),
        legenda: j['legenda'] == null
            ? null
            : Legenda.fromJson(j['legenda'] as Map<String, dynamic>),
        atribuicao: j['atribuicao'] as String? ?? '',
        nota: j['nota'] as String?,
      );
}

/// Marcador (granja ou galpao).
class LocalMapa {
  final String id;
  final String nome;
  final String tipo;
  final double lat;
  final double lon;
  final double? orientacaoGraus;
  final double? comprimentoM;
  final double? larguraM;

  const LocalMapa({
    required this.id,
    required this.nome,
    required this.tipo,
    required this.lat,
    required this.lon,
    this.orientacaoGraus,
    this.comprimentoM,
    this.larguraM,
  });

  factory LocalMapa.fromJson(Map<String, dynamic> j) => LocalMapa(
        id: j['id']?.toString() ?? '',
        nome: j['nome'] as String? ?? '',
        tipo: j['tipo'] as String? ?? '',
        lat: _d(j['lat']) ?? 0,
        lon: _d(j['lon']) ?? 0,
        orientacaoGraus: _d(j['orientacao_graus']),
        comprimentoM: _d(j['comprimento_m']),
        larguraM: _d(j['largura_m']),
      );
}

/// Manifest do mapa de uma granja.
class ManifestMapa {
  final DateTime geradoEm;
  final String qualidade;
  final LocalMapa granja;
  final List<LocalMapa> galpoes;
  final CamadaMapa base;
  final List<CamadaMapa> camadas;
  final String gradeUrl;
  final bool animar;
  final bool particulas;
  final int maxFrames;
  final double raioAlertaKm;
  final String atribuicao;

  const ManifestMapa({
    required this.geradoEm,
    required this.qualidade,
    required this.granja,
    required this.galpoes,
    required this.base,
    required this.camadas,
    required this.gradeUrl,
    required this.animar,
    required this.particulas,
    required this.maxFrames,
    required this.raioAlertaKm,
    required this.atribuicao,
  });

  factory ManifestMapa.fromJson(Map<String, dynamic> j) => ManifestMapa(
        geradoEm: DateTime.tryParse(j['gerado_em'] as String? ?? '')?.toUtc() ??
            DateTime.now().toUtc(),
        qualidade: j['qualidade'] as String? ?? 'normal',
        granja: LocalMapa.fromJson(j['granja'] as Map<String, dynamic>),
        galpoes: ((j['galpoes'] as List?) ?? const [])
            .map((e) => LocalMapa.fromJson(e as Map<String, dynamic>))
            .toList(),
        base: CamadaMapa.fromJson(j['base'] as Map<String, dynamic>),
        camadas: ((j['camadas'] as List?) ?? const [])
            .map((e) => CamadaMapa.fromJson(e as Map<String, dynamic>))
            .toList(),
        gradeUrl: j['grade_url'] as String? ?? '',
        animar: j['animar'] as bool? ?? false,
        particulas: j['particulas'] as bool? ?? false,
        maxFrames: (j['max_frames_animacao'] as num?)?.toInt() ?? 6,
        raioAlertaKm: _d(j['raio_alerta_km']) ?? 50,
        atribuicao: j['atribuicao'] as String? ?? '',
      );

  CamadaMapa? camada(String id) {
    for (final c in camadas) {
      if (c.id == id) return c;
    }
    return null;
  }
}

/// Grade do modelo (Open-Meteo): valores por tempo e ponto, `null` = ausente.
class GradeMapa {
  final double sul, oeste, norte, leste;
  final int nx, ny;
  final List<double> lats; // sul -> norte
  final List<double> lons; // oeste -> leste
  final List<DateTime> tempos;
  final int indiceAgora;
  final Map<String, List<List<double?>>> variaveis; // var -> [t][j*nx+i]
  final DateTime atualizadoEm;
  final bool stale;

  const GradeMapa({
    required this.sul,
    required this.oeste,
    required this.norte,
    required this.leste,
    required this.nx,
    required this.ny,
    required this.lats,
    required this.lons,
    required this.tempos,
    required this.indiceAgora,
    required this.variaveis,
    required this.atualizadoEm,
    this.stale = false,
  });

  factory GradeMapa.fromJson(Map<String, dynamic> j) {
    final bbox = (j['bbox'] as List).map((e) => (e as num).toDouble()).toList();
    final vars = <String, List<List<double?>>>{};
    ((j['variaveis'] as Map?) ?? const {}).forEach((k, v) {
      vars[k as String] = (v as List)
          .map((linha) => (linha as List).map(_d).toList())
          .toList();
    });
    return GradeMapa(
      sul: bbox[0],
      oeste: bbox[1],
      norte: bbox[2],
      leste: bbox[3],
      nx: (j['nx'] as num).toInt(),
      ny: (j['ny'] as num).toInt(),
      lats: (j['lats'] as List).map((e) => (e as num).toDouble()).toList(),
      lons: (j['lons'] as List).map((e) => (e as num).toDouble()).toList(),
      tempos: ((j['tempos'] as List?) ?? const [])
          .map((e) => DateTime.parse(e as String).toUtc())
          .toList(),
      indiceAgora: (j['indice_agora'] as num?)?.toInt() ?? 0,
      variaveis: vars,
      atualizadoEm:
          DateTime.tryParse(j['atualizado_em'] as String? ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      stale: j['stale'] as bool? ?? false,
    );
  }

  bool contem(double lat, double lon) =>
      lat >= sul && lat <= norte && lon >= oeste && lon <= leste;

  /// Valor da variavel no ponto (lat, lon) por interpolacao bilinear.
  /// `null` fora da grade ou se algum vizinho estiver ausente (nunca inventa).
  double? valor(String variavel, int tempo, double lat, double lon) {
    final campo = variaveis[variavel];
    if (campo == null || tempo < 0 || tempo >= campo.length) return null;
    if (!contem(lat, lon) || nx < 2 || ny < 2) return null;
    final fx = (lon - oeste) / (leste - oeste) * (nx - 1);
    final fy = (lat - sul) / (norte - sul) * (ny - 1);
    final i0 = math.min(fx.floor(), nx - 2), j0 = math.min(fy.floor(), ny - 2);
    final tx = fx - i0, ty = fy - j0;
    final linha = campo[tempo];
    double? at(int i, int j) => linha[j * nx + i];
    final a = at(i0, j0), b = at(i0 + 1, j0), c = at(i0, j0 + 1), d = at(i0 + 1, j0 + 1);
    if (a == null || b == null || c == null || d == null) return null;
    final s = a + (b - a) * tx;
    final n = c + (d - c) * tx;
    return s + (n - s) * ty;
  }
}

/// Alerta de aproximacao vigente.
class AlertaAproximacao {
  final String id;
  final String tipo; // chuva | calor
  final String severidade; // media | alta
  final String mensagem;
  final double? distanciaKm;
  final int? direcaoGraus;
  final int? etaMin;

  const AlertaAproximacao({
    required this.id,
    required this.tipo,
    required this.severidade,
    required this.mensagem,
    this.distanciaKm,
    this.direcaoGraus,
    this.etaMin,
  });

  factory AlertaAproximacao.fromJson(Map<String, dynamic> j) =>
      AlertaAproximacao(
        id: j['id']?.toString() ?? '',
        tipo: j['tipo'] as String? ?? '',
        severidade: j['severidade'] as String? ?? 'media',
        mensagem: j['mensagem'] as String? ?? '',
        distanciaKm: _d(j['distancia_km']),
        direcaoGraus: (j['direcao_graus'] as num?)?.toInt(),
        etaMin: (j['eta_min'] as num?)?.toInt(),
      );
}
