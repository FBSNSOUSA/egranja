import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/admin_ia/domain/admin_ia_entities.dart';
import 'package:egranja_flutter/features/admin_ia/presentation/providers/admin_ia_providers.dart';
import 'package:egranja_flutter/features/admin_ia/presentation/screens/provedor_form_screen.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

/// Administração do Registro de Provedores de IA (D40): provedores, ordem de
/// uso por capacidade (arrastar e soltar), uso e custo, auditoria. Só admin;
/// o backend continua sendo a autoridade.
class AdminIAScreen extends ConsumerWidget {
  const AdminIAScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tipo = ref.watch(authNotifierProvider.select((s) => s.user?.tipo));
    if (tipo != 'admin') {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Acesso restrito ao administrador da plataforma.',
                textAlign: TextAlign.center),
          ),
        ),
      );
    }
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Provedores de IA'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(key: Key('tab_provedores'), text: 'Provedores'),
              Tab(key: Key('tab_ordem'), text: 'Ordem de uso'),
              Tab(key: Key('tab_uso'), text: 'Uso e custo'),
              Tab(key: Key('tab_auditoria'), text: 'Auditoria'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            ProvedoresTab(),
            OrdemTab(),
            UsoTab(),
            AuditoriaTab(),
          ],
        ),
      ),
    );
  }
}

// ── Provedores ───────────────────────────────────────────────────────────

class ProvedoresTab extends ConsumerWidget {
  const ProvedoresTab({super.key});

  Future<void> _abrirForm(BuildContext context, WidgetRef ref,
      [ProvedorIA? p]) async {
    final salvou = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ProvedorFormScreen(provedor: p)),
    );
    if (salvou == true) {
      ref.invalidate(provedoresIAProvider);
      ref.invalidate(ordemIAProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(provedoresIAProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('btn_adicionar_provedor'),
        onPressed: () => _abrirForm(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Adicionar provedor'),
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(provedoresIAProvider),
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _Erro(
              mensagem: mensagemErro(e),
              onRetry: () => ref.invalidate(provedoresIAProvider)),
          data: (lista) => ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              const _LimiteDiarioCard(),
              if (lista.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'Nenhum provedor cadastrado. Sem provedor ativo, o assistente de IA fica indisponível.',
                      textAlign: TextAlign.center),
                ),
              for (final p in lista)
                _ProvedorCard(provedor: p, onEditar: () => _abrirForm(context, ref, p)),
            ],
          ),
        ),
      ),
    );
  }
}

class _LimiteDiarioCard extends ConsumerStatefulWidget {
  const _LimiteDiarioCard();

  @override
  ConsumerState<_LimiteDiarioCard> createState() => _LimiteDiarioCardState();
}

