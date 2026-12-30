import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/date_picker_field.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';

import '../../data/operacional_api.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Estados do ciclo do galpão, na ordem do fluxo.
const List<(String, String, IconData)> kEstadosCiclo = [
  ('alojado', 'Alojado', Icons.pets),
  ('saida', 'Saída do lote', Icons.logout),
  ('limpeza', 'Limpeza e desinfecção', Icons.cleaning_services_outlined),
  ('vazio', 'Vazio sanitário', Icons.hourglass_bottom),
  ('pronto', 'Pronto para alojar', Icons.check_circle_outline),
];

/// Posição do [estado] no fluxo (0..4), ou -1 se desconhecido.
int posicaoNoCiclo(String estado) => kEstadosCiclo.indexWhere((e) => e.$1 == estado);

final cicloProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, galpaoId) {
  ref.scopeToUser();
  return ref.watch(operacionalApiProvider).ciclo(galpaoId);
});

/// Ciclo do galpão e vazio sanitário (I1). Os dias mínimos são provisórios e
/// precisam ser validados pelo veterinário.
class CicloScreen extends StatelessWidget {
  const CicloScreen({super.key, this.galpaoId});

  final String? galpaoId;

  @override
  Widget build(BuildContext context) {
    return ComGalpaoSelecionado(
      galpaoId: galpaoId,
      icone: Icons.cleaning_services_outlined,
      nivel: NivelEscrita.registro,
      builder: (context, id, granjaId) => CicloConteudo(key: ValueKey(id), galpaoId: id, granjaId: granjaId),
    );
  }
}

class CicloConteudo extends ConsumerWidget {
  const CicloConteudo({super.key, required this.galpaoId, required this.granjaId});

  final String galpaoId;
  final String granjaId;

  Future<void> _etapa(BuildContext context, WidgetRef ref, String etapa) async {
    final r = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _EtapaDialog(etapa: etapa));
    if (r == null) return;
    try {
      await ref.read(operacionalApiProvider).registrarEtapa(galpaoId, {'etapa': etapa, ...r});
      ref.invalidate(cicloProvider(galpaoId));
      if (context.mounted) mostrarSnack(context, etapa == 'limpeza' ? 'Limpeza registrada.' : 'Desinfecção registrada.');
    } catch (e) {
      if (context.mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  Future<void> _configurar(BuildContext context, WidgetRef ref, int atual) async {
    final dias = await showDialog<int>(context: context, builder: (_) => _DiasDialog(atual: atual));
    if (dias == null) return;
    try {
      await ref.read(operacionalApiProvider).configurarVazio(granjaId, dias);
      ref.invalidate(cicloProvider(galpaoId));
      if (context.mounted) mostrarSnack(context, 'Vazio sanitário mínimo: $dias dias.');
    } catch (e) {
      if (context.mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ciclo = ref.watch(cicloProvider(galpaoId));
    return ciclo.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => AppErrorWidget(message: mensagemErro(e), onRetry: () => ref.invalidate(cicloProvider(galpaoId))),
      data: (c) {
        final estado = '${c['estado']}';
        final pos = posicaoNoCiclo(estado);
        final dias = (c['vazio_dias_minimos'] as num?)?.toInt() ?? 0;
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(cicloProvider(galpaoId)),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const AvisoVeterinario(texto: 'Dias mínimos de vazio sanitário a validar pelo veterinário. O app não faz diagnóstico.'),
            const SizedBox(height: 12),
            SecaoCard(
              titulo: 'Situação do galpão',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var i = 0; i < kEstadosCiclo.length; i++)
                  ListTile(
                    key: Key('ciclo_${kEstadosCiclo[i].$1}'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    leading: Icon(
                      kEstadosCiclo[i].$3,
                      color: i == pos ? AppColors.primary : (i < pos ? AppColors.success : AppColors.gray500),
                    ),
                    title: Text(kEstadosCiclo[i].$2, style: TextStyle(fontWeight: i == pos ? FontWeight.bold : FontWeight.normal)),
                    trailing: i == pos ? const Chip(label: Text('Agora')) : null,
                  ),
                const SizedBox(height: 8),
                if (estado != 'alojado')
                  Semantics(
                    label: c['pode_alojar'] == true ? 'Pode alojar' : 'Não pode alojar ainda',
                    child: Text(
                      c['pode_alojar'] == true ? 'Pode alojar um novo lote.' : 'Ainda não pode alojar.',
                      key: const Key('ciclo_pode_alojar'),
                      style: TextStyle(fontWeight: FontWeight.bold, color: c['pode_alojar'] == true ? AppColors.success : AppColors.danger),
                    ),
                  ),
                if ('${c['motivo'] ?? ''}'.isNotEmpty) Text('${c['motivo']}'),
                if (c['vazio_fim_previsto'] != null)
                  Text('Fim do vazio previsto: ${fmtData(c['vazio_fim_previsto'])} (${c['dias_restantes'] == 1 ? 'resta 1 dia' : '${c['dias_restantes']} dias restantes'}).'),
                Text('Vazio mínimo configurado: $dias dias.', key: const Key('ciclo_dias')),
              ]),
            ),
            if (estado == 'saida' || estado == 'limpeza' || estado == 'vazio') ...[
              OpBotao(key: const Key('ciclo_registrar_limpeza'), rotulo: 'Registrar limpeza', icone: Icons.cleaning_services_outlined, onPressed: () => _etapa(context, ref, 'limpeza')),
              const SizedBox(height: 8),
              OpBotao(
                key: const Key('ciclo_registrar_desinfeccao'),
                rotulo: 'Registrar desinfecção',
                icone: Icons.sanitizer_outlined,
                secundario: true,
                onPressed: () => _etapa(context, ref, 'desinfeccao'),
              ),
              const SizedBox(height: 8),
            ],
            OpBotao(
              key: const Key('ciclo_configurar'),
              rotulo: 'Dias mínimos de vazio',
              icone: Icons.settings_outlined,
              secundario: true,
              onPressed: () => _configurar(context, ref, dias),
            ),
            const SizedBox(height: 16),
            SecaoCard(
              titulo: 'Etapas registradas',
              child: Builder(builder: (_) {
                final etapas = ((c['etapas'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
                if (etapas.isEmpty) return const Text('Nenhuma etapa registrada.');
                return Column(children: [
                  for (final e in etapas)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      minTileHeight: 48,
                      title: Text('${_rotuloEtapa('${e['etapa']}', e['alvo'] as String?)} - ${fmtData(e['data'])}'),
                      subtitle: Text([if (e['produto'] != null) '${e['produto']}', if (e['observacao'] != null) '${e['observacao']}'].join(' - ')),
                    ),
                ]);
              }),
            ),
          ]),
        );
      },
    );
  }

