import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/dropdown_field.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/ia/domain/entities/ia_mensagem.dart';
import 'package:egranja_flutter/features/ia/presentation/providers/ia_assistente_provider.dart';
import 'package:egranja_flutter/features/ia/presentation/providers/ia_status_provider.dart';
import 'package:egranja_flutter/features/ia/presentation/widgets/texto_ia.dart';
import 'package:egranja_flutter/features/privacidade/presentation/widgets/consentimento_ia_externa.dart';

/// Assistente de IA do Granjex: conversa sobre o lote escolhido, com as
/// respostas geradas a partir dos números reais do lote (D141).
class IAAssistenteScreen extends ConsumerStatefulWidget {
  const IAAssistenteScreen({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<IAAssistenteScreen> createState() =>
      _IAAssistenteScreenState();
}

class _IAAssistenteScreenState extends ConsumerState<IAAssistenteScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();

  late String _selectedLoteId;

  static const _sugestoes = [
    'Como está o meu lote?',
    'A mortalidade está normal para a idade?',
    'O peso está dentro do padrão?',
    'Dicas de manejo para o calor',
  ];

  @override
  void initState() {
    super.initState();
    _selectedLoteId = widget.loteId;
    if (_selectedLoteId.isNotEmpty) {
      Future.microtask(() {
        ref
            .read(iaAssistenteProvider(_selectedLoteId).notifier)
            .carregarHistorico();
      });
    }
    Future.microtask(() {
      ref.read(homeProvider.notifier).fetchLotes();
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// Pede a permissão de IA externa quando o status diz que falta (LGPD).
  /// Devolve false se o usuário recusou.
  Future<bool> _garantirConsentimento({bool forcar = false}) async {
    final st = ref.read(iaStatusProvider(_selectedLoteId)).valueOrNull;
    if (st == null || (!st.consentimentoNecessario && !forcar)) return true;
    final provedores = st.provedoresExternos.isEmpty ? const ['externo'] : st.provedoresExternos;
    final ok = await garantirConsentimentoIAExterna(context, ref, provedores: provedores);
    if (ok) ref.invalidate(iaStatusProvider(_selectedLoteId));
    return ok;
  }

  Future<void> _enviarMensagem([String? texto]) async {
    final pergunta = (texto ?? _textController.text).trim();
    if (pergunta.isEmpty || _selectedLoteId.isEmpty) return;
    final notifier = ref.read(iaAssistenteProvider(_selectedLoteId).notifier);
    if (ref.read(iaAssistenteProvider(_selectedLoteId)).isEnviando) return;

    final ok = await _garantirConsentimento();
    if (!mounted) return;
    _textController.clear();
    if (!ok) {
      notifier.consentimentoRecusado(pergunta);
      _scrollToBottom();
      return;
    }
    _focusNode.requestFocus();
    _scrollToBottom();
    await notifier.enviarMensagem(pergunta);
    if (mounted) ref.invalidate(iaStatusProvider(_selectedLoteId)); // cota do dia
  }

  Future<void> _tentarDeNovo({required bool pedirPermissao}) async {
    if (pedirPermissao) {
      final ok = await _garantirConsentimento(forcar: true);
      if (!ok || !mounted) return;
    }
    _scrollToBottom();
    await ref.read(iaAssistenteProvider(_selectedLoteId).notifier).tentarDeNovo();
    if (mounted) ref.invalidate(iaStatusProvider(_selectedLoteId));
  }

  void _onLoteChanged(String loteId) {
    setState(() {
      _selectedLoteId = loteId;
    });
    if (loteId.isNotEmpty) {
      ref.read(iaAssistenteProvider(loteId).notifier).carregarHistorico();
    }
  }

  @override
  Widget build(BuildContext context) {
    final iaState = _selectedLoteId.isNotEmpty
        ? ref.watch(iaAssistenteProvider(_selectedLoteId))
        : const IAAssistenteState();
    final homeState = ref.watch(homeProvider);
    final status = _selectedLoteId.isNotEmpty
        ? ref.watch(iaStatusProvider(_selectedLoteId)).valueOrNull
        : null;
    final theme = Theme.of(context);

    // Com um único lote ativo, ele já vem escolhido.
    if (_selectedLoteId.isEmpty && homeState.lotesAtivos.length == 1) {
      final unico = homeState.lotesAtivos.first.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedLoteId.isEmpty) _onLoteChanged(unico);
      });
    }

    ref.listen(
      iaAssistenteProvider(_selectedLoteId),
      (previous, next) {
        if (previous != null &&
            (next.mensagens.length > previous.mensagens.length ||
                next.isEnviando != previous.isEnviando)) {
          _scrollToBottom();
        }
      },
    );

    final indisponivel = status != null && !status.disponivel;

    return Column(
      children: [
        _buildLoteSelector(homeState, theme),

        // Aviso LGPD (provedores externos), cota e disponibilidade (D40/D60)
        IAAvisoBanner(loteId: _selectedLoteId),

        Expanded(
          child: _selectedLoteId.isEmpty
              ? _buildSelectLotePrompt(theme)
              : _buildMessages(iaState, theme, indisponivel),
        ),

        _buildInputBar(iaState, theme, indisponivel),
      ],
    );
  }

  Widget _buildLoteSelector(HomeState homeState, ThemeData theme) {
    final lotes = homeState.lotesAtivos;
    final options = lotes
        .map((l) => DropdownOption(
              value: l.id,
              label: l.rotuloComDia,
              subtitle: 'Alojado: ${l.dataAlojamento}',
            ))
        .toList();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.divider),
        ),
      ),
      child: DropdownField(
        label: 'Lote',
        value: _selectedLoteId.isNotEmpty ? _selectedLoteId : null,
        options: options,
        placeholder: 'Selecione um lote...',
        searchable: true,
        onSelect: (option) => _onLoteChanged(option.value),
      ),
    );
  }

  Widget _buildSelectLotePrompt(ThemeData theme) {
    final semLotes = !ref.watch(homeProvider).isLoading &&
        ref.watch(homeProvider).lotesAtivos.isEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.secondary.withAlpha(25),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.smart_toy_outlined,
                size: 36,
                color: AppColors.secondary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              semLotes ? 'Nenhum lote ativo' : 'Escolha um lote',
              style: theme.textTheme.titleMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              semLotes
                  ? 'O assistente responde sobre um lote alojado. Aloje um lote para começar.'
                  : 'O assistente responde com base nos números do lote escolhido.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages(IAAssistenteState state, ThemeData theme, bool indisponivel) {
    if (state.isCarregandoHistorico && state.mensagens.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.errorMessage != null && state.mensagens.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                state.errorMessage!,
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  ref
                      .read(iaAssistenteProvider(_selectedLoteId).notifier)
                      .carregarHistorico();
                },
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.mensagens.isEmpty && !state.isEnviando) {
      return _buildWelcomeCard(theme, indisponivel);
    }

    final ultimaEhErro = state.mensagens.isNotEmpty && state.mensagens.last.erro;
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: state.mensagens.length + (state.isEnviando ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= state.mensagens.length) {
          return _buildTypingIndicator(theme);
        }
        final mensagem = state.mensagens[index];
        final isUser = mensagem.remetente == 'usuario';
        final acoes = ultimaEhErro &&
            index == state.mensagens.length - 1 &&
            state.perguntaPendente != null &&
            !state.isEnviando;
        return _buildMessageBubble(mensagem, isUser, theme,
            acoes: acoes, pedirPermissao: state.precisaConsentimento);
      },
    );
  }

  Widget _buildWelcomeCard(ThemeData theme, bool indisponivel) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const SizedBox(height: 24),
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: AppColors.secondary,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.smart_toy_outlined,
              size: 36,
              color: AppColors.white,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Assistente do lote',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            indisponivel
                ? 'O assistente de IA ainda não está disponível na sua conta. '
                    'Os registros do lote continuam funcionando normalmente.'
                : 'Pergunte sobre mortalidade, peso, ração, água ou manejo. '
                    'A resposta usa os registros deste lote.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
          if (!indisponivel) ...[
            const SizedBox(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: _sugestoes.map((sugestao) {
                return ActionChip(
                  label: Text(sugestao),
                  labelStyle: const TextStyle(
                    color: AppColors.secondary,
                    fontSize: 14,
                  ),
                  backgroundColor: AppColors.secondary.withAlpha(20),
                  side: BorderSide(color: AppColors.secondary.withAlpha(60)),
                  onPressed: () => _enviarMensagem(sugestao),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMessageBubble(
    IAMensagem mensagem,
    bool isUser,
    ThemeData theme, {
    bool acoes = false,
    bool pedirPermissao = false,
  }) {
    final hora = mensagem.timestamp.hour.toString().padLeft(2, '0');
    final minuto = mensagem.timestamp.minute.toString().padLeft(2, '0');
    final timeStr = '$hora:$minuto';
    final cs = theme.colorScheme;
    final fundo = isUser
        ? AppColors.primary
        : mensagem.erro
            ? cs.errorContainer
            : AppColors.surface;
    final corTexto = isUser
        ? AppColors.textOnPrimary
        : mensagem.erro
            ? cs.onErrorContainer
            : AppColors.textPrimary;
    final rodape = [
      if (mensagem.provedor.isNotEmpty) 'Gerado por IA (${mensagem.provedor})',
      if (mensagem.ressalva.isNotEmpty) mensagem.ressalva,
    ].join('. ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!isUser) ...[
            Container(
              width: 32,
              height: 32,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                color: mensagem.erro ? cs.error : AppColors.secondary,
                shape: BoxShape.circle,
              ),
              child: Icon(
                mensagem.erro ? Icons.error_outline : Icons.smart_toy_outlined,
                size: 18,
                color: AppColors.white,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              key: mensagem.erro ? const Key('ia_msg_erro') : null,
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.8,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: fundo,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(isUser ? 16 : 4),
                  bottomRight: Radius.circular(isUser ? 4 : 16),
                ),
                boxShadow: isUser
                    ? null
                    : [
                        BoxShadow(
                          color: AppColors.black.withAlpha(13),
                          blurRadius: 2,
                          offset: const Offset(0, 1),
                        ),
                      ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isUser)
                    Text(mensagem.texto, style: TextStyle(fontSize: 15, color: corTexto, height: 1.4))
                  else
                    TextoIA(mensagem.texto, cor: corTexto),
                  if (rodape.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      rodape,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (acoes) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        key: const Key('btn_ia_tentar_de_novo'),
                        onPressed: () => _tentarDeNovo(pedirPermissao: pedirPermissao),
                        icon: Icon(pedirPermissao ? Icons.verified_user_outlined : Icons.refresh),
                        label: Text(pedirPermissao ? 'Permitir e enviar' : 'Tentar de novo'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Text(
                      timeStr,
                      style: TextStyle(
                        fontSize: 11,
                        color: isUser
                            ? AppColors.white.withAlpha(179)
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTypingIndicator(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: AppColors.secondary,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.smart_toy_outlined,
              size: 18,
              color: AppColors.white,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              key: const Key('ia_pensando'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.black.withAlpha(13),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Lendo os dados do lote e preparando a resposta...',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppColors.secondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputBar(IAAssistenteState state, ThemeData theme, bool indisponivel) {
    final habilitado = _selectedLoteId.isNotEmpty && !indisponivel;
    final canSend = habilitado && !state.isEnviando;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: AppColors.divider),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('ia_campo_pergunta'),
                controller: _textController,
                focusNode: _focusNode,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 4,
                minLines: 1,
                enabled: habilitado,
                decoration: InputDecoration(
                  hintText: _selectedLoteId.isEmpty
                      ? 'Escolha um lote primeiro'
                      : indisponivel
                          ? 'Assistente indisponível'
                          : 'Pergunte sobre o lote...',
                  hintStyle: TextStyle(color: AppColors.gray500),
                  filled: true,
                  fillColor: AppColors.gray100,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: canSend ? (_) => _enviarMensagem() : null,
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const Key('btn_ia_enviar'),
              iconSize: 26,
              icon: state.isEnviando
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
              color: AppColors.secondary,
              onPressed: canSend ? () => _enviarMensagem() : null,
              tooltip: 'Enviar',
            ),
          ],
        ),
      ),
    );
  }
}
