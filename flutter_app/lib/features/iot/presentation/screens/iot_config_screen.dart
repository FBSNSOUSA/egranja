import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';
import 'package:egranja_flutter/features/iot/domain/entities/iot_gateway.dart';
import 'package:egranja_flutter/features/iot/presentation/providers/iot_config_provider.dart';

/// Gateways e sensores de um galpão (D45, IOT-010, IOT-011).
///
/// O produtor cadastra o gateway e recebe, uma única vez, a API key (HTTP)
/// e o usuário/senha MQTT criados no broker (dynamic-security). O status dos
/// sensores vem do backend: nada é simulado.
class IoTConfigScreen extends ConsumerStatefulWidget {
  const IoTConfigScreen({super.key, this.galpaoId});
  final String? galpaoId;

  @override
  ConsumerState<IoTConfigScreen> createState() => _IoTConfigScreenState();
}

class _IoTConfigScreenState extends ConsumerState<IoTConfigScreen> {
  String? _galpaoId;

  @override
  void initState() {
    super.initState();
    _galpaoId = widget.galpaoId;
  }

  void _selecionar(String id) {
    setState(() => _galpaoId = id);
    ref.read(iotConfigProvider(id).notifier).fetch();
  }

  @override
  Widget build(BuildContext context) {
    final galpoes = ref.watch(galpaosProvider);
    return galpoes.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const Center(child: Text('Não foi possível carregar os galpões.')),
      data: (lista) {
        if (lista.isEmpty) return const Center(child: Text('Cadastre um galpão para configurar sensores.'));
        if (_galpaoId == null || !lista.any((g) => g.id == _galpaoId)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _selecionar(lista.first.id);
          });
          return const Center(child: CircularProgressIndicator());
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: DropdownButtonFormField<String>(
                key: const Key('iot_config_galpao'),
                initialValue: _galpaoId,
                decoration: const InputDecoration(labelText: 'Galpão'),
                items: [for (final g in lista) DropdownMenuItem(value: g.id, child: Text(g.nome))],
                onChanged: (v) => v == null ? null : _selecionar(v),
              ),
            ),
            Expanded(child: _GalpaoIoT(galpaoId: _galpaoId!)),
          ],
        );
      },
    );
  }
}

class _GalpaoIoT extends ConsumerWidget {
  const _GalpaoIoT({required this.galpaoId});
  final String galpaoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(iotConfigProvider(galpaoId));
    final notifier = ref.read(iotConfigProvider(galpaoId).notifier);
    final fmt = DateFormat('dd/MM HH:mm');

