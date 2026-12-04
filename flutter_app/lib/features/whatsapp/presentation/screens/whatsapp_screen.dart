import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/features/admin_ia/presentation/providers/admin_ia_providers.dart' show mensagemErro;
import 'package:egranja_flutter/features/whatsapp/domain/whatsapp_entities.dart';
import 'package:egranja_flutter/features/whatsapp/presentation/providers/whatsapp_providers.dart';
import 'package:egranja_flutter/features/whatsapp/presentation/widgets/whatsapp_envio_panel.dart';

/// Tela de WhatsApp do lote (§4.12): enviar (pesagem, mortalidade, resumo
/// diário, fechamento) com prévia, destinatários salvos e histórico.
class WhatsappScreen extends ConsumerWidget {
  final String loteId;

  const WhatsappScreen({super.key, required this.loteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (loteId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('WhatsApp')),
        body: const Center(child: Text('Abra o WhatsApp a partir de um lote.')),
      );
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('WhatsApp'),
          bottom: const TabBar(tabs: [
            Tab(key: Key('tab_wa_enviar'), text: 'Enviar'),
            Tab(key: Key('tab_wa_destinatarios'), text: 'Destinatários'),
            Tab(key: Key('tab_wa_historico'), text: 'Histórico'),
          ]),
        ),
        body: TabBarView(children: [
          _EnviarTab(loteId: loteId),
          _DestinatariosTab(loteId: loteId),
          _HistoricoTab(loteId: loteId),
        ]),
      ),
    );
  }
}

class _EnviarTab extends StatefulWidget {
  final String loteId;

  const _EnviarTab({required this.loteId});

  @override
  State<_EnviarTab> createState() => _EnviarTabState();
}

class _EnviarTabState extends State<_EnviarTab> {
  String _tipo = 'resumo_diario';
  DateTime _dia = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final data = _tipo == 'resumo_diario' ? DateFormat('yyyy-MM-dd').format(_dia) : null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final t in kTiposEnvioWA)
              ChoiceChip(
                key: Key('tipo_wa_$t'),
                label: Text(rotuloTipoEnvio(t)),
                selected: _tipo == t,
                onSelected: (_) => setState(() => _tipo = t),
              ),
          ],
        ),
        if (_tipo == 'resumo_diario')
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: Text('Dia: ${DateFormat('dd/MM/yyyy').format(_dia)}'),
            trailing: TextButton(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _dia,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now(),
                );
                if (d != null) setState(() => _dia = d);
              },
              child: const Text('Trocar'),
            ),
          ),
        if (_tipo == 'pesagem' || _tipo == 'mortalidade')
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Text('Usa o registro mais recente do lote. Para outro registro, use o botão WhatsApp no card.'),
          ),
        const SizedBox(height: 8),
        WhatsappEnvioPanel(loteId: widget.loteId, tipo: _tipo, data: data),
      ],
    );
  }
}

class _DestinatariosTab extends ConsumerWidget {
  final String loteId;

  const _DestinatariosTab({required this.loteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(destinatariosWAProvider(loteId));
    final cloud = ref.watch(whatsappCloudProvider).valueOrNull ?? false;
    final messenger = ScaffoldMessenger.of(context);
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        key: const Key('fab_novo_destinatario'),
        tooltip: 'Novo destinatário',
        onPressed: () async {
          final d = await showNovoDestinatarioDialog(context, ref, loteId);
          if (d != null) ref.invalidate(destinatariosWAProvider(loteId));
        },
        child: const Icon(Icons.person_add_alt_1),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(mensagemErro(e))),
        data: (lista) => lista.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Nenhum destinatário salvo. Cadastre o técnico ou a integradora.', textAlign: TextAlign.center),
                ),
              )
            : ListView.separated(
                itemCount: lista.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final d = lista[i];
                  return ListTile(
                    key: Key('destinatario_${d.numero}'),
                    leading: const Icon(Icons.person_outline),
                    title: Text(d.titulo),
                    subtitle: Text(cloud ? '${d.numeroExibicao} · ${d.situacaoRotulo}' : d.numeroExibicao),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (cloud && d.situacao == 'aguardando_consentimento')
                          IconButton(
                            tooltip: 'Reenviar convite',
                            icon: const Icon(Icons.mark_email_unread_outlined),
                            onPressed: () async {
                              try {
                                await ref.read(whatsappRepositoryProvider).convidar(loteId, d.id);
                                messenger.showSnackBar(const SnackBar(content: Text('Convite enviado.')));
                              } catch (e) {
                                messenger.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
                              }
                            },
                          ),
                        IconButton(
                          key: Key('btn_remover_destinatario_${d.numero}'),
                          tooltip: 'Remover',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            try {
                              await ref.read(whatsappRepositoryProvider).remover(loteId, d.id);
                              ref.invalidate(destinatariosWAProvider(loteId));
                            } catch (e) {
                              messenger.showSnackBar(SnackBar(content: Text(mensagemErro(e))));
                            }
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _HistoricoTab extends ConsumerWidget {
  final String loteId;

  const _HistoricoTab({required this.loteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(historicoWAProvider(loteId));
    final fmt = DateFormat('dd/MM/yyyy HH:mm', 'pt_BR');
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(historicoWAProvider(loteId)),
      child: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text(mensagemErro(e)))]),
        data: (itens) => itens.isEmpty
            ? ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('Nenhum envio registrado.', textAlign: TextAlign.center))])
            : ListView.separated(
                itemCount: itens.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final h = itens[i];
                  return ListTile(
                    leading: Icon(h.canal == 'cloud_api' ? Icons.schedule_send_outlined : Icons.open_in_new),
                    title: Text('${rotuloTipoEnvio(h.tipoEnvio)} · ${h.destinatario ?? h.numero ?? ''}'),
                    subtitle: Text([
                      h.statusRotulo,
                      fmt.format(h.createdAt.toLocal()),
                      if (h.erroTitulo != null) h.erroTitulo!,
                    ].join(' · ')),
                  );
                },
              ),
      ),
    );
  }
}
