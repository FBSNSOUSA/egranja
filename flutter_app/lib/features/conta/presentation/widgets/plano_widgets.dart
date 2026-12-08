import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';

import '../../domain/conta_models.dart';
import 'cobranca_ui.dart';

/// Apresentação da situação da conta (título, texto, tom e ícone).
class ApresentacaoSituacao {
  final String titulo;
  final String texto;
  final GxTom tom;
  final IconData icone;
  final String selo;

  const ApresentacaoSituacao(this.titulo, this.texto, this.tom, this.icone, this.selo);
}

ApresentacaoSituacao apresentarSituacao(EstadoConta e, {DateTime? hoje}) {
  final agora = hoje ?? DateTime.now();
  final a = e.assinatura;
  switch (e.situacao) {
    case 'trial':
      final dias = e.diasTrialRestantes(agora) ?? 0;
      final quando = dias <= 0
          ? 'O teste termina hoje.'
          : (dias == 1 ? 'Falta 1 dia de teste' : 'Faltam $dias dias de teste');
      return ApresentacaoSituacao(
        'Período de teste grátis',
        dias <= 0
            ? '$quando Assine um plano para continuar registrando sem interrupção.'
            : '$quando (até ${formatarData(a?.trialAte)}). Assine quando quiser: os dias de teste restantes não se perdem.',
        GxTom.info,
        Icons.hourglass_top_rounded,
        dias <= 0 ? 'Último dia' : (dias == 1 ? '1 dia restante' : '$dias dias restantes'),
      );
    case 'ativa':
      if (a?.canceladaEm != null) {
        return ApresentacaoSituacao(
          'Assinatura cancelada',
          'Você pode registrar normalmente até ${formatarData(a?.periodoFim)}. Depois disso, seus dados continuam disponíveis para consulta e exportação.',
          GxTom.aviso,
          Icons.event_busy_outlined,
          'Até ${formatarData(a?.periodoFim)}',
        );
      }
      return ApresentacaoSituacao(
        'Assinatura ativa',
        a?.periodoFim != null
            ? 'Tudo em dia. Próxima renovação em ${formatarData(a?.periodoFim)}.'
            : 'Tudo em dia.',
        GxTom.sucesso,
        Icons.verified_outlined,
        'Em dia',
      );
    case 'patrocinada':
      final p = e.patrocinio;
      final quem = p == null
          ? 'por um patrocinador'
          : (p.patrocinadorTipo == 'organizacao' ? 'pela organização ${p.patrocinadorNome}' : 'pelo técnico ${p.patrocinadorNome}');
      return ApresentacaoSituacao(
        'Plano patrocinado',
        'Seu plano é pago $quem${p?.desde != null ? ' desde ${formatarData(p!.desde)}' : ''}. Se o patrocínio terminar, você mantém todos os dados e ganha um prazo para assinar por conta própria.',
        GxTom.sucesso,
        Icons.handshake_outlined,
        'Patrocinado',
      );
    case 'aviso_pagamento':
      return ApresentacaoSituacao(
        'Pagamento pendente',
        e.aviso ?? 'Há uma fatura em aberto. Pague para evitar o bloqueio de novos registros.',
        GxTom.aviso,
        Icons.warning_amber_rounded,
        'Atenção',
      );
    case 'carencia':
      return ApresentacaoSituacao(
        'Prazo para assinar',
        e.aviso ??
            'O patrocínio do seu plano terminou. Assine até ${formatarData(a?.carenciaAte)} para continuar registrando. Seus dados estão preservados.',
        GxTom.aviso,
        Icons.schedule,
        a?.carenciaAte != null ? 'Até ${formatarData(a?.carenciaAte)}' : 'Carência',
      );
    case 'bloqueada':
      return ApresentacaoSituacao(
        'Novos registros bloqueados',
        e.aviso ??
            'Regularize a assinatura para voltar a registrar. Seus dados continuam disponíveis para consulta e exportação.',
        GxTom.erro,
        Icons.lock_outline,
        'Bloqueada',
      );
    default:
      return const ApresentacaoSituacao(
        'Sem cobrança',
        'Sua conta não tem limites de plano neste ambiente.',
        GxTom.info,
        Icons.all_inclusive,
        'Livre',
      );
  }
}

/// Barra "X de Y galpões".
class UsoGalpoes extends StatelessWidget {
  const UsoGalpoes({super.key, required this.emUso, required this.limite});

  final int emUso;
  final int? limite;

  @override
  Widget build(BuildContext context) {
    final ilimitado = limite == null;
    final frac = ilimitado || limite == 0 ? 0.0 : (emUso / limite!).clamp(0.0, 1.0);
    final cheio = !ilimitado && emUso >= limite!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.warehouse_outlined, size: 18, color: GranjexCores.cinzaTexto),
            const SizedBox(width: 6),
            const Expanded(child: Text('Galpões em uso', style: TextStyle(color: GranjexCores.cinzaTexto))),
            Text(
              ilimitado ? '$emUso · ilimitado' : '$emUso de $limite',
              key: const Key('uso_galpoes'),
              style: TextStyle(fontWeight: FontWeight.w700, color: cheio ? GranjexCores.ambarQueimado : GranjexCores.tinta),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: ilimitado ? 1 : frac,
            minHeight: 8,
            backgroundColor: GranjexCores.linha,
            color: ilimitado ? GranjexCores.verdeBroto : (cheio ? GranjexCores.ambarCampanula : GranjexCores.verdeCampo),
          ),
        ),
        if (cheio) ...[
          const SizedBox(height: 6),
          const Text('Limite do plano atingido. Para cadastrar mais galpões, escolha um plano maior.',
              style: TextStyle(color: GranjexCores.ambarQueimado, fontSize: 13)),
        ],
      ],
    );
  }
}

