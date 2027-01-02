import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';

import '../../domain/regras_operacionais.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Pragas e roedores (L4): pontos de controle (isca, armadilha e armadilha de
/// cascudinho, D131), inspeção em poucos toques e histórico por ponto. Tudo
/// grava no aparelho e sincroniza depois.
class PragasScreen extends StatelessWidget {
  const PragasScreen({super.key, this.galpaoId});

  final String? galpaoId;

  @override
  Widget build(BuildContext context) {
    return ComGalpaoSelecionado(
      galpaoId: galpaoId,
      icone: Icons.pest_control_rodent_outlined,
      nivel: NivelEscrita.registro,
      builder: (context, id, granjaId) => PragasConteudo(key: ValueKey(id), galpaoId: id),
    );
  }
}

class PragasConteudo extends ConsumerWidget {
  const PragasConteudo({super.key, required this.galpaoId});

  final String galpaoId;

  Future<void> _novoPonto(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _PontoDialog());
    if (r == null) return;
    final repo = ref.read(syncedRecordsProvider);
    final reg = {'galpao_id': galpaoId, 'ativo': true, ...r};
    await repo.save(entity: SyncEntity.pontoPraga, id: repo.newId(), record: reg, payload: reg);
    if (context.mounted) mostrarSnack(context, msgSalvoNoAparelho('Ponto salvo'));
  }

  Future<void> _inspecionar(BuildContext context, WidgetRef ref, Map<String, dynamic> ponto,
      {required bool atividade, bool iscaTrocada = false, String? obs, int? contagem}) async {
    final repo = ref.read(syncedRecordsProvider);
    final reg = {
      'galpao_id': galpaoId,
      'ponto_id': ponto['id'],
      'data': hojeIso(),
      'atividade': atividade,
      'isca_trocada': iscaTrocada,
      'contagem': ?contagem,
      'observacao': ?obs,
    };
    await repo.save(entity: SyncEntity.inspecaoPraga, id: repo.newId(), record: reg, payload: reg);
    if (context.mounted) mostrarSnack(context, msgSalvoNoAparelho('Inspeção salva'));
  }

  Future<void> _comAtividade(BuildContext context, WidgetRef ref, Map<String, dynamic> ponto) async {
    final r = await showModalBottomSheet<({bool isca, String obs, int? contagem})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        top: false,
        child: _AtividadeSheet(codigo: '${ponto['codigo']}', cascudinho: ponto['tipo'] == 'cascudinho'),
      ),
    );
    if (r == null || !context.mounted) return;
    await _inspecionar(context, ref, ponto, atividade: true, iscaTrocada: r.isca, obs: r.obs.isEmpty ? null : r.obs, contagem: r.contagem);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pontos = (ref
                .watch(registrosLocaisProvider((entity: SyncEntity.pontoPraga, parentId: galpaoId, campoData: 'codigo')))
                .valueOrNull ??
            const <Map<String, dynamic>>[])
        .toList()
      ..sort((a, b) => '${a['codigo']}'.compareTo('${b['codigo']}'));
    final inspecoes = ref
            .watch(registrosLocaisProvider((entity: SyncEntity.inspecaoPraga, parentId: galpaoId, campoData: 'data')))
            .valueOrNull ??
        const <Map<String, dynamic>>[];

    final hoje = DateTime.now();
    final linhas = <({Map<String, dynamic> ponto, String situacao, Map<String, dynamic>? ultima})>[];
    for (final p in pontos) {
      final minhas = inspecoes.where((i) => i['ponto_id'] == p['id']).toList();
      final ultima = minhas.isEmpty ? null : minhas.first;
      final criado = DateTime.tryParse('${p['created_at'] ?? ''}')?.toLocal() ?? hoje;
      linhas.add((
        ponto: p,
        ultima: ultima,
        situacao: situacaoPonto(
          ativo: p['ativo'] != false,
          periodicidadeDias: (p['periodicidade_dias'] as num?)?.toInt() ?? 7,
          ultimaInspecao: ultima == null ? null : DateTime.tryParse('${ultima['data']}'),
          criadoEm: criado,
          hoje: hoje,
        ),
      ));
    }
    final atrasados = linhas.where((l) => l.situacao == 'atrasado').length;
    final comAtividade = linhas.where((l) => l.ultima?['atividade'] == true).length;

    return ListView(padding: const EdgeInsets.all(16), children: [
      const AvisoVeterinario(texto: 'Periodicidade padrão a validar pelo veterinário. O app não faz diagnóstico.'),
      const SizedBox(height: 12),
      SecaoCard(
        titulo: 'Situação do galpão',
        acao: OpBotao(key: const Key('ponto_novo'), rotulo: 'Novo ponto', icone: Icons.add, secundario: true, onPressed: () => _novoPonto(context, ref)),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          Chip(label: Text('${linhas.length} ${NumberUtils.pluralizar(linhas.length, 'ponto', 'pontos')}')),
          Chip(
            key: const Key('pragas_atrasados'),
            avatar: Icon(Icons.schedule, size: 18, color: atrasados > 0 ? AppColors.danger : AppColors.success),
            label: Text('$atrasados ${NumberUtils.pluralizar(atrasados, 'atrasado', 'atrasados')}'),
          ),
          Chip(label: Text('$comAtividade com atividade na última inspeção')),
        ]),
      ),
      if (linhas.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('Nenhum ponto de controle. Toque em "Novo ponto" para cadastrar iscas e armadilhas.')),
        ),
      for (final l in linhas)
        Card(
          key: Key('ponto_${l.ponto['id']}'),
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(switch (l.ponto['tipo']) {
                  'armadilha' => Icons.pest_control_outlined,
                  'cascudinho' => Icons.bug_report_outlined,
                  _ => Icons.circle_outlined,
                }),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${l.ponto['codigo']}${l.ponto['posicao'] != null ? '  -  ${l.ponto['posicao']}' : ''}',
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                SyncBadge(status: l.ponto['sync_status'] as String?),
                const SizedBox(width: 8),
                _SituacaoChip(situacao: l.situacao),
              ]),
              const SizedBox(height: 4),
              Text(
                '${rotuloTipoPonto(l.ponto['tipo'] as String?)} · a cada ${l.ponto['periodicidade_dias'] ?? 7} dias. '
                'Última inspeção: ${l.ultima == null ? 'nunca' : '${fmtData(l.ultima!['data'])} (${descreverInspecao(l.ultima!)})'}',
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: OpBotao(
                    key: Key('inspecao_sem_${l.ponto['id']}'),
                    rotulo: 'Sem atividade',
                    icone: Icons.check,
                    onPressed: () => _inspecionar(context, ref, l.ponto, atividade: false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OpBotao(
                    key: Key('inspecao_com_${l.ponto['id']}'),
                    rotulo: 'Com atividade',
                    icone: Icons.warning_amber,
                    secundario: true,
                    onPressed: () => _comAtividade(context, ref, l.ponto),
                  ),
                ),
              ]),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Histórico do ponto'),
                children: [
                  for (final i in inspecoes.where((i) => i['ponto_id'] == l.ponto['id']).take(10))
                    ListTile(
                      dense: true,
                      minTileHeight: 48,
                      title: Text('${fmtData(i['data'])} - ${descreverInspecao(i)}'),
                      subtitle: Text([
                        if (i['isca_trocada'] == true) 'isca trocada',
                        if (i['observacao'] != null) '${i['observacao']}',
                      ].join(' - ')),
                      trailing: SyncBadge(status: i['sync_status'] as String?),
                    ),
                ],
              ),
            ]),
          ),
        ),
    ]);
  }
}

