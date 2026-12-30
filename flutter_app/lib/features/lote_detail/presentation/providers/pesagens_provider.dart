import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/network/api_response.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/pesagem.dart';

// ── Estado ──────────────────────────────────────────────────────────────

class PesagensState {
  final List<Pesagem> pesagens;
  final bool isLoading;
  final bool isSaving;
  final PaginationMeta? pagination;
  final String? errorMessage;
  final String? successMessage;

  const PesagensState({
    this.pesagens = const [],
    this.isLoading = false,
    this.isSaving = false,
    this.pagination,
    this.errorMessage,
    this.successMessage,
  });

  PesagensState copyWith({
    List<Pesagem>? pesagens,
    bool? isLoading,
    bool? isSaving,
    PaginationMeta? pagination,
    String? errorMessage,
    String? successMessage,
  }) {
    return PesagensState(
      pesagens: pesagens ?? this.pesagens,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      pagination: pagination ?? this.pagination,
      errorMessage: errorMessage,
      successMessage: successMessage,
    );
  }

  bool get hasMore {
    if (pagination == null) return true;
    return pagination!.page < pagination!.totalPages;
  }
}

// ── Notifier ────────────────────────────────────────────────────────────

/// Pesagens do lote, lidas do aparelho (offline-first, P2-B).
///
/// [criar] grava a pesagem completa no aparelho antes de responder `true`,
/// então a tela pode apagar o rascunho sem perder dado. [SYNC-001]
class PesagensNotifier extends StateNotifier<PesagensState> {
  final SyncedRecords _repo;
  final String _loteId;
  final Future<void> Function()? _sync;
  StreamSubscription<List<Map<String, dynamic>>>? _sub;

  PesagensNotifier({
    required SyncedRecords repo,
    required String loteId,
    Future<void> Function()? sync,
  })  : _repo = repo,
        _loteId = loteId,
        _sync = sync,
        super(const PesagensState()) {
    _sub = _repo.watch(SyncEntity.pesagem, parentId: _loteId).listen(_apply, onError: (_) {});
  }

  void _apply(List<Map<String, dynamic>> rows) {
    if (!mounted) return;
    final list = sortByDateDesc(rows).map(Pesagem.fromJson).toList();
    state = state.copyWith(
      isLoading: false,
      pesagens: list,
      pagination: localPagination(list.length),
      errorMessage: state.errorMessage,
      successMessage: state.successMessage,
    );
  }

  /// Lê as pesagens do aparelho e pede um sync em segundo plano.
  Future<void> fetch() async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      _apply(await _repo.list(SyncEntity.pesagem, parentId: _loteId));
      final sync = _sync;
      if (sync != null) unawaited(sync());
    } catch (e) {
      debugPrint('[PesagensNotifier] Erro ao ler pesagens: $e');
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: 'Erro ao carregar pesagens.');
    }
  }

  /// A lista local já está completa.
  Future<void> loadMore() async {}

  /// Registra a pesagem no aparelho (funciona sem rede).
  ///
  /// [items]: amostras `{quantidade, peso_g}`, com o peso TOTAL da amostra em
  /// gramas inteiros (D24, DOM-018). Se todas as amostras têm 1 ave (e há 2
  /// ou mais), a pesagem é ave a ave e vai como `pesos_g`, com CV e
  /// uniformidade; senão vai em grupo (`items`). O servidor recalcula tudo
  /// (MontarPesagem) e o pull substitui a prévia local.
  Future<bool> criar({
    required String data,
    required List<Map<String, dynamic>> items,
    int? idadeProgramada,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);
    try {
      final id = _repo.newId();
      final amostras = [
        for (final it in items)
          {
            'quantidade': (it['quantidade'] as num).toInt(),
            'peso_g': (it['peso_g'] as num).round(),
          }
      ];
      final qtd = amostras.fold<int>(0, (s, it) => s + (it['quantidade'] as int));
      final peso = amostras.fold<int>(0, (s, it) => s + (it['peso_g'] as int));
      if (qtd <= 0 || peso <= 0) throw ArgumentError('pesagem sem aves');
      final aveAAve = amostras.length >= 2 && amostras.every((it) => it['quantidade'] == 1);
      final payload = <String, dynamic>{
        'lote_id': _loteId,
        'data': data,
        'idade_programada': ?idadeProgramada,
        if (aveAAve) ...{
          'metodo': 'ave_a_ave',
          'pesos_g': [for (final it in amostras) it['peso_g']],
        } else ...{
          'metodo': 'grupo',
          'items': amostras,
        },
      };
      final est = aveAAve
          ? estatisticaPesagem([for (final it in amostras) (it['peso_g'] as int).toDouble()])
          : null;
      await _repo.save(
        entity: SyncEntity.pesagem,
        id: id,
        payload: payload,
        record: {
          'id': id,
          'lote_id': _loteId,
          'data': data,
          'quantidade_total': qtd,
          'peso_total_g': peso,
          'peso_medio_g': _round(peso / qtd, 2),
          'metodo': aveAAve ? 'ave_a_ave' : 'grupo',
          if (est != null) 'cv_pct': est.cvPct,
          if (est != null) 'uniformidade_pct': est.uniformidadePct,
          'items': [
            for (final it in amostras)
              {
                'id': _repo.newId(),
                'quantidade': it['quantidade'],
                'peso_g': it['peso_g'],
                'peso_medio_g': _round((it['peso_g'] as int) / (it['quantidade'] as int), 2),
              }
          ],
          'created_at': nowIsoUtc(),
        },
      );
      if (!mounted) return true;
      state = state.copyWith(isSaving: false, successMessage: msgSalvoNoAparelho('Pesagem salva'));
      return true;
    } catch (e) {
      debugPrint('[PesagensNotifier] Erro ao salvar pesagem: $e');
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: 'Erro ao salvar pesagem. Tente novamente.');
      return false;
    }
  }

  /// Limpa mensagens de sucesso/erro.
  void clearMessages() {
    state = state.copyWith(errorMessage: null, successMessage: null);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

// ── Provider ────────────────────────────────────────────────────────────

final pesagensProvider = StateNotifierProvider.autoDispose.family<PesagensNotifier,
    PesagensState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    return PesagensNotifier(
      repo: ref.watch(syncedRecordsProvider),
      loteId: loteId,
      sync: () async => ref.read(syncProvider.notifier).triggerSync(),
    );
  },
);

