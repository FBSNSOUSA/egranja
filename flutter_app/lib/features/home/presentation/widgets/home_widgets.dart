import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/pendencias_sheet.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/grade_responsiva.dart';
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart';
import 'package:egranja_flutter/core/widgets/lote_card.dart';
import 'package:egranja_flutter/core/widgets/offline_indicator.dart';
import 'package:egranja_flutter/features/home/domain/entities/lote.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';

/// "Bom dia", "Boa tarde" ou "Boa noite".
String saudacao(DateTime agora) {
  final h = agora.hour;
  if (h < 12) return 'Bom dia';
  if (h < 18) return 'Boa tarde';
  return 'Boa noite';
}

const _diasSemana = [
  'segunda-feira',
  'terça-feira',
  'quarta-feira',
  'quinta-feira',
  'sexta-feira',
  'sábado',
  'domingo',
];
const _meses = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho', //
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
];

/// "sábado, 6 de dezembro" (sem depender da inicialização do intl).
String dataPorExtenso(DateTime d) => '${_diasSemana[d.weekday - 1]}, ${d.day} de ${_meses[d.month - 1]}';

/// Nome curto para a saudação: o primeiro nome, ou título + nome
/// ("Dra. Ana", "Sr. João").
String nomeCurto(String nome) {
  final partes = nome.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (partes.isEmpty) return '';
  if (partes.first.endsWith('.') && partes.length > 1) return '${partes[0]} ${partes[1]}';
  return partes.first;
}

/// Converte o [Lote] da lista para os dados do [LoteCard].
LoteCardData loteParaCard(Lote lote) {
  DateTime alojamento;
  try {
    alojamento = DateTime.parse(lote.dataAlojamento);
  } catch (_) {
    try {
      alojamento = DateFormat('dd/MM/yyyy').parse(lote.dataAlojamento);
    } catch (_) {
      alojamento = DateTime.now();
    }
  }
  return LoteCardData(
    id: lote.id,
    galpaoNome: lote.galpaoNome,
    dataAlojamento: alojamento,
    tipo: lote.tipo,
    linhagem: lote.linhagem ?? '',
    quantidadeOriginal: lote.quantidade,
    mortalidadeAcumulada: lote.mortalidadeTotal ?? 0,
    diasDeVida: lote.diasDeVida,
    avesVivas: lote.avesVivas,
    ultimoPesoMedio: lote.ultimoPesoMedio,
    pesoPadraoG: lote.pesoPadraoG,
    status: lote.status,
  );
}

/// Só o esqueleto enquanto não há nenhum lote para mostrar: na primeira carga
/// ou enquanto o primeiro sync traz os dados. Com cache, mostra a lista e a
/// sincronização segue na faixa discreta.
bool aguardandoPrimeiraCarga(WidgetRef ref, HomeState s) =>
    s.lotesAtivos.isEmpty && (s.isLoading || (s.error == null && ref.watch(syncProvider).isSyncing));

/// `true` se o lote pede atenção ou está fora do esperado.
bool loteComAlerta(Lote lote) {
  final e = loteParaCard(lote).estado;
  return e == GranjexEstado.atencao || e == GranjexEstado.critico;
}

/// Saudação curta, data e estado da conexão (ícone + texto).
class CabecalhoInicio extends ConsumerWidget {
  const CabecalhoInicio({super.key, required this.nome, this.onMensagens, this.agora});

  final String nome;
  final VoidCallback? onMensagens;

  /// Data de referência (testes).
  final DateTime? agora;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final hoje = agora ?? DateTime.now();
    final online = ref.watch(connectivityProvider).maybeWhen(data: (o) => o, orElse: () => true);
    final curto = nomeCurto(nome);
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    curto.isEmpty ? saudacao(hoje) : '${saudacao(hoje)}, $curto',
                    key: const Key('home_saudacao'),
                    style: theme.textTheme.headlineMedium,
                  ),
                ),
                const SizedBox(height: 2),
                Text(dataPorExtenso(hoje), style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.cinzaTexto)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: EstadoSelo(
              estado: online ? GranjexEstado.ok : GranjexEstado.atencao,
              texto: online ? 'Online' : 'Sem internet',
              compacto: true,
            ),
          ),
          if (onMensagens != null)
            IconButton(
              icon: const Icon(Icons.chat_outlined),
              tooltip: 'Mensagens',
              color: GranjexCores.verdeCampo,
              onPressed: onMensagens,
            ),
        ],
      ),
    );
  }
}

/// Resumo do dia em três números: lotes ativos, alertas e registros para
/// enviar (fila de sincronização do aparelho).
class ResumoDoDia extends ConsumerWidget {
  const ResumoDoDia({super.key, required this.lotesAtivos, required this.alertas});

