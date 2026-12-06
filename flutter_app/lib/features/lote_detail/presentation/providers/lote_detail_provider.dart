import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/home/data/lote_local.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/indicadores.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/grafico_data.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/finalizar_lote_payload.dart';

// ── Estado ──────────────────────────────────────────────────────────────

class LoteDetailState {
  final bool isLoading;
  final Lote? lote;
  final Indicadores? indicadores;
  final DadosGraficoPeso? dadosGraficoPeso;
  final DadosGraficoMortalidade? dadosGraficoMortalidade;
  final String? errorMessage;
  final bool isFinalizando;
  final String? successMessage;

  const LoteDetailState({
    this.isLoading = false,
    this.lote,
    this.indicadores,
    this.dadosGraficoPeso,
    this.dadosGraficoMortalidade,
    this.errorMessage,
    this.isFinalizando = false,
    this.successMessage,
  });

  LoteDetailState copyWith({
    bool? isLoading,
    Lote? lote,
    Indicadores? indicadores,
    DadosGraficoPeso? dadosGraficoPeso,
    DadosGraficoMortalidade? dadosGraficoMortalidade,
    String? errorMessage,
    bool? isFinalizando,
    String? successMessage,
  }) {
    return LoteDetailState(
      isLoading: isLoading ?? this.isLoading,
      lote: lote ?? this.lote,
      indicadores: indicadores ?? this.indicadores,
      dadosGraficoPeso: dadosGraficoPeso ?? this.dadosGraficoPeso,
      dadosGraficoMortalidade:
          dadosGraficoMortalidade ?? this.dadosGraficoMortalidade,
      errorMessage: errorMessage,
      isFinalizando: isFinalizando ?? this.isFinalizando,
      successMessage: successMessage,
    );
  }
}

// ── Notifier ────────────────────────────────────────────────────────────

class LoteDetailNotifier extends StateNotifier<LoteDetailState> {
  final ApiClient _api;
  final String _loteId;

  /// Lote lido do aparelho (offline-first, P2-B): sem rede, ou com o lote
  /// criado offline ainda nao enviado, a tela mostra o lote e aceita
  /// registros; so os indicadores esperam o servidor. [SYNC-007]
  final Future<Lote?> Function()? _localLote;
  DateTime? _lastFetchIndicadores;

  LoteDetailNotifier({
    required ApiClient api,
    required String loteId,
    Future<Lote?> Function()? localLote,
  })  : _api = api,
        _loteId = loteId,
        _localLote = localLote,
        super(const LoteDetailState());

  /// Sem o servidor: usa o lote do aparelho, se houver.
  Future<bool> _usarLoteLocal(String mensagem) async {
    final local = await _localLote?.call();
    if (local == null || !mounted) return false;
    state = state.copyWith(isLoading: false, lote: local, errorMessage: mensagem);
    return true;
  }