class _LimiteDiarioCardState extends ConsumerState<_LimiteDiarioCard> {
  final _ctrl = TextEditingController();
  bool _salvando = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    final v = NumberUtils.parseInt(_ctrl.text);
    if (v == null) return;
    setState(() => _salvando = true);
    try {
      await ref.read(adminIARepositoryProvider).salvarLimiteDiario(v);
      ref.invalidate(limiteDiarioIAProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Limite diário atualizado.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(mensagemErro(e))));
      }
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(limiteDiarioIAProvider);
    async.whenData((v) {
      if (_ctrl.text.isEmpty) _ctrl.text = '$v';
    });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Expanded(
              child: Text('Limite de consultas por usuário por dia (0 = sem limite)'),
            ),
            SizedBox(
              width: 90,
              child: TextField(
                key: const Key('campo_limite_diario'),
                controller: _ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              key: const Key('btn_salvar_limite'),
              tooltip: 'Salvar limite',
              onPressed: _salvando ? null : _salvar,
              icon: const Icon(Icons.save_outlined),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProvedorCard extends ConsumerWidget {
  final ProvedorIA provedor;
  final VoidCallback onEditar;

  const _ProvedorCard({required this.provedor, required this.onEditar});

  Future<void> _acao(BuildContext context, WidgetRef ref,
      Future<void> Function() fn, String ok) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await fn();
      ref.invalidate(provedoresIAProvider);
      ref.invalidate(ordemIAProvider);
      messenger.showSnackBar(SnackBar(content: Text(ok)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
    }
  }

  Future<void> _testar(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await ref.read(adminIARepositoryProvider).testar(provedor.id);
      messenger.showSnackBar(SnackBar(
        content: Text(r.ok
            ? 'Conexão OK · ${NumberUtils.formatInt(r.latenciaMs)} ms · ${r.modelo}'
            : 'Falhou: ${r.erro}'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
    }
  }

  Future<void> _remover(BuildContext context, WidgetRef ref) async {
    final confirma = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remover provedor?'),
        content: Text('O provedor "${provedor.nome}" sai de todas as filas.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
              key: const Key('btn_confirmar_remocao'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Remover')),
        ],
      ),
    );
    if (confirma != true || !context.mounted) return;
    await _acao(context, ref,
        () => ref.read(adminIARepositoryProvider).remover(provedor.id, forcar: true),
        'Provedor removido.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final p = provedor;
    final limite = p.limiteCustoMensal;
    return Card(
      key: Key('card_provedor_${p.nome}'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(p.nome,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600)),
                ),
                Semantics(
                  label: 'Ativo',
                  child: Switch(
                    key: Key('switch_ativo_${p.nome}'),
                    value: p.ativo,
                    onChanged: (v) => _acao(
                        context,
                        ref,
                        () => ref.read(adminIARepositoryProvider).definirAtivo(p.id, v),
                        v ? 'Provedor ativado.' : 'Provedor desativado.'),
                  ),
                ),
              ],
            ),
            Text('${p.tipoAdaptador} · ${p.modelo}', style: theme.textTheme.bodySmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final c in p.capacidades) Chip(label: Text(rotuloCapacidade(c))),
                Chip(
                  avatar: Icon(p.externo ? Icons.public : Icons.home_work_outlined, size: 18),
                  label: Text(p.externo ? 'Externo' : 'Interno'),
                ),
                Chip(label: Text(p.situacao)),
                if (p.temChave) Chip(label: Text('Chave ••••${p.apiKeyLast4 ?? ''}')),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              limite == null
                  ? 'Custo no mês: ${p.moeda} ${NumberUtils.formatDecimal(p.custoMes, 4)} (sem teto)'
                  : 'Custo no mês: ${p.moeda} ${NumberUtils.formatDecimal(p.custoMes, 4)} de ${NumberUtils.formatDecimal(limite, 2)}',
              style: theme.textTheme.bodySmall,
            ),
            if (limite != null && limite > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: LinearProgressIndicator(
                    value: (p.custoMes / limite).clamp(0, 1).toDouble(),
                    minHeight: 6),
              ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  key: Key('btn_testar_${p.nome}'),
                  onPressed: () => _testar(context, ref),
                  icon: const Icon(Icons.network_check),
                  label: const Text('Testar conexão'),
                ),
                TextButton.icon(
                  key: Key('btn_editar_${p.nome}'),
                  onPressed: onEditar,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar'),
                ),
                if (p.breaker != 'fechado')
                  TextButton.icon(
                    onPressed: () => _acao(context, ref,
                        () => ref.read(adminIARepositoryProvider).resetarBreaker(p.id),
                        'Provedor recolocado na fila.'),
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Recolocar na fila'),
                  ),
                TextButton.icon(
                  key: Key('btn_remover_${p.nome}'),
                  onPressed: () => _remover(context, ref),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Remover'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Ordem de uso ─────────────────────────────────────────────────────────

class OrdemTab extends ConsumerWidget {
  const OrdemTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(ordemIAProvider);
    final provs = ref.watch(provedoresIAProvider).valueOrNull ?? const <ProvedorIA>[];
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _Erro(
          mensagem: mensagemErro(e),
          onRetry: () => ref.read(ordemIAProvider.notifier).carregar()),
      data: (ordem) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text(
              'Arraste para definir a ordem. Se o 1º falhar (tempo esgotado, erro, limite ou orçamento), o próximo é usado.'),
          const SizedBox(height: 8),
          for (final c in kCapacidades)
            OrdemCapacidadeCard(
              capacidade: c,
              itens: ordem.ordem[c] ?? const [],
              semProvedor: ordem.semProvedor.contains(c),
              disponiveis: provs
                  .where((p) =>
                      p.capacidades.contains(c) &&
                      !(ordem.ordem[c] ?? const []).any((x) => x.id == p.id))
                  .toList(),
            ),
        ],
      ),
    );
  }
}

