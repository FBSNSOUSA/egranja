import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/home/data/lote_local.dart';
import 'package:egranja_flutter/features/lote_detail/domain/curva_padrao.dart';
import 'package:egranja_flutter/features/lote_detail/domain/entities/lote.dart';
import '../providers/lote_detail_provider.dart';

/// Lote lido do aparelho (offline-first), atualizado quando o sync traz
/// mudanças. `null` se o lote ainda não está no aparelho.
final loteLocalProvider =
    StreamProvider.autoDispose.family<Lote?, String>((ref, loteId) {
  final repo = ref.watch(syncedRecordsProvider);
  return repo.watch(SyncEntity.lote).asyncMap((rows) async {
    for (final r in rows) {
      if (r['id'] == loteId) {
        try {
          return Lote.fromJson(await enrichLoteLocal(repo, r));
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  });
});

/// Lote para o cabeçalho: o do detalhe (servidor) se já carregou; senão o do
/// aparelho. Funciona sem internet.
Lote? loteParaContexto(WidgetRef ref, String loteId) {
  final doServidor =
      ref.watch(loteDetailProvider(loteId).select((s) => s.lote));
  if (doServidor != null) return doServidor;
  return ref.watch(loteLocalProvider(loteId)).valueOrNull;
}

/// Idade, curva e peso padrão do lote numa data.
class ContextoPadrao {
  const ContextoPadrao({this.idadeDias, this.curva, this.padraoG});

  final int? idadeDias;
  final CurvaPadrao? curva;

  /// Peso esperado (g) pela curva na idade. `null` sem curva ou fora de 0..56.
  final double? padraoG;

  factory ContextoPadrao.de(Lote? lote, DateTime data) {
    if (lote == null) return const ContextoPadrao();
    final idade = idadeNaData(lote.dataAlojamento, data);
    final curva = CurvaPadrao.daLinhagem(lote.linhagem);
    return ContextoPadrao(
      idadeDias: idade,
      curva: curva,
      padraoG: (curva != null && idade != null) ? curva.pesoNoDia(idade) : null,
    );
  }
}

String sexoRotulo(String tipo) {
  switch (tipo.toLowerCase()) {
    case 'femea':
    case 'fêmea':
      return 'Fêmea';
    case 'macho':
      return 'Macho';
    default:
      return 'Misto';
  }
}

String _dataCurta(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

/// Cabeçalho de contexto do lote para formulários: galpão, alojamento,
/// linhagem/sexo, idade na [data] e o peso esperado pela curva padrão.
///
/// Reutilizável: lê o lote sozinho (servidor ou aparelho). Para testes ou
/// telas que já têm o lote, use [LoteContextoView].
class LoteContextoHeader extends ConsumerWidget {
  const LoteContextoHeader({
    super.key,
    required this.loteId,
    DateTime? data,
    this.mostrarPadrao = true,
    this.compacto = false,
  }) : _data = data;

  final String loteId;
  final DateTime? _data;

  /// Mostra a linha do peso esperado (pesagem). Nos outros registros fica
  /// só a identificação e a idade.
  final bool mostrarPadrao;

  /// Faixa de uma linha (galpão e idade), para o formulário começar logo
  /// pelo campo a digitar.
  final bool compacto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LoteContextoView(
      lote: loteParaContexto(ref, loteId),
      data: _data ?? DateTime.now(),
      mostrarPadrao: mostrarPadrao,
      compacto: compacto,
    );
  }
}

/// Versão pura do cabeçalho (sem providers).
class LoteContextoView extends StatelessWidget {
  const LoteContextoView({
    super.key,
    required this.lote,
    required this.data,
    this.mostrarPadrao = true,
    this.compacto = false,
  });

  final Lote? lote;
  final DateTime data;
  final bool mostrarPadrao;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = lote;
    final ctx = ContextoPadrao.de(l, data);
    final galpao = (l?.galpaoNome ?? '').trim();
    final titulo = l == null ? 'Lote' : (galpao.isEmpty ? 'Lote' : galpao);
    final detalhes = <String>[
      if (l != null) 'Alojado em ${_dataCurta(l.dataAlojamento)}',
      if (l?.linhagem != null && l!.linhagem!.trim().isNotEmpty) l.linhagem!.trim(),
      if (l != null) sexoRotulo(l.tipo),
    ];
    final idade = ctx.idadeDias;

    final semantica = StringBuffer(titulo);
    if (detalhes.isNotEmpty) semantica.write(', ${detalhes.join(', ')}');
    if (idade != null && idade >= 0) {
      semantica.write(', ${NumberUtils.formatInt(idade)} ${idade == 1 ? 'dia' : 'dias'} de idade');
    }

    if (compacto) {
      return _faixaCompacta(theme, titulo, idade, ctx, semantica.toString());
    }

    return Semantics(
      container: true,
      label: semantica.toString(),
      child: Container(
        key: const Key('lote_contexto_header'),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.md,
            GranjexEspaco.md, GranjexEspaco.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
                          style: theme.textTheme.titleLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (l == null)
                          Text('Carregando dados do lote…',
                              style: theme.textTheme.bodySmall)
                        else if (detalhes.isNotEmpty)
                          Text(
                            detalhes.join(' · '),
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  if (idade != null && idade >= 0) ...[
                    const SizedBox(width: GranjexEspaco.md),
                    _Idade(dias: idade),
                  ],
                ],
              ),
            ),
            if (mostrarPadrao && l != null) ...[
              const SizedBox(height: GranjexEspaco.sm),
              Divider(height: 1, color: theme.colorScheme.outlineVariant),
              const SizedBox(height: GranjexEspaco.sm),
              _LinhaPadrao(ctx: ctx),
            ],
          ],
        ),
      ),
    );
  }
}