    ref.listen(iotConfigProvider(galpaoId).select((s) => s.errorMessage), (_, msg) {
      if (msg != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: AppColors.danger));
      }
    });

    return RefreshIndicator(
      onRefresh: notifier.fetch,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(child: Text('Gateways', style: Theme.of(context).textTheme.titleMedium)),
              FilledButton.icon(
                key: const Key('iot_novo_gateway'),
                onPressed: st.isSaving ? null : () => _novoGateway(context, notifier),
                icon: const Icon(Icons.add),
                label: const Text('Novo gateway'),
              ),
            ],
          ),
          if (st.isLoading && st.gateways.isEmpty) const LinearProgressIndicator(),
          if (!st.isLoading && st.gateways.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Nenhum gateway cadastrado neste galpão.'),
            ),
          for (final g in st.gateways)
            Card(
              child: ListTile(
                key: Key('gateway_${g.id}'),
                leading: Icon(Icons.router, color: g.ativo ? AppColors.primary : AppColors.gray400),
                title: Text(g.nome),
                subtitle: Text([
                  g.ativo ? 'Ativo' : 'Revogado',
                  'chave ${g.apiKeyPrefixo}…',
                  if (g.ultimoContatoEm != null) 'último contato ${fmt.format(g.ultimoContatoEm!)}',
                ].join(' · ')),
                trailing: g.ativo
                    ? PopupMenuButton<String>(
                        tooltip: 'Ações do gateway',
                        onSelected: (op) async {
                          if (op == 'rotacionar') {
                            final k = await notifier.rotacionarChave(g.id);
                            if (k != null && context.mounted) {
                              _mostrarSegredos(context, 'Nova API key', {'API key': k});
                            }
                          } else if (op == 'revogar') {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: const Text('Revogar gateway?'),
                                content: const Text('A API key e a senha MQTT deixam de funcionar na hora.'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
                                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Revogar')),
                                ],
                              ),
                            );
                            if (ok == true) await notifier.revogar(g.id);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rotacionar', child: Text('Gerar nova API key')),
                          PopupMenuItem(value: 'revogar', child: Text('Revogar')),
                        ],
                      )
                    : null,
              ),
            ),
          const SizedBox(height: 24),
          Text('Sensores', style: Theme.of(context).textTheme.titleMedium),
          if (st.sensores.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Os sensores aparecem aqui depois da primeira leitura enviada pelo gateway.'),
            ),
          for (final s in st.sensores)
            ListTile(
              key: Key('sensor_${s.tipo}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.circle,
                  size: 14,
                  color: switch (s.status) {
                    'online' => AppColors.primary,
                    'offline' => AppColors.danger,
                    _ => AppColors.gray400,
                  }),
              title: Text('${s.tipo} · ${s.status}'),
              subtitle: Text([
                if (s.ultimoValor != null) 'último valor ${s.ultimoValor}',
                if (s.ultimaLeituraEm != null) 'em ${fmt.format(s.ultimaLeituraEm!)}',
                if (s.bateriaPct != null) 'bateria ${s.bateriaPct}%',
                'esperado a cada ${s.intervaloEsperadoS ~/ 60} min',
              ].join(' · ')),
              trailing: IconButton(
                tooltip: 'Intervalo esperado',
                icon: const Icon(Icons.timer_outlined),
                onPressed: () => _intervalo(context, notifier, s),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _novoGateway(BuildContext context, IoTConfigNotifier notifier) async {
    final ctrl = TextEditingController();
    final nome = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Novo gateway'),
        content: TextField(
          key: const Key('iot_gateway_nome'),
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nome (ex.: Gateway galpão 1)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Cadastrar')),
        ],
      ),
    );
    if (nome == null || nome.trim().isEmpty) return;
    final cred = await notifier.criarGateway(nome);
    if (cred == null || !context.mounted) return;
    _mostrarSegredos(context, 'Credenciais do gateway', {
      'API key (HTTP X-API-Key)': cred.apiKey,
      'Endpoint HTTP': cred.httpEndpoint,
      if (cred.mqttUsuario != null) 'Usuário MQTT': cred.mqttUsuario!,
      if (cred.mqttSenha != null) 'Senha MQTT': cred.mqttSenha!,
      'Tópico MQTT': cred.mqttTopico,
    });
  }

  void _mostrarSegredos(BuildContext context, String titulo, Map<String, String> itens) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Copie agora: estes dados não serão mostrados de novo.',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              for (final e in itens.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.key),
                  subtitle: SelectableText(e.value),
                  trailing: IconButton(
                    tooltip: 'Copiar ${e.key}',
                    icon: const Icon(Icons.copy),
                    onPressed: () => Clipboard.setData(ClipboardData(text: e.value)),
                  ),
                ),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Já copiei'))],
      ),
    );
  }

  Future<void> _intervalo(BuildContext context, IoTConfigNotifier notifier, IoTSensorStatus s) async {
    final ctrl = TextEditingController(text: '${s.intervaloEsperadoS ~/ 60}');
    final v = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Intervalo esperado: ${s.tipo}'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Minutos entre leituras', helperText: 'Offline após 3x sem leitura'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, int.tryParse(ctrl.text)), child: const Text('Salvar')),
        ],
      ),
    );
    if (v != null && v > 0) await notifier.configurarIntervalo(s.tipo, v * 60);
  }
}