// ── Estatística da pesagem ave a ave (D24) ──────────────────────────────

double _round(double v, int casas) {
  final f = math.pow(10, casas);
  return (v * f).round() / f;
}

/// CV (%) e uniformidade (% das aves em ±10% da média) da pesagem ave a ave,
/// com a mesma fórmula do backend (`EstatisticaPesagem`): desvio padrão
/// amostral (n − 1), CV com 2 casas e uniformidade com 1. Serve de prévia
/// offline; o valor oficial vem do servidor no pull.
({double? cvPct, double? uniformidadePct}) estatisticaPesagem(List<double> pesosG) {
  final n = pesosG.length;
  if (n < 2) return (cvPct: null, uniformidadePct: null);
  final media = pesosG.reduce((a, b) => a + b) / n;
  if (media <= 0) return (cvPct: null, uniformidadePct: null);
  var q = 0.0;
  var dentro = 0;
  for (final p in pesosG) {
    q += (p - media) * (p - media);
    if (p >= media * 0.9 && p <= media * 1.1) dentro++;
  }
  final dp = math.sqrt(q / (n - 1));
  return (cvPct: _round(dp / media * 100, 2), uniformidadePct: _round(dentro / n * 100, 1));
}

// ── Painel ao vivo da pesagem (prévia na tela) ──────────────────────────

/// Faixas de leitura do painel (iguais às do servidor quando existem):
/// - peso vs padrão: até 5% abaixo está dentro do esperado; de 5% a 10%
///   abaixo pede atenção; mais de 10% abaixo é o alerta "peso abaixo do
///   padrão" do servidor (< 90%, `LimitePesoAbaixoPct`). Mais de 15% acima
///   também pede atenção: costuma ser data ou pesagem errada.
/// - uniformidade (% em ±10% da média): 80% ou mais é bom; 70% a 80%,
///   atenção; abaixo de 70%, fora do esperado.
/// - CV: até 10% bom; de 10% a 12%, atenção; acima de 12%, fora.
abstract final class FaixasPesagem {
  static const desvioAtencaoPct = -5.0;
  static const desvioCriticoPct = -10.0;
  static const desvioAcimaPct = 15.0;
  static const uniformidadeBoa = 80.0;
  static const uniformidadeMinima = 70.0;
  static const cvBom = 10.0;
  static const cvMaximo = 12.0;

  /// Amostra mínima recomendada para a uniformidade ter valor.
  static const amostraRecomendada = 30;
}

enum NivelPesagem { ok, atencao, critico }

NivelPesagem nivelDesvio(double desvioPct) {
  if (desvioPct < FaixasPesagem.desvioCriticoPct) return NivelPesagem.critico;
  if (desvioPct < FaixasPesagem.desvioAtencaoPct) return NivelPesagem.atencao;
  if (desvioPct > FaixasPesagem.desvioAcimaPct) return NivelPesagem.atencao;
  return NivelPesagem.ok;
}

