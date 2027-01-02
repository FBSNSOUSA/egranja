import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/admin_ia/presentation/providers/admin_ia_providers.dart' show mensagemErro;
import 'package:egranja_flutter/features/whatsapp/domain/whatsapp_entities.dart';
import 'package:egranja_flutter/features/whatsapp/presentation/providers/whatsapp_providers.dart';

/// Abre o modal de envio por WhatsApp para um registro (card de pesagem,
/// mortalidade ou fechamento): prévia montada no backend, escolha de um
/// destinatário salvo ou novo e abertura do WhatsApp (WA-005).
Future<void> showWhatsappShareSheet(
  BuildContext context, {
  required String loteId,
  required String tipo,
  String? refId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: WhatsappEnvioPanel(loteId: loteId, tipo: tipo, refId: refId),
        ),
      ),
    ),
  );
}

/// Diálogo para cadastrar destinatário. Devolve o destinatário criado.
Future<DestinatarioWA?> showNovoDestinatarioDialog(BuildContext context, WidgetRef ref, String loteId) {
  final numero = TextEditingController();
  final nome = TextEditingController();
  var titular = false;
  return showDialog<DestinatarioWA>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Novo destinatário'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('campo_wa_numero'),
              controller: numero,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'WhatsApp (DDD + número)', hintText: '(49) 99900-0101'),
            ),
            TextField(
              key: const Key('campo_wa_nome'),
              controller: nome,
              decoration: const InputDecoration(labelText: 'Nome (técnico, integradora...)'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: titular,
              onChanged: (v) => setState(() => titular = v ?? false),
              title: const Text('Este número é meu e aceito receber relatórios'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('btn_salvar_destinatario'),
            onPressed: () async {
              try {
                final d = await ref
                    .read(whatsappRepositoryProvider)
                    .adicionar(loteId, numero: numero.text, nome: nome.text.trim(), titular: titular);
                if (c.mounted) Navigator.pop(c, d);
              } catch (e) {
                if (c.mounted) {
                  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(mensagemErro(e))));
                }
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    ),
  );
}

/// Prévia + destinatário + envio (deep link e, se ligada, Cloud API).
class WhatsappEnvioPanel extends ConsumerStatefulWidget {
  final String loteId;
  final String tipo;
  final String? refId;
  final String? data;

  const WhatsappEnvioPanel({super.key, required this.loteId, required this.tipo, this.refId, this.data});

  @override
  ConsumerState<WhatsappEnvioPanel> createState() => _WhatsappEnvioPanelState();
}

class _WhatsappEnvioPanelState extends ConsumerState<WhatsappEnvioPanel> {
  final _texto = TextEditingController();
  String? _textoBase;
  String? _destinatarioId;
  bool _enviando = false;

  PreviaWAArgs get _args => PreviaWAArgs(widget.loteId, widget.tipo, refId: widget.refId, data: widget.data);

  @override
  void didUpdateWidget(covariant WhatsappEnvioPanel old) {
    super.didUpdateWidget(old);
    if (old.tipo != widget.tipo || old.refId != widget.refId || old.data != widget.data) {
      _textoBase = null;
    }
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _abrirWhatsApp(DestinatarioWA d, MensagemWA m) async {
    setState(() => _enviando = true);
    try {
      final abriu = await ref.read(abrirLinkProvider)(d.deepLink(_texto.text));
      if (!abriu) {
        _snack('Não foi possível abrir o WhatsApp neste aparelho.');
        return;
      }
      // Só registra depois de abrir o WhatsApp (WA-001).
      await ref.read(whatsappRepositoryProvider).registrarCompartilhamento(widget.loteId,
          recipientId: d.id, tipo: widget.tipo, mensagem: _texto.text, refId: m.refId);
      ref.invalidate(historicoWAProvider(widget.loteId));
    } catch (e) {
      _snack(mensagemErro(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _enviarCloud(DestinatarioWA d, MensagemWA m) async {
    setState(() => _enviando = true);
    try {
      await ref.read(whatsappRepositoryProvider).enviarCloud(widget.loteId,
          recipientId: d.id, tipo: widget.tipo, refId: m.refId, data: widget.data);
      ref.invalidate(historicoWAProvider(widget.loteId));
      _snack('Mensagem na fila de envio automático.');
    } catch (e) {
      _snack(mensagemErro(e));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final previa = ref.watch(previaWAProvider(_args));
    final dests = ref.watch(destinatariosWAProvider(widget.loteId));
    final cloud = ref.watch(whatsappCloudProvider).valueOrNull ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('WhatsApp · ${rotuloTipoEnvio(widget.tipo)}', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        previa.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text(mensagemErro(e), key: const Key('previa_erro')),
          data: (m) {
            if (_textoBase != m.texto) {
              _textoBase = m.texto;
              _texto.text = m.texto;
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('campo_previa_wa'),
                  controller: _texto,
                  minLines: 4,
                  maxLines: 12,
                  decoration: const InputDecoration(labelText: 'Prévia da mensagem (pode editar)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                dests.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => Text(mensagemErro(e)),
                  data: (lista) {
                    final sel = lista.where((d) => d.id == _destinatarioId).firstOrNull ?? (lista.isNotEmpty ? lista.first : null);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: const Key('campo_destinatario_wa'),
                                isExpanded: true,
                                initialValue: sel?.id,
                                decoration: const InputDecoration(labelText: 'Destinatário'),
                                hint: const Text('Cadastre um destinatário'),
                                items: [
                                  for (final d in lista)
                                    DropdownMenuItem(value: d.id, child: Text('${d.titulo} · ${d.numeroExibicao}', overflow: TextOverflow.ellipsis)),
                                ],
                                onChanged: (v) => setState(() => _destinatarioId = v),
                              ),
                            ),
                            IconButton(
                              key: const Key('btn_novo_destinatario'),
                              tooltip: 'Novo destinatário',
                              onPressed: () async {
                                final d = await showNovoDestinatarioDialog(context, ref, widget.loteId);
                                if (d != null) {
                                  ref.invalidate(destinatariosWAProvider(widget.loteId));
                                  setState(() => _destinatarioId = d.id);
                                }
                              },
                              icon: const Icon(Icons.person_add_alt_1_outlined),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          key: const Key('btn_abrir_whatsapp'),
                          onPressed: sel == null || _enviando || _texto.text.trim().isEmpty ? null : () => _abrirWhatsApp(sel, m),
                          icon: const Icon(Icons.send),
                          label: const Text('Abrir no WhatsApp'),
                        ),
                        if (cloud) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            key: const Key('btn_enviar_cloud'),
                            onPressed: sel == null || _enviando || !sel.podeReceberCloud ? null : () => _enviarCloud(sel, m),
                            icon: const Icon(Icons.schedule_send_outlined),
                            label: Text(sel != null && !sel.podeReceberCloud
                                ? 'Envio automático: ${sel.situacaoRotulo.toLowerCase()}'
                                : 'Enviar automaticamente (API oficial)'),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}