class _SituacaoChip extends StatelessWidget {
  const _SituacaoChip({required this.situacao});

  final String situacao;

  @override
  Widget build(BuildContext context) {
    final (cor, texto) = switch (situacao) {
      'atrasado' => (AppColors.danger, 'Atrasado'),
      'inativo' => (AppColors.gray600, 'Inativo'),
      _ => (AppColors.success, 'Em dia'),
    };
    return Semantics(
      label: 'Situação: $texto',
      child: Text(texto, style: TextStyle(color: cor, fontWeight: FontWeight.w700)),
    );
  }
}

class _PontoDialog extends StatefulWidget {
  const _PontoDialog();

  @override
  State<_PontoDialog> createState() => _PontoDialogState();
}

class _PontoDialogState extends State<_PontoDialog> {
  final _codigo = TextEditingController();
  final _posicao = TextEditingController();
  final _periodo = TextEditingController(text: '7');
  String _tipo = 'isca';
  String? _erro;

  @override
  void dispose() {
    _codigo.dispose();
    _posicao.dispose();
    _periodo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: const Text('Novo ponto de controle'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SegmentedButton<String>(
            key: const Key('ponto_tipo'),
            showSelectedIcon: false,
            style: const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6))),
            segments: const [
              ButtonSegment(value: 'isca', label: Text('Isca')),
              ButtonSegment(value: 'armadilha', label: Text('Armadilha')),
              ButtonSegment(value: 'cascudinho', label: Text('Cascudinho')),
            ],
            selected: {_tipo},
            onSelectionChanged: (s) => setState(() => _tipo = s.first),
          ),
          const SizedBox(height: 8),
          FormFieldWidget(key: const Key('ponto_codigo'), label: 'Código', controller: _codigo, required: true, error: _erro),
          const SizedBox(height: 8),
          FormFieldWidget(key: const Key('ponto_posicao'), label: 'Posição (opcional)', controller: _posicao),
          const SizedBox(height: 8),
          FormFieldWidget(
            key: const Key('ponto_periodicidade'),
            label: 'Periodicidade',
            suffix: 'dias',
            controller: _periodo,
            keyboardType: TextInputType.number,
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('ponto_salvar'),
          onPressed: () {
            final dias = NumberUtils.parseInt(_periodo.text) ?? 0;
            if (_codigo.text.trim().isEmpty) return setState(() => _erro = 'Informe o código');
            if (dias < 1 || dias > 90) return setState(() => _erro = 'Periodicidade entre 1 e 90 dias');
            Navigator.pop(context, {
              'tipo': _tipo,
              'codigo': _codigo.text.trim(),
              if (_posicao.text.trim().isNotEmpty) 'posicao': _posicao.text.trim(),
              'periodicidade_dias': dias,
            });
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

class _AtividadeSheet extends StatefulWidget {
  const _AtividadeSheet({required this.codigo, this.cascudinho = false});

  final String codigo;

  /// Armadilha de cascudinho: pede a contagem de insetos (D131).
  final bool cascudinho;

  @override
  State<_AtividadeSheet> createState() => _AtividadeSheetState();
}

class _AtividadeSheetState extends State<_AtividadeSheet> {
  final _obs = TextEditingController();
  final _contagem = TextEditingController();
  bool _isca = false;

  @override
  void dispose() {
    _obs.dispose();
    _contagem.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Atividade em ${widget.codigo}', style: Theme.of(context).textTheme.titleMedium),
        if (widget.cascudinho) ...[
          const SizedBox(height: 8),
          FormFieldWidget(
            key: const Key('inspecao_contagem'),
            label: 'Cascudinhos na armadilha',
            suffix: 'insetos',
            controller: _contagem,
            keyboardType: TextInputType.number,
          ),
        ],
        SwitchListTile(
          key: const Key('inspecao_isca_trocada'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Isca trocada'),
          value: _isca,
          onChanged: (v) => setState(() => _isca = v),
        ),
        FormFieldWidget(key: const Key('inspecao_obs'), label: 'Observação', controller: _obs, multiline: true, numberOfLines: 2),
        const SizedBox(height: 12),
        OpBotao(
          key: const Key('inspecao_salvar'),
          rotulo: 'Registrar inspeção',
          icone: Icons.save_outlined,
          onPressed: () => Navigator.pop(
            context,
            (isca: _isca, obs: _obs.text.trim(), contagem: widget.cascudinho ? NumberUtils.parseInt(_contagem.text) : null),
          ),
        ),
      ]),
    );
  }
}

/// Rótulo do tipo do ponto de controle.
String rotuloTipoPonto(String? tipo) => switch (tipo) {
      'armadilha' => 'Armadilha',
      'cascudinho' => 'Armadilha de cascudinho',
      _ => 'Isca',
    };

/// Resumo de uma inspeção: atividade e, no cascudinho, a contagem.
String descreverInspecao(Map<String, dynamic> i) {
  final c = (i['contagem'] as num?)?.toInt();
  if (c != null) return c == 0 ? 'nenhum inseto' : (c == 1 ? '1 inseto' : '$c insetos');
  return i['atividade'] == true ? 'com atividade' : 'sem atividade';
}
