import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/ia_campo_models.dart';
import '../providers/ia_campo_providers.dart';
import '../widgets/ia_campo_widgets.dart';

/// Liga/desliga da IA de campo por granja (só o proprietário altera).
class IACampoConfigScreen extends ConsumerWidget {
  final String granjaId;

  const IACampoConfigScreen({super.key, required this.granjaId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(iaCampoConfigProvider(granjaId));

    Future<void> salvar(ConfigIACampo novo) async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await ref.read(iaCampoApiProvider).salvarConfig(granjaId, novo);
        ref.invalidate(iaCampoConfigProvider(granjaId));
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text('Não foi possível salvar (só o proprietário altera): ${mensagemDoErro(e)}')));
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('IA de campo (Beta)')),
      body: cfg.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Não foi possível carregar.\n${mensagemDoErro(e)}', textAlign: TextAlign.center)),
        data: (c) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Align(alignment: Alignment.centerLeft, child: SeloBeta()),
            const SizedBox(height: 8),
            const Text(
              'Recursos em teste. Os resultados são estimativas com a precisão medida exibida, '
              'nunca substituem a balança nem o médico-veterinário.',
            ),
            SwitchListTile(
              key: const Key('switch_cama'),
              title: const Text('Cama (foto e escore)'),
              subtitle: const Text('Escore de 0 a 4 por foto, com o seu escore manual'),
              value: c.cama,
              onChanged: (v) => salvar(c.copyWith(cama: v)),
            ),
            SwitchListTile(
              key: const Key('switch_peso'),
              title: const Text('Peso por câmera'),
              subtitle: const Text('Exige o marcador de referência impresso; calibrado pelas pesagens'),
              value: c.peso,
              onChanged: (v) => salvar(c.copyWith(peso: v)),
            ),
            SwitchListTile(
              key: const Key('switch_som'),
              title: const Text('Som do galpão'),
              subtitle: const Text('Índice e tendência por galpão; vozes são descartadas'),
              value: c.som,
              onChanged: (v) => salvar(c.copyWith(som: v)),
            ),
          ],
        ),
      ),
    );
  }
}