  /// Busca dados do lote e indicadores.
  /// Cache de 5 minutos para indicadores.
  Future<void> fetchIndicadores({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _lastFetchIndicadores != null &&
        now.difference(_lastFetchIndicadores!).inMinutes < 5 &&
        state.indicadores != null) {
      return;
    }

    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final loteResponse = await _api.apiGet<Lote>(
        '/lotes/$_loteId',
        fromJson: (json) => Lote.fromJson(json as Map<String, dynamic>),
      );

      final indicadoresResponse = await _api.apiGet<Indicadores>(
        '/lotes/$_loteId/indicadores',
        fromJson: (json) =>
            Indicadores.fromJson(json as Map<String, dynamic>),
      );

      if (!mounted) return;
      _lastFetchIndicadores = now;
      state = state.copyWith(
        isLoading: false,
        lote: loteResponse.data,
        indicadores: indicadoresResponse.data,
      );
    } on NetworkException {
      if (await _usarLoteLocal(
          'Sem conexão: os indicadores aparecem quando houver sinal. Os registros podem ser feitos normalmente.')) {
        return;
      }
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage:
            'Sem conexao. Verifique sua internet e tente novamente.',
      );
    } on ServerException catch (e) {
      if (e.statusCode == 404 &&
          await _usarLoteLocal(
              'Lote ainda não enviado ao servidor: os indicadores aparecem depois do envio.')) {
        return;
      }
      if (!mounted) return;
      final semAcesso = e.statusCode == 403 || e.statusCode == 404;
      state = state.copyWith(
        isLoading: false,
        errorMessage: semAcesso
            ? 'Você não tem acesso a este lote.'
            : 'Erro ao carregar indicadores. Tente novamente.',
      );
    } catch (e) {
      debugPrint('[LoteDetailNotifier] Erro ao buscar indicadores: $e');
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Erro ao carregar indicadores. Tente novamente.',
      );
    }
  }

  /// Busca dados para o grafico de evolucao de peso (DOM-025).
  ///
  /// Usa /relatorio/pesagens, que vem em ordem crescente de data e traz o
  /// peso padrao da linhagem na idade de cada pesagem (curva geometrica,
  /// D23): as duas series ficam alinhadas por pesagem.
  Future<void> fetchDadosGraficoPeso() async {
    if (state.dadosGraficoPeso != null) return;

    try {
      final response = await _api.apiGet<List<Map<String, dynamic>>>(
        '/lotes/$_loteId/relatorio/pesagens',
        fromJson: (json) => (json as List<dynamic>?)
                ?.map((e) => e as Map<String, dynamic>)
                .toList() ??
            [],
      );
      if (!mounted) return;
      state = state.copyWith(dadosGraficoPeso: montarGraficoPeso(response.data));
    } catch (e) {
      debugPrint('[LoteDetailNotifier] Erro ao buscar grafico peso: $e');
    }
  }

  /// Busca dados para o grafico de mortalidade (DOM-024): baixas agregadas
  /// por dia, em ordem crescente, com o acumulado calculado no backend.
  Future<void> fetchDadosGraficoMortalidade() async {
    if (state.dadosGraficoMortalidade != null) return;

    try {
      final response = await _api.apiGet<List<Map<String, dynamic>>>(
        '/lotes/$_loteId/relatorio/mortalidade',
        fromJson: (json) => (json as List<dynamic>?)
                ?.map((e) => e as Map<String, dynamic>)
                .toList() ??
            [],
      );
      if (!mounted) return;
      state = state.copyWith(
          dadosGraficoMortalidade: montarGraficoMortalidade(response.data));
    } catch (e) {
      debugPrint(
          '[LoteDetailNotifier] Erro ao buscar grafico mortalidade: $e');
    }
  }

  /// Finaliza o lote (D22). Em 409 LOTE_EM_CARENCIA devolve
  /// [FinalizacaoEmCarencia] para a tela pedir a justificativa (D26).
  Future<ResultadoFinalizacao> finalizarLote(FinalizarLotePayload payload) async {
    state = state.copyWith(isFinalizando: true, errorMessage: null);

    try {
      final resp = await _api.apiPatch<Map<String, dynamic>>(
        '/lotes/$_loteId/finalizar',
        data: payload.toJson(),
        fromJson: (json) => json as Map<String, dynamic>,
      );

      if (!mounted) return const FinalizacaoErro('Tela fechada.');
      _lastFetchIndicadores = null;
      state = state.copyWith(
        isFinalizando: false,
        successMessage: 'Lote finalizado com sucesso!',
      );
      return FinalizacaoOk(resp.data['fechamento'] as Map<String, dynamic>?);
    } on NetworkException {
      if (!mounted) return const FinalizacaoErro(kMsgNaoSalvoSemConexao);
      state = state.copyWith(
        isFinalizando: false,
        errorMessage: kMsgNaoSalvoSemConexao,
      );
      return const FinalizacaoErro(kMsgNaoSalvoSemConexao);
    } on ServerException catch (e) {
      if (!mounted) return FinalizacaoErro(e.message);
      if (e.code == 'LOTE_EM_CARENCIA') {
        state = state.copyWith(isFinalizando: false);
        return FinalizacaoEmCarencia(medicamentosEmCarencia(e.details));
      }
      state = state.copyWith(isFinalizando: false, errorMessage: e.message);
      return FinalizacaoErro(e.message);
    } catch (e) {
      debugPrint('[LoteDetailNotifier] Erro ao finalizar lote: $e');
      const msg = 'Erro ao finalizar lote. Tente novamente.';
      if (!mounted) return const FinalizacaoErro(msg);
      state = state.copyWith(isFinalizando: false, errorMessage: msg);
      return const FinalizacaoErro(msg);
    }
  }

  /// Limpa mensagens de sucesso/erro.
  void clearMessages() {
    state = state.copyWith(errorMessage: null, successMessage: null);
  }

  /// Invalida o cache para forcar recarregamento na proxima chamada.
  void invalidateCache() {
    _lastFetchIndicadores = null;
    state = LoteDetailState(lote: state.lote);
  }
}