NivelPesagem nivelUniformidade(double pct) {
  if (pct >= FaixasPesagem.uniformidadeBoa) return NivelPesagem.ok;
  if (pct >= FaixasPesagem.uniformidadeMinima) return NivelPesagem.atencao;
  return NivelPesagem.critico;
}

NivelPesagem nivelCv(double pct) {
  if (pct <= FaixasPesagem.cvBom) return NivelPesagem.ok;
  if (pct <= FaixasPesagem.cvMaximo) return NivelPesagem.atencao;
  return NivelPesagem.critico;
}

/// Resumo calculado na tela enquanto o técnico pesa.
class ResumoPesagem {
  const ResumoPesagem({
    required this.aves,
    required this.pesoTotalG,
    this.cvPct,
    this.uniformidadePct,
    this.padraoG,
  });

  /// Aves pesadas (na pesagem por lote, a soma dos grupos).
  final int aves;
  final double pesoTotalG;

  /// Só na pesagem ave a ave com 2 aves ou mais.
  final double? cvPct;
  final double? uniformidadePct;

  /// Peso padrão da linhagem na idade (g), se houver curva.
  final double? padraoG;

  static const vazio = ResumoPesagem(aves: 0, pesoTotalG: 0);

  bool get temDados => aves > 0 && pesoTotalG > 0;
  double get mediaG => aves > 0 ? pesoTotalG / aves : 0;

  /// Diferença da média para o padrão, em gramas (negativa = abaixo).
  double? get diferencaG =>
      (temDados && padraoG != null && padraoG! > 0) ? mediaG - padraoG! : null;

  /// Diferença em % do padrão, com 1 casa (como `desvio_pct` do servidor).
  double? get diferencaPct {
    final d = diferencaG;
    if (d == null) return null;
    return (d / padraoG! * 1000).round() / 10;
  }

  /// Ave a ave: cada peso (g) é uma ave.
  factory ResumoPesagem.aveAAve(List<double> pesosG, {double? padraoG}) {
    final validos = [for (final p in pesosG) if (p > 0) p];
    final est = estatisticaPesagem(validos);
    return ResumoPesagem(
      aves: validos.length,
      pesoTotalG: validos.fold(0.0, (s, p) => s + p),
      cvPct: est.cvPct,
      uniformidadePct: est.uniformidadePct,
      padraoG: padraoG,
    );
  }

  /// Por lote: grupos (nº de aves, peso total do grupo em g). A média é
  /// ponderada (peso total / aves), como no servidor.
  factory ResumoPesagem.grupos(List<(int, double)> grupos, {double? padraoG}) {
    var aves = 0;
    var peso = 0.0;
    for (final g in grupos) {
      if (g.$1 <= 0 || g.$2 <= 0) continue;
      aves += g.$1;
      peso += g.$2;
    }
    return ResumoPesagem(aves: aves, pesoTotalG: peso, padraoG: padraoG);
  }
}

/// Faixa do histograma: [inicioG, fimG) em gramas e quantas aves caíram nela.
class FaixaHistograma {
  const FaixaHistograma(this.inicioG, this.fimG, this.aves);
  final double inicioG;
  final double fimG;
  final int aves;
}

/// Distribui os pesos em faixas de largura "redonda" (10, 20, 25, 50, 100,
/// 200, 250, 500 ou 1.000 g) para dar cerca de [alvo] barras.
List<FaixaHistograma> histogramaPesos(List<double> pesosG, {int alvo = 8}) {
  final pesos = [for (final p in pesosG) if (p > 0) p];
  if (pesos.isEmpty) return const [];
  final minimo = pesos.reduce(math.min);
  final maximo = pesos.reduce(math.max);
  const larguras = [10.0, 20.0, 25.0, 50.0, 100.0, 200.0, 250.0, 500.0, 1000.0];
  final bruto = (maximo - minimo) / alvo;
  final largura = larguras.firstWhere((l) => l >= bruto, orElse: () => 1000.0);
  final inicio = (minimo / largura).floorToDouble() * largura;
  final n = math.max(1, ((maximo - inicio) / largura).floor() + 1);
  final contagem = List<int>.filled(n, 0);
  for (final p in pesos) {
    final i = math.min(n - 1, ((p - inicio) / largura).floor());
    contagem[i]++;
  }
  return [
    for (var i = 0; i < n; i++)
      FaixaHistograma(inicio + i * largura, inicio + (i + 1) * largura, contagem[i]),
  ];
}
