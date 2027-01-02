import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:egranja_flutter/core/di/provider_cache.dart';

import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/features/ia/domain/entities/ia_mensagem.dart';

/// Tempo máximo de espera pela resposta da IA. O servidor espera o provedor
/// por até 45 s (D141); a margem cobre rede móvel lenta.
const tempoLimiteIA = Duration(seconds: 90);

/// Texto claro para cada falha ao falar com a IA (D141). [consentimento] diz
/// se a falha se resolve dando a permissão de IA externa (LGPD, D60).
@visibleForTesting
({String texto, bool consentimento}) mensagemErroIA(Object e) {
  if (e is NetworkException) {
    if (e.code == 'TIMEOUT') {
      return (
        texto: 'A IA demorou demais para responder. Tente de novo em instantes; '
            'perguntas mais curtas costumam ser respondidas mais rápido.',
        consentimento: false,
      );
    }
    return (
      texto: 'Sem conexão com a internet. A pergunta não foi enviada; '
          'tente de novo quando o celular estiver online.',
      consentimento: false,
    );
  }
  if (e is ServerException) {
    switch (e.code) {
      case 'CONSENTIMENTO_NECESSARIO':
        return (
          texto: 'Para responder, o assistente precisa da sua permissão para '
              'enviar os números do lote ao serviço de IA.',
          consentimento: true,
        );
      case 'IA_INDISPONIVEL':
      case 'IA_TEMPO_ESGOTADO':
      case 'IA_LIMITE_DIARIO':
      case 'IA_RECUSOU':
      case 'IA_REQUISICAO_INVALIDA':
        return (texto: e.message, consentimento: false);
    }
    if (e.statusCode == 403) {
      return (
        texto: 'Seu perfil não pode usar o assistente neste lote. '
            'Fale com o proprietário da granja.',
        consentimento: false,
      );
    }
    return (texto: e.message, consentimento: false);
  }
  if (e is AuthException) return (texto: e.message, consentimento: false);
  return (
    texto: 'Não foi possível falar com o assistente agora. Tente de novo.',
    consentimento: false,
  );
}

// ── Estado ──────────────────────────────────────────────────────────────

/// Estado imutável do chat com IA.
class IAAssistenteState {
  final List<IAMensagem> mensagens;
  final bool isCarregandoHistorico;
  final bool isEnviando;
  final String? errorMessage;

  /// Pergunta que falhou e pode ser reenviada com "Tentar de novo".
  final String? perguntaPendente;

  /// A última falha pede a permissão de IA externa (LGPD).
  final bool precisaConsentimento;

  const IAAssistenteState({
    this.mensagens = const [],
    this.isCarregandoHistorico = false,
    this.isEnviando = false,
    this.errorMessage,
    this.perguntaPendente,
    this.precisaConsentimento = false,
  });

  IAAssistenteState copyWith({
    List<IAMensagem>? mensagens,
    bool? isCarregandoHistorico,
    bool? isEnviando,
    String? errorMessage,
    String? perguntaPendente,
    bool? precisaConsentimento,
  }) {
    return IAAssistenteState(
      mensagens: mensagens ?? this.mensagens,
      isCarregandoHistorico:
          isCarregandoHistorico ?? this.isCarregandoHistorico,
      isEnviando: isEnviando ?? this.isEnviando,
      errorMessage: errorMessage,
      perguntaPendente: perguntaPendente,
      precisaConsentimento: precisaConsentimento ?? false,
    );
  }
}

// ── Notifier ────────────────────────────────────────────────────────────

/// Gerenciador de estado do assistente IA.
///
/// Carrega o histórico de mensagens e envia perguntas para a IA.
class IAAssistenteNotifier extends StateNotifier<IAAssistenteState> {
  final ApiClient _api;
  final String _loteId;

  IAAssistenteNotifier({
    required ApiClient api,
    required String loteId,
  })  : _api = api,
        _loteId = loteId,
        super(const IAAssistenteState());

  /// Carrega o histórico (GET /lotes/{id}/ia/historico). O backend devolve a
  /// interação mais recente primeiro; a conversa é mostrada em ordem
  /// cronológica, com a última troca embaixo (D141).
  Future<void> carregarHistorico() async {
    state = state.copyWith(isCarregandoHistorico: true);

    try {
      final response = await _api.apiGet<List<IAMensagem>>(
        '/lotes/$_loteId/ia/historico',
        fromJson: (json) => json == null
            ? <IAMensagem>[]
            : IAMensagem.conversaDoHistorico(json as List<dynamic>),
      );

      if (!mounted) return;
      state = state.copyWith(
        isCarregandoHistorico: false,
        mensagens: response.data,
      );
    } on NetworkException {
      if (!mounted) return;
      state = state.copyWith(
        isCarregandoHistorico: false,
        errorMessage: 'Sem conexão. Não foi possível carregar a conversa.',
      );
    } catch (e) {
      debugPrint('[IAAssistenteNotifier] Erro ao carregar historico: $e');
      if (!mounted) return;
      state = state.copyWith(
        isCarregandoHistorico: false,
        errorMessage: 'Não foi possível carregar a conversa.',
      );
    }
  }