// ── Montagem dos graficos (funcoes puras, testaveis) ────────────────────

String _rotuloDia(Map<String, dynamic> p) {
  final dias = (p['dias_vida'] as num?)?.toInt();
  if (dias != null) return 'D$dias';
  return p['data'] as String? ?? '';
}

/// Peso real x padrao da linhagem por pesagem, em ordem de idade (DOM-025).
DadosGraficoPeso montarGraficoPeso(List<Map<String, dynamic>> pontos) {
  final ordenados = List<Map<String, dynamic>>.from(pontos)
    ..sort((a, b) => ((a['dias_vida'] as num?) ?? 0)
        .compareTo((b['dias_vida'] as num?) ?? 0));
  final real = <PontoGrafico>[];
  final padrao = <PontoGrafico>[];
  for (final p in ordenados) {
    final rotulo = _rotuloDia(p);
    real.add(PontoGrafico(
        label: rotulo, valor: (p['peso_medio'] as num?)?.toDouble() ?? 0));
    final pad = (p['peso_padrao_g'] as num?)?.toDouble();
    if (pad != null) padrao.add(PontoGrafico(label: rotulo, valor: pad));
  }
  // So exibe a curva padrao se houver para todas as pesagens (indices alinhados).
  return DadosGraficoPeso(
    pesoReal: real,
    pesoBenchmark: padrao.length == real.length ? padrao : const [],
  );
}

/// Baixas diarias e acumuladas, em ordem de data (DOM-024).
DadosGraficoMortalidade montarGraficoMortalidade(List<Map<String, dynamic>> pontos) {
  final ordenados = List<Map<String, dynamic>>.from(pontos)
    ..sort((a, b) => (a['data'] as String? ?? '').compareTo(b['data'] as String? ?? ''));
  return DadosGraficoMortalidade(
    mortalidadeDiaria: [
      for (final p in ordenados)
        PontoGrafico(label: _rotuloDia(p), valor: (p['quantidade'] as num?)?.toDouble() ?? 0),
    ],
    mortalidadeAcumulada: [
      for (final p in ordenados)
        PontoGrafico(label: _rotuloDia(p), valor: (p['acumulado'] as num?)?.toDouble() ?? 0),
    ],
  );
}

/// Lista legivel dos medicamentos em carencia (details do 409 LOTE_EM_CARENCIA).
List<String> medicamentosEmCarencia(Map<String, dynamic> details) {
  final meds = details['medicamentos'];
  if (meds is! List) return const [];
  return [
    for (final m in meds)
      if (m is Map<String, dynamic>)
        m['liberacao_em'] is String && (m['liberacao_em'] as String).length >= 10
            ? '${m['medicamento']} (liberação ${_dataBr(m['liberacao_em'] as String)})'
            : '${m['medicamento']} (em tratamento)',
  ];
}

String _dataBr(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

// ── Provider ────────────────────────────────────────────────────────────

final loteDetailProvider = StateNotifierProvider.autoDispose.family<LoteDetailNotifier,
    LoteDetailState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    final api = ref.watch(apiClientProvider);
    final repo = ref.watch(syncedRecordsProvider);
    return LoteDetailNotifier(
      api: api,
      loteId: loteId,
      localLote: () async {
        final rec = await repo.get(SyncEntity.lote, loteId);
        return rec == null ? null : Lote.fromJson(await enrichLoteLocal(repo, rec));
      },
    );
  },
);
