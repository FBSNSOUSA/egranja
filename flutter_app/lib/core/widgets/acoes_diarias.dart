import 'package:flutter/material.dart';

import '../router/route_names.dart';
import '../theme/granjex_tokens.dart';

/// Uma das três ações do dia a dia do produtor.
typedef AcaoDiaria = ({String chave, String rotulo, String semantica, String dica, IconData icone, String rota});

/// O que o produtor faz todo dia no galpão, nesta ordem: receber ração,
/// pesar e contar a mortalidade (relato do primeiro uso real: o resto é
/// consulta, fica em "Mais").
const List<AcaoDiaria> kAcoesDiarias = [
  (
    chave: 'racao',
    rotulo: 'Receber ração',
    semantica: 'Receber ração',
    dica: 'Quilos e tipo da ração que chegou',
    icone: Icons.local_shipping_outlined,
    rota: RouteNames.novoRecebimento,
  ),
  (
    chave: 'pesagem',
    rotulo: 'Pesagem',
    semantica: 'Registrar pesagem',
    dica: 'Peso das aves na balança',
    icone: Icons.monitor_weight_outlined,
    rota: RouteNames.novaPesagem,
  ),
  (
    chave: 'mortalidade',
    rotulo: 'Mortalidade',
    semantica: 'Registrar mortalidade',
    dica: 'Aves mortas e eliminadas hoje',
    icone: Icons.heart_broken_outlined,
    rota: RouteNames.novaMortalidade,
  ),
];

/// Três botões grandes, um embaixo do outro (luva, sol forte, fonte
/// grande): ícone, nome da ação e uma dica curta. Sem altura fixa: com a
/// fonte do sistema no máximo o texto quebra e o botão cresce.
class BotoesAcoesDiarias extends StatelessWidget {
  const BotoesAcoesDiarias({super.key, required this.onAcao, this.prefixoChave = 'acao_diaria'});

  final ValueChanged<AcaoDiaria> onAcao;

  /// Chave de cada botão: `<prefixo>_<chave da ação>`.
  final String prefixoChave;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: Key(prefixoChave),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in kAcoesDiarias) ...[
          BotaoAcaoDiaria(key: Key('${prefixoChave}_${a.chave}'), acao: a, onTap: () => onAcao(a)),
          if (a != kAcoesDiarias.last) const SizedBox(height: GranjexEspaco.sm),
        ],
      ],
    );
  }
}

/// Um botão de ação diária: verde cheio, texto branco (contraste 6,1:1).
class BotaoAcaoDiaria extends StatelessWidget {
  const BotaoAcaoDiaria({super.key, required this.acao, required this.onTap});

  final AcaoDiaria acao;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: acao.semantica,
      excludeSemantics: true,
      child: Material(
        color: GranjexCores.verdeCampo,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
        child: InkWell(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioGrande),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.lg, vertical: GranjexEspaco.md),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(color: GranjexCores.verdeMata, shape: BoxShape.circle),
                    child: Icon(acao.icone, color: GranjexCores.branco, size: 26),
                  ),
                  const SizedBox(width: GranjexEspaco.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          acao.rotulo,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: GranjexCores.branco,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        // Fonte grande: só o nome da ação (a dica quebrava em 2
                        // linhas e empurrava a 3ª ação para fora da tela).
                        if (MediaQuery.textScalerOf(context).scale(100) <= 125)
                          Text(acao.dica, style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.verdeBroto)),
                      ],
                    ),
                  ),
                  const SizedBox(width: GranjexEspaco.sm),
                  const Icon(Icons.chevron_right, color: GranjexCores.branco, size: 28),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