  /// Envia uma pergunta para a IA e aguarda a resposta.
  ///
  /// A pergunta aparece na hora; a resposta (ou o motivo da falha) entra
  /// quando o servidor responde.
  Future<void> enviarMensagem(String pergunta) async {
    final texto = pergunta.trim();
    if (texto.isEmpty || state.isEnviando) return;

    final userMessage = IAMensagem(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      remetente: 'usuario',
      texto: texto,
      timestamp: DateTime.now(),
    );
    state = state.copyWith(
      mensagens: [...state.mensagens, userMessage],
      isEnviando: true,
    );
    await _consultar(texto);
  }

  /// Reenvia a pergunta que falhou (sem repetir a bolha do usuário).
  Future<void> tentarDeNovo() async {
    final pergunta = state.perguntaPendente;
    if (pergunta == null || state.isEnviando) return;
    state = state.copyWith(
      mensagens: state.mensagens.where((m) => !m.erro).toList(),
      isEnviando: true,
    );
    await _consultar(pergunta);
  }

  Future<void> _consultar(String pergunta) async {
    try {
      final response = await _api.apiPost<Map<String, dynamic>>(
        '/lotes/$_loteId/ia/consultar',
        data: {'pergunta': pergunta},
        fromJson: (json) => json as Map<String, dynamic>,
        receiveTimeout: tempoLimiteIA,
      );

      if (!mounted) return;
      final data = response.data;
      final iaMessage = IAMensagem(
        id: data['id']?.toString() ??
            'ia_${DateTime.now().millisecondsSinceEpoch}',
        remetente: 'ia',
        texto: (data['resposta'] as String? ?? '').trim(),
        timestamp: DateTime.now(),
        provedor: data['provedor'] as String? ?? '',
        ressalva: data['ressalva'] as String? ?? '',
      );

      state = state.copyWith(
        mensagens: [...state.mensagens, iaMessage],
        isEnviando: false,
      );
    } catch (e) {
      if (e is! NetworkException && e is! ServerException) {
        debugPrint('[IAAssistenteNotifier] Erro ao enviar mensagem: $e');
      }
      if (!mounted) return;
      final erro = mensagemErroIA(e);
      state = state.copyWith(
        mensagens: [
          ...state.mensagens,
          IAMensagem(
            id: 'error_${DateTime.now().millisecondsSinceEpoch}',
            remetente: 'ia',
            texto: erro.texto,
            timestamp: DateTime.now(),
            erro: true,
          ),
        ],
        isEnviando: false,
        errorMessage: erro.texto,
        perguntaPendente: pergunta,
        precisaConsentimento: erro.consentimento,
      );
    }
  }

  /// Registra no chat que a pergunta não foi enviada por falta de permissão.
  void consentimentoRecusado(String pergunta) {
    state = state.copyWith(
      mensagens: [
        ...state.mensagens,
        IAMensagem(
          id: 'user_${DateTime.now().millisecondsSinceEpoch}',
          remetente: 'usuario',
          texto: pergunta.trim(),
          timestamp: DateTime.now(),
        ),
        IAMensagem(
          id: 'error_${DateTime.now().millisecondsSinceEpoch}',
          remetente: 'ia',
          texto: 'Sem a sua permissão a pergunta não é enviada ao serviço de IA. '
              'Toque em "Permitir e enviar" quando quiser, ou ajuste em Privacidade.',
          timestamp: DateTime.now(),
          erro: true,
        ),
      ],
      perguntaPendente: pergunta,
      precisaConsentimento: true,
    );
  }

  /// Limpa mensagens de erro.
  void clearMessages() {
    state = state.copyWith();
  }
}

// ── Provider ────────────────────────────────────────────────────────────

/// Provider do [IAAssistenteNotifier] parametrizado por loteId.
final iaAssistenteProvider = StateNotifierProvider.autoDispose.family<IAAssistenteNotifier,
    IAAssistenteState, String>(
  (ref, loteId) {
    ref.cacheForScreen();
    final api = ref.watch(apiClientProvider);
    return IAAssistenteNotifier(api: api, loteId: loteId);
  },
);