extension on LoteContextoView {
  /// Uma linha: galpão à esquerda, idade à direita; na pesagem, o peso
  /// esperado logo abaixo. Com fonte grande o nome quebra em até 2 linhas.
  Widget _faixaCompacta(ThemeData theme, String titulo, int? idade, ContextoPadrao ctx, String semantica) {
    final padrao = mostrarPadrao ? ctx.padraoG : null;
    return Semantics(
      container: true,
      label: padrao == null ? semantica : '$semantica, peso esperado ${NumberUtils.formatInt(padrao)} gramas',
      excludeSemantics: true,
      child: Container(
        key: const Key('lote_contexto_header'),
        padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md, vertical: GranjexEspaco.sm),
        decoration: BoxDecoration(
          color: GranjexCores.verdeBroto,
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.home_work_outlined, size: 20, color: GranjexCores.verdeCampo),
                const SizedBox(width: GranjexEspaco.sm),
                Expanded(
                  child: Text(
                    lote == null ? 'Carregando o lote…' : titulo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(color: GranjexCores.verdeMata),
                  ),
                ),
                if (idade != null && idade >= 0) ...[
                  const SizedBox(width: GranjexEspaco.sm),
                  Text(
                    '${NumberUtils.formatInt(idade)} ${idade == 1 ? 'dia' : 'dias'}',
                    key: const Key('lote_contexto_idade'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: GranjexCores.verdeMata,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
            if (padrao != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 28),
                child: Text.rich(
                  key: const Key('lote_contexto_padrao'),
                  TextSpan(children: [
                    const TextSpan(text: 'Esperado nesta idade: '),
                    TextSpan(
                      text: '${NumberUtils.formatInt(padrao)} g',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ]),
                  style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.verdeMata),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Idade extends StatelessWidget {
  const _Idade({required this.dias});
  final int dias;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('lote_contexto_idade'),
      constraints: const BoxConstraints(minWidth: 64),
      padding: const EdgeInsets.symmetric(
          horizontal: GranjexEspaco.md, vertical: GranjexEspaco.xs),
      decoration: BoxDecoration(
        color: GranjexCores.verdeBroto,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioPequeno),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            NumberUtils.formatInt(dias),
            style: theme.textTheme.headlineMedium
                ?.copyWith(color: GranjexCores.verdeMata, height: 1.1),
          ),
          Text(
            dias == 1 ? 'dia' : 'dias',
            style: theme.textTheme.labelMedium
                ?.copyWith(color: GranjexCores.verdeMata),
          ),
        ],
      ),
    );
  }
}

class _LinhaPadrao extends StatelessWidget {
  const _LinhaPadrao({required this.ctx});
  final ContextoPadrao ctx;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final curva = ctx.curva;
    if (curva == null) {
      return Row(
        key: const Key('lote_contexto_sem_curva'),
        children: [
          Icon(GranjexEstado.info.icone, size: 20, color: GranjexEstado.info.cor),
          const SizedBox(width: GranjexEspaco.sm),
          Expanded(
            child: Text('Sem curva de referência para esta linhagem',
                style: theme.textTheme.bodyMedium),
          ),
        ],
      );
    }
    final padrao = ctx.padraoG;
    return Column(
      key: const Key('lote_contexto_padrao'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(
              text: padrao == null
                  ? 'Idade fora da curva padrão (0 a ${CurvaPadrao.diaMaximo} dias)'
                  : 'Peso esperado nesta idade: ',
            ),
            if (padrao != null)
              TextSpan(
                text: '${NumberUtils.formatInt(padrao)} g',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
          ]),
          style: theme.textTheme.bodyMedium,
        ),
        Text(curva.rotulo, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
