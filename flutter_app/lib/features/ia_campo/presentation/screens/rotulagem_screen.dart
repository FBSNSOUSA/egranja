import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/utils/decimal_input.dart';

import '../../domain/ia_campo_models.dart';
import '../providers/ia_campo_providers.dart';
import '../widgets/ia_campo_widgets.dart';

/// Rotulagem do técnico e do veterinário: confirmar ou corrigir cada
/// estimativa. Os rótulos alimentam a calibração do peso e a precisão medida.
class RotulagemScreen extends ConsumerWidget {
  final String loteId;

  const RotulagemScreen({super.key, required this.loteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fila = ref.watch(iaCampoFilaProvider(loteId));
    return Scaffold(
      appBar: AppBar(title: const Text('Rotular capturas (Beta)')),
      body: fila.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Não foi possível carregar a fila.\n${mensagemDoErro(e)}', textAlign: TextAlign.center)),
        data: (f) => f.itens.isEmpty
            ? const Center(child: Text('Nada para rotular agora.', key: Key('fila_vazia')))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('Você rotula como: ${_papel(f.papel)}', key: const Key('papel_rotulador')),
                  const SizedBox(height: 8),
                  for (final c in f.itens) _ItemRotulo(loteId: loteId, c: c),
                ],
              ),
      ),
    );
  }

  static String _papel(String p) => switch (p) {
        'veterinario' => 'médico-veterinário (peso maior)',
        'tecnico' => 'técnico',
        _ => 'produtor',
      };
}

/// Pergunta da correção de cada tipo.
String perguntaCorrecao(String tipo) => switch (tipo) {
      TipoCaptura.peso => 'Peso médio real na balança (g)',
      TipoCaptura.cama => 'Escore correto (0 a 4)',
      _ => 'Índice que você atribui (0 a 100)',
    };

class _ItemRotulo extends ConsumerWidget {
  final String loteId;
  final CapturaIA c;

  const _ItemRotulo({required this.loteId, required this.c});

  Future<void> _enviar(BuildContext context, WidgetRef ref, {required bool confirmado, double? valor}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(iaCampoApiProvider).rotular(loteId, c.id, confirmado: confirmado, valor: valor);
      ref.invalidate(iaCampoFilaProvider(loteId));
      ref.invalidate(iaCampoResumoProvider(loteId));
      messenger.showSnackBar(const SnackBar(content: Text('Rótulo registrado. Obrigado!')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Não foi possível salvar: ${mensagemDoErro(e)}')));
    }
  }

  Future<void> _corrigir(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final valor = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Corrigir estimativa'),
        content: TextField(
          key: const Key('campo_valor_correto'),
          controller: ctrl,
          autofocus: true,
          keyboardType: NumericInput.decimalKeyboard,
          inputFormatters: NumericInput.decimal(decimalDigits: 1),
          decoration: InputDecoration(labelText: perguntaCorrecao(c.tipo)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancelar')),
          FilledButton(
            key: const Key('btn_salvar_correcao'),
            onPressed: () => Navigator.of(ctx).pop(double.tryParse(ctrl.text.replaceAll(',', '.'))),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (valor != null && context.mounted) {
      await _enviar(context, ref, confirmado: false, valor: valor);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = c.resultado;
    return Card(
      key: Key('item_rotulo_${c.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('${TipoCaptura.rotulo(c.tipo)}${c.regiao != null ? ' · ${c.regiao}' : ''}',
                    style: Theme.of(context).textTheme.titleSmall)),
            const SeloBeta(),
          ]),
          const SizedBox(height: 4),
          Text(r == null ? 'Sem estimativa' : valorResultado(r)),
          if (r?.confianca != null)
            Text('Confiança do modelo: ${(r!.confianca! * 100).round()}%', style: const TextStyle(fontSize: 12)),
          Wrap(spacing: 8, children: [
            TextButton.icon(
              key: Key('btn_confirmar_${c.id}'),
              icon: const Icon(Icons.check),
              label: const Text('Confirmar'),
              onPressed: r?.valor == null ? null : () => _enviar(context, ref, confirmado: true),
            ),
            TextButton.icon(
              key: Key('btn_corrigir_${c.id}'),
              icon: const Icon(Icons.edit),
              label: const Text('Corrigir'),
              onPressed: () => _corrigir(context, ref),
            ),
          ]),
        ]),
      ),
    );
  }
}