/// Cartão principal da situação da assinatura.
class SituacaoCard extends StatelessWidget {
  const SituacaoCard({super.key, required this.estado, this.onPagar, this.hoje});

  final EstadoConta estado;
  final VoidCallback? onPagar;
  final DateTime? hoje;

  @override
  Widget build(BuildContext context) {
    final ap = apresentarSituacao(estado, hoje: hoje);
    final est = estiloTom(ap.tom);
    final plano = estado.plano;
    return Container(
      key: const Key('situacao_card'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: GranjexCores.linha),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: est.fundo,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.75), shape: BoxShape.circle),
                  child: Icon(ap.icone, color: est.texto, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(ap.titulo,
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: est.texto)),
                          GxSelo(ap.selo, tom: ap.tom),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(ap.texto, style: TextStyle(color: est.texto, height: 1.35)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (plano != null)
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Plano', style: TextStyle(color: GranjexCores.cinzaTexto, fontSize: 12)),
                            Text(plano.nome,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: GranjexCores.tinta)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(estado.situacao == 'patrocinada' ? 'Quem paga' : 'Mensalidade',
                              style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 12)),
                          Text(
                            estado.situacao == 'patrocinada'
                                ? (estado.patrocinio?.patrocinadorNome.isNotEmpty == true ? estado.patrocinio!.patrocinadorNome : 'Patrocinador')
                                : formatarCentavos(plano.precoCentavos),
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: GranjexCores.tinta),
                          ),
                        ],
                      ),
                    ],
                  ),
                if (plano != null) const SizedBox(height: 14),
                // Patrocinado: o limite individual vem nulo; vale a faixa do plano.
                UsoGalpoes(emUso: estado.galpoesEmUso, limite: estado.limiteGalpoes ?? plano?.maxGalpoes),
                if (estado.faturaEmAberto != null && onPagar != null) ...[
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: GranjexCores.linha),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Fatura de ${formatarCentavos(estado.faturaEmAberto!.valorCentavos)} '
                          '${estado.faturaEmAberto!.vencida ? 'venceu' : 'vence'} em ${formatarData(estado.faturaEmAberto!.vencimento)}',
                          style: const TextStyle(color: GranjexCores.tinta),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        key: const Key('situacao_pagar'),
                        onPressed: onPagar,
                        icon: const Icon(Icons.pix, size: 18),
                        label: const Text('Pagar agora'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cartão de um plano na grade de escolha.
class PlanoCard extends StatelessWidget {
  const PlanoCard({
    super.key,
    required this.plano,
    required this.atual,
    required this.galpoesEmUso,
    required this.rotuloAcao,
    this.onEscolher,
    this.recomendado = false,
  });

  final Plano plano;
  final bool atual;
  final int galpoesEmUso;
  final String rotuloAcao;
  final VoidCallback? onEscolher;
  final bool recomendado;

  @override
  Widget build(BuildContext context) {
    final cabe = plano.comporta(galpoesEmUso);
    final borda = atual ? GranjexCores.verdeCampo : (recomendado ? GranjexCores.ambarCampanula : GranjexCores.linha);
    return Container(
      key: Key('plano_${plano.codigo.isEmpty ? plano.id : plano.codigo}'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: atual ? GranjexCores.verdeBroto.withValues(alpha: 0.45) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borda, width: atual || recomendado ? 2 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(plano.nome,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: GranjexCores.tinta)),
              ),
              if (atual)
                const GxSelo('Atual', tom: GxTom.sucesso)
              else if (recomendado)
                const GxSelo('Recomendado', tom: GxTom.destaque),
            ],
          ),
          const SizedBox(height: 4),
          Text(faixaGalpoes(plano.maxGalpoes), style: const TextStyle(color: GranjexCores.cinzaTexto)),
          const SizedBox(height: 12),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(formatarCentavos(plano.precoCentavos),
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: GranjexCores.verdeMata)),
              const Padding(
                padding: EdgeInsets.only(bottom: 4, left: 4),
                child: Text('/mês', style: TextStyle(color: GranjexCores.cinzaTexto)),
              ),
            ],
          ),
          if (plano.descricao.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(plano.descricao, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13, height: 1.35)),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: atual
                ? const OutlinedButton(onPressed: null, child: Text('Seu plano'))
                : (cabe
                    ? FilledButton(onPressed: onEscolher, child: Text(rotuloAcao))
                    : Tooltip(
                        message: 'Você tem $galpoesEmUso galpões',
                        child: const OutlinedButton(onPressed: null, child: Text('Não comporta seus galpões')),
                      )),
          ),
        ],
      ),
    );
  }
}

/// Grade responsiva de planos (1 a 4 colunas).
class GradePlanos extends StatelessWidget {
  const GradePlanos({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 860 ? 4 : (c.maxWidth >= 560 ? 2 : 1);
      const gap = 12.0;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final ch in children) SizedBox(width: w, child: ch)],
      );
    });
  }
}