/// Lista reordenável (arrastar e soltar) de uma capacidade.
class OrdemCapacidadeCard extends ConsumerWidget {
  final String capacidade;
  final List<ProvedorRef> itens;
  final bool semProvedor;
  final List<ProvedorIA> disponiveis;

  const OrdemCapacidadeCard({
    super.key,
    required this.capacidade,
    required this.itens,
    required this.semProvedor,
    required this.disponiveis,
  });

  Future<void> _rodar(BuildContext context, Future<void> Function() fn) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await fn();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(ordemIAProvider.notifier);
    return Card(
      key: Key('ordem_$capacidade'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(rotuloCapacidade(capacidade),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                if (disponiveis.isNotEmpty)
                  PopupMenuButton<ProvedorIA>(
                    key: Key('btn_incluir_$capacidade'),
                    tooltip: 'Incluir provedor',
                    icon: const Icon(Icons.playlist_add),
                    onSelected: (p) => _rodar(
                        context,
                        () => notifier.incluir(capacidade,
                            ProvedorRef(id: p.id, nome: p.nome, ativo: p.ativo, externo: p.externo))),
                    itemBuilder: (_) => [
                      for (final p in disponiveis) PopupMenuItem(value: p, child: Text(p.nome)),
                    ],
                  ),
              ],
            ),
            if (semProvedor)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 4),
                color: Theme.of(context).colorScheme.errorContainer,
                child: Text('Sem provedor ativo: esta capacidade fica indisponível.',
                    style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
              ),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorder: (de, para) => _rodar(context, () => notifier.mover(capacidade, de, para)),
              children: [
                for (var i = 0; i < itens.length; i++)
                  ListTile(
                    key: ValueKey('${capacidade}_${itens[i].id}'),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: const Icon(Icons.drag_handle, semanticLabel: 'Arrastar'),
                    ),
                    title: Text('${i + 1}. ${itens[i].nome}'),
                    subtitle: Text([
                      itens[i].externo ? 'Externo' : 'Interno',
                      if (!itens[i].ativo) 'inativo',
                      if (itens[i].breaker != 'fechado') 'fora da fila',
                    ].join(' · ')),
                    trailing: IconButton(
                      tooltip: 'Tirar da lista',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: () => _rodar(context, () => notifier.retirar(capacidade, itens[i].id)),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Uso e custo ──────────────────────────────────────────────────────────

class UsoTab extends ConsumerStatefulWidget {
  const UsoTab({super.key});

  @override
  ConsumerState<UsoTab> createState() => _UsoTabState();
}

class _UsoTabState extends ConsumerState<UsoTab> {
  late DateTime _mes = DateTime(DateTime.now().year, DateTime.now().month);

  String get _mesStr => DateFormat('yyyy-MM').format(_mes);

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(usoIAProvider(_mesStr));
    final rotuloMes = DateFormat('MMMM y', 'pt_BR').format(_mes);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('btn_mes_anterior'),
              tooltip: 'Mês anterior',
              onPressed: () => setState(() => _mes = DateTime(_mes.year, _mes.month - 1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(child: Text(rotuloMes, textAlign: TextAlign.center)),
            IconButton(
              tooltip: 'Próximo mês',
              onPressed: () => setState(() => _mes = DateTime(_mes.year, _mes.month + 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        async.when(
          loading: () => const Padding(
              padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => _Erro(
              mensagem: mensagemErro(e), onRetry: () => ref.invalidate(usoIAProvider(_mesStr))),
          data: (uso) => _UsoConteudo(uso: uso),
        ),
      ],
    );
  }
}

class _UsoConteudo extends StatelessWidget {
  final UsoIA uso;

  const _UsoConteudo({required this.uso});

  @override
  Widget build(BuildContext context) {
    final t = uso.total;
    String pct(double v) => NumberUtils.formatPercentage(v);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Metrica(titulo: 'Chamadas', valor: NumberUtils.formatInt(t.chamadas)),
            _Metrica(titulo: 'Custo estimado', valor: NumberUtils.formatDecimal(t.custo, 4)),
            _Metrica(titulo: 'Falhas', valor: pct(t.taxaFalha)),
            _Metrica(titulo: 'Fallback', valor: pct(t.taxaFallback)),
          ],
        ),
        const SizedBox(height: 12),
        if (uso.dias.isNotEmpty)
          SizedBox(
            height: 180,
            child: BarChart(
              BarChartData(
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, _) => Text('${v.toInt()}',
                          style: const TextStyle(fontSize: 10)),
                    ),
                  ),
                ),
                barGroups: [
                  for (final d in uso.dias)
                    BarChartGroupData(x: d.dia.day, barRods: [
                      BarChartRodData(toY: d.chamadas.toDouble(), width: 8),
                    ]),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            key: const Key('tabela_uso'),
            columns: const [
              DataColumn(label: Text('Provedor')),
              DataColumn(label: Text('Chamadas'), numeric: true),
              DataColumn(label: Text('Custo'), numeric: true),
              DataColumn(label: Text('% falha'), numeric: true),
              DataColumn(label: Text('% fallback'), numeric: true),
              DataColumn(label: Text('p95 (ms)'), numeric: true),
            ],
            rows: [
              for (final p in [...uso.provedores, t])
                DataRow(cells: [
                  DataCell(Text(p.nome)),
                  DataCell(Text(NumberUtils.formatInt(p.chamadas))),
                  DataCell(Text(NumberUtils.formatDecimal(p.custo, 4))),
                  DataCell(Text(pct(p.taxaFalha))),
                  DataCell(Text(pct(p.taxaFallback))),
                  DataCell(Text(NumberUtils.formatInt(p.latenciaP95))),
                ]),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('btn_exportar_csv'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: uso.toCsv()));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('CSV copiado para a área de transferência.')));
              }
            },
            icon: const Icon(Icons.table_view_outlined),
            label: const Text('Copiar CSV'),
          ),
        ),
      ],
    );
  }
}