  static String _rotuloEtapa(String e, [String? alvo]) => switch ((e, alvo)) {
        ('limpeza', _) => 'Limpeza',
        ('desinfeccao', 'silo') => 'Desinfecção do silo',
        ('desinfeccao', 'caixa_agua') => "Desinfecção da caixa d'água",
        ('desinfeccao', _) => 'Desinfecção do galpão',
        _ => 'Liberação com justificativa',
      };
}

class _EtapaDialog extends StatefulWidget {
  const _EtapaDialog({required this.etapa});

  final String etapa;

  @override
  State<_EtapaDialog> createState() => _EtapaDialogState();
}

class _EtapaDialogState extends State<_EtapaDialog> {
  final _produto = TextEditingController();
  final _obs = TextEditingController();
  DateTime _data = DateTime.now();

  /// D125: o que foi desinfetado (só a desinfecção do galpão conta para o vazio).
  String _alvo = 'galpao';

  @override
  void dispose() {
    _produto.dispose();
    _obs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final limpeza = widget.etapa == 'limpeza';
    return AlertDialog(
      title: Text(limpeza ? 'Registrar limpeza' : 'Registrar desinfecção'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!limpeza) ...[
            SegmentedButton<String>(
              key: const Key('etapa_alvo'),
              segments: const [
                ButtonSegment(value: 'galpao', label: Text('Galpão')),
                ButtonSegment(value: 'silo', label: Text('Silo')),
                ButtonSegment(value: 'caixa_agua', label: Text("Caixa d'água")),
              ],
              selected: {_alvo},
              onSelectionChanged: (s) => setState(() => _alvo = s.first),
            ),
            const SizedBox(height: 8),
          ],
          DatePickerField(key: const Key('etapa_data'), label: 'Data', value: _data, maximumDate: DateTime.now(), onChange: (d) => setState(() => _data = d)),
          const SizedBox(height: 8),
          FormFieldWidget(key: const Key('etapa_produto'), label: limpeza ? 'Produto (opcional)' : 'Desinfetante usado', controller: _produto),
          const SizedBox(height: 8),
          FormFieldWidget(key: const Key('etapa_obs'), label: 'Observação', controller: _obs, multiline: true, numberOfLines: 2),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('etapa_salvar'),
          onPressed: () => Navigator.pop(context, {
            'data': hojeIso(_data),
            if (!limpeza) 'alvo': _alvo,
            if (_produto.text.trim().isNotEmpty) 'produto': _produto.text.trim(),
            if (_obs.text.trim().isNotEmpty) 'observacao': _obs.text.trim(),
          }),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

class _DiasDialog extends StatefulWidget {
  const _DiasDialog({required this.atual});

  final int atual;

  @override
  State<_DiasDialog> createState() => _DiasDialogState();
}

class _DiasDialogState extends State<_DiasDialog> {
  late final _c = TextEditingController(text: '${widget.atual}');
  String? _erro;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Dias mínimos de vazio'),
      content: FormFieldWidget(
        key: const Key('vazio_dias'),
        label: 'Dias',
        controller: _c,
        keyboardType: TextInputType.number,
        error: _erro,
        helperText: 'Valor a validar pelo veterinário (0 a 60).',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('vazio_salvar'),
          onPressed: () {
            final d = NumberUtils.parseInt(_c.text);
            if (d == null || d < 0 || d > 60) return setState(() => _erro = 'Informe de 0 a 60 dias');
            Navigator.pop(context, d);
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