  final int lotesAtivos;
  final int alertas;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final paraEnviar = sync.unsentCount;
    return GradeResponsiva(
      larguraMinima: 100,
      maximoColunas: 3,
      espaco: GranjexEspaco.sm,
      children: [
        _NumeroDoDia(
          key: const Key('resumo_lotes_ativos'),
          valor: lotesAtivos,
          rotulo: NumberUtils.pluralizar(lotesAtivos, 'lote ativo', 'lotes ativos'),
          icone: Icons.home_work_outlined,
        ),
        _NumeroDoDia(
          key: const Key('resumo_alertas'),
          valor: alertas,
          // Lotes com indicador fora da faixa; o sino conta as notificações.
          rotulo: NumberUtils.pluralizar(alertas, 'lote pede atenção', 'lotes pedem atenção'),
          icone: alertas == 0 ? GranjexEstado.ok.icone : GranjexEstado.atencao.icone,
          estado: alertas == 0 ? null : GranjexEstado.atencao,
        ),
        _NumeroDoDia(
          key: const Key('resumo_para_enviar'),
          valor: paraEnviar,
          rotulo: 'para enviar',
          icone: paraEnviar == 0 ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
          estado: sync.rejectedCount > 0 ? GranjexEstado.critico : (paraEnviar > 0 ? GranjexEstado.info : null),
          onTap: paraEnviar > 0 ? () => showPendenciasSheet(context) : null,
        ),
      ],
    );
  }
}

class _NumeroDoDia extends StatelessWidget {
  const _NumeroDoDia({
    super.key,
    required this.valor,
    required this.rotulo,
    required this.icone,
    this.estado,
    this.onTap,
  });

  final int valor;
  final String rotulo;
  final IconData icone;
  final GranjexEstado? estado;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cor = estado?.cor ?? GranjexCores.verdeCampo;
    return Semantics(
      container: true,
      button: onTap != null,
      label: '${NumberUtils.formatInt(valor)} $rotulo',
      excludeSemantics: true,
      child: Material(
        color: estado?.fundo ?? GranjexCores.branco,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          side: BorderSide(color: estado != null ? estado!.cor : GranjexCores.linha),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icone, size: 20, color: cor),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          NumberUtils.formatInt(valor),
                          style: const TextStyle(
                            fontFamily: GranjexFontes.titulo,
                            fontFamilyFallback: GranjexFontes.fallback,
                            fontSize: 28,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                            color: GranjexCores.tinta,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  rotulo,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: estado != null && estado != GranjexEstado.info ? estado!.cor : GranjexCores.cinzaTexto,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Carregamento da tela inicial: mensagem curta (com progresso da
/// sincronização, se houver) e o esqueleto no formato do conteúdo real.
class CarregandoInicio extends ConsumerWidget {
  const CarregandoInicio({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final progresso = ref.watch(progressoSyncProvider);
    // A faixa do topo já diz "Sincronizando dados…"; aqui, o que a pessoa espera.
    final mensagem = sync.isSyncing && sync.lastSync == null
        ? 'Carregando seus lotes do servidor…'
        : sync.isSyncing
            ? textoSincronizando(progresso)
            : 'Carregando seus lotes…';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        MensagemCarregando(mensagem: mensagem),
        const SkeletonDashboard(),
      ],
    );
  }
}

/// Faixa fina enquanto a lista é atualizada por cima do que já está na tela
/// (dados do aparelho continuam visíveis).
class FaixaAtualizando extends StatelessWidget {
  const FaixaAtualizando({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
      child: Semantics(
        label: 'Atualizando lotes',
        child: const ClipRRect(
          borderRadius: BorderRadius.all(Radius.circular(2)),
          child: LinearProgressIndicator(
            key: Key('faixa_atualizando'),
            minHeight: 3,
            color: GranjexCores.verdeCampo,
            backgroundColor: GranjexCores.verdeBroto,
          ),
        ),
      ),
    );
  }
}

/// Grade de cartões de lote: 1 coluna no celular, 2 ou 3 no desktop.
class GradeLotes extends StatelessWidget {
  const GradeLotes({super.key, required this.cards});

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return GradeResponsiva(key: const Key('grade_lotes'), larguraMinima: 330, maximoColunas: 3, children: cards);
  }
}

/// Celular: no lugar do resumo do dia, só um aviso quando há registros
/// ainda no aparelho (toque abre a lista). Sem pendência, nada aparece.
class FaixaParaEnviar extends ConsumerWidget {
  const FaixaParaEnviar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    final n = sync.unsentCount;
    if (n == 0) return const SizedBox.shrink();
    final estado = sync.rejectedCount > 0 ? GranjexEstado.critico : GranjexEstado.info;
    final texto = sync.rejectedCount > 0
        ? '${NumberUtils.formatInt(sync.rejectedCount)} ${NumberUtils.pluralizar(sync.rejectedCount, 'registro precisa', 'registros precisam')} de atenção'
        : '${NumberUtils.formatInt(n)} ${NumberUtils.pluralizar(n, 'registro', 'registros')} para enviar quando houver sinal';
    return Padding(
      padding: const EdgeInsets.only(bottom: GranjexEspaco.lg),
      child: Material(
        key: const Key('home_para_enviar'),
        color: estado.fundo,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        child: InkWell(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          onTap: () => showPendenciasSheet(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md, vertical: GranjexEspaco.sm),
              child: Row(
                children: [
                  Icon(sync.rejectedCount > 0 ? estado.icone : Icons.cloud_upload_outlined, color: estado.cor),
                  const SizedBox(width: GranjexEspaco.sm),
                  Expanded(
                    child: Text(
                      texto,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: estado.cor, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: estado.cor),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