class _Metrica extends StatelessWidget {
  final String titulo;
  final String valor;

  const _Metrica({required this.titulo, required this.valor});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 150,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: Theme.of(context).textTheme.bodySmall),
                Text(valor, style: Theme.of(context).textTheme.titleLarge),
              ],
            ),
          ),
        ),
      );
}

// ── Auditoria ────────────────────────────────────────────────────────────

class AuditoriaTab extends ConsumerWidget {
  const AuditoriaTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(auditoriaIAProvider);
    final fmt = DateFormat('dd/MM/yyyy HH:mm', 'pt_BR');
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _Erro(
          mensagem: mensagemErro(e), onRetry: () => ref.invalidate(auditoriaIAProvider)),
      data: (itens) => itens.isEmpty
          ? const Center(child: Text('Nenhuma alteração registrada.'))
          : ListView.separated(
              itemCount: itens.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final a = itens[i];
                return ListTile(
                  leading: const Icon(Icons.history),
                  title: Text('${a.acaoRotulo}${a.resumo.isEmpty ? '' : ': ${a.resumo}'}'),
                  subtitle: Text(
                      '${a.usuarioNome ?? 'Sistema'} · ${fmt.format(a.createdAt.toLocal())}'),
                );
              },
            ),
    );
  }
}

class _Erro extends StatelessWidget {
  final String mensagem;
  final VoidCallback onRetry;

  const _Erro({required this.mensagem, required this.onRetry});

  @override
  Widget build(BuildContext context) => ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(mensagem, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: onRetry, child: const Text('Tentar de novo')),
              ],
            ),
          ),
        ],
      );
}
