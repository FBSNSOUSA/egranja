import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/painel/domain/painel_models.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_provider.dart';
import 'package:egranja_flutter/features/painel/presentation/painel_screen.dart';

/// Predição de peso e anomalias do lote (REQ-007). Os números vêm do
/// backend; o botão "Explicar com IA" pede o texto opcional e o card
/// funciona igual sem provedor de IA.
class AnaliseLoteCard extends ConsumerStatefulWidget {
  const AnaliseLoteCard({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<AnaliseLoteCard> createState() => _AnaliseLoteCardState();
}

class _AnaliseLoteCardState extends ConsumerState<AnaliseLoteCard> {
  bool _explicar = false;

  @override
  Widget build(BuildContext context) {
    final pred = ref.watch(predicaoPesoProvider((loteId: widget.loteId, explicar: _explicar)));
    final anom = ref.watch(anomaliasLoteProvider((loteId: widget.loteId, explicar: _explicar)));
    return Card(
      key: const Key('analise_lote_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Previsão e alertas do lote',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 12),
            pred.when(
              loading: () => const _Carregando(),
              error: (_, _) => _Erro(onRetry: () => ref.invalidate(predicaoPesoProvider)),
              data: (r) => _Predicao(r: r),
            ),
            const Divider(height: 24),
            anom.when(
              loading: () => const _Carregando(),
              error: (_, _) => _Erro(onRetry: () => ref.invalidate(anomaliasLoteProvider)),
              data: (r) => _Anomalias(r: r),
            ),
            const SizedBox(height: 12),
            _Explicacao(
              ativo: _explicar,
              explicacao: pred.valueOrNull?.explicacao ?? anom.valueOrNull?.explicacao,
              aoPedir: () => setState(() => _explicar = true),
            ),
          ],
        ),
      ),
    );
  }
}

class _Carregando extends StatelessWidget {
  const _Carregando();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))),
      );
}

class _Erro extends StatelessWidget {
  const _Erro({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Expanded(child: Text('Não foi possível carregar agora.')),
          TextButton(
            key: const Key('analise_tentar_novamente'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: onRetry,
            child: const Text('Tentar novamente'),
          ),
        ],
      );
}

class _Predicao extends StatelessWidget {
  const _Predicao({required this.r});
  final PredicaoResposta r;

  @override
  Widget build(BuildContext context) {
    final p = r.predicao;
    if (p == null) {
      return Text(r.motivo ?? 'Registre uma pesagem para ver a previsão de peso.',
          key: const Key('predicao_vazia'), style: const TextStyle(color: AppColors.textSecondary));
    }
    final resumo =
        'Peso previsto aos ${p.idadeAlvo} dias: ${NumberUtils.formatWeight(p.pesoPrevistoG)}, faixa de ${NumberUtils.formatWeight(p.bandaMinG)} a ${NumberUtils.formatWeight(p.bandaMaxG)}, confiança ${p.confiancaRotulo}.';
    return Semantics(
      container: true,
      label: resumo,
      child: ExcludeSemantics(
        child: Column(
          key: const Key('predicao_peso'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Peso previsto aos ${p.idadeAlvo} dias', style: const TextStyle(color: AppColors.textSecondary)),
            Text(NumberUtils.formatWeight(p.pesoPrevistoG),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            Text('Faixa provável: ${NumberUtils.formatWeight(p.bandaMinG)} a ${NumberUtils.formatWeight(p.bandaMaxG)}'),
            if (p.pesoPadraoG != null)
              Text('Padrão da linhagem: ${NumberUtils.formatWeight(p.pesoPadraoG!)} '
                  '(${PainelFmt.pctSinal(p.desvioPadraoPct)} no ritmo atual)',
                  style: TextStyle(color: corDesvioPeso(p.desvioPadraoPct), fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Confiança ${p.confiancaRotulo} (${p.confiancaPct}%) · ${p.pesagensUsadas} '
                '${p.pesagensUsadas == 1 ? 'dia de pesagem' : 'dias de pesagem'}',
                style: const TextStyle(color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _Anomalias extends StatelessWidget {
  const _Anomalias({required this.r});
  final AnomaliasResposta r;

  @override
  Widget build(BuildContext context) {
    if (r.anomalias.isEmpty) {
      return Row(
        key: const Key('anomalias_vazia'),
        children: const [
          Icon(Icons.check_circle_outline, color: Color(0xFF2E7D32)),
          SizedBox(width: 8),
          Expanded(child: Text('Nenhuma anomalia de consumo ou mortalidade nos últimos registros.')),
        ],
      );
    }
    return Column(
      key: const Key('anomalias_lista'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final a in r.anomalias)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              container: true,
              label: '${a.critica ? 'Crítico' : 'Atenção'}: ${a.titulo}. ${_mensagem(a)}',
              child: ExcludeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(a.critica ? Icons.error : Icons.warning_amber_rounded,
                        color: a.critica ? AppColors.danger : const Color(0xFF8A4B00)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(_mensagem(a)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Texto em pt-BR com vírgula decimal, montado a partir dos números.
  static String _mensagem(AnomaliaLote a) {
    final casas = a.unidade == '%' ? 2 : (a.valor >= 100 ? 0 : 1);
    final v = NumberUtils.formatDecimal(a.valor, casas);
    final ref = NumberUtils.formatDecimal(a.referencia, casas);
    final u = a.unidade == '%' ? '%' : ' ${a.unidade}';
    if (a.tipo == 'mortalidade_alta') {
      return 'Mortalidade do último dia: $v$u das aves vivas (normal até $ref$u por dia).';
    }
    return 'Último registro: $v$u contra média de $ref$u (${NumberUtils.formatDecimal(a.variacaoPct, 0)}%).';
  }
}

class _Explicacao extends StatelessWidget {
  const _Explicacao({required this.ativo, required this.explicacao, required this.aoPedir});
  final bool ativo;
  final ExplicacaoIa? explicacao;
  final VoidCallback aoPedir;

  @override
  Widget build(BuildContext context) {
    if (!ativo) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('analise_explicar_ia'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: aoPedir,
          icon: const Icon(Icons.smart_toy_outlined),
          label: const Text('Explicar com IA'),
        ),
      );
    }
    final e = explicacao;
    if (e == null) {
      return const _Carregando();
    }
    if (e.temTexto) {
      return Column(
        key: const Key('analise_explicacao'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(e.texto!),
          if (e.ressalva != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(e.ressalva!, style: const TextStyle(color: AppColors.textSecondary)),
            ),
        ],
      );
    }
    return Text(e.mensagemIndisponivel ?? 'Sem explicação da IA para estes dados.',
        key: const Key('analise_explicacao_indisponivel'), style: const TextStyle(color: AppColors.textSecondary));
  }
}
