import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/features/ajuda/domain/manual.dart';

/// O manual embutido no app (lido do asset, sem internet).
final manualProvider = FutureProvider<Manual>((ref) async {
  return Manual.ler(await rootBundle.loadString(kManualAsset));
});

/// Manual de uso: a lista das seções, grandes e fáceis de tocar.
class ManualScreen extends ConsumerWidget {
  const ManualScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manual = ref.watch(manualProvider);
    return Scaffold(
      key: const Key('manual'),
      appBar: AppBar(title: const Text('Manual de uso')),
      body: SafeArea(
        top: false,
        child: manual.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => const Center(
            child: Padding(
              padding: EdgeInsets.all(GranjexEspaco.xl),
              child: Text('Não foi possível abrir o manual. Feche e abra o app de novo.'),
            ),
          ),
          data: (m) => ListView.separated(
            padding: const EdgeInsets.fromLTRB(GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.lg, GranjexEspaco.xl),
            itemCount: m.secoes.length,
            separatorBuilder: (_, _) => const SizedBox(height: GranjexEspaco.sm),
            itemBuilder: (context, i) {
              final s = m.secoes[i];
              return _CartaoSecao(
                key: Key('manual_secao_$i'),
                numero: i + 1,
                secao: s,
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ManualSecaoScreen(secao: s))),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CartaoSecao extends StatelessWidget {
  const _CartaoSecao({super.key, required this.numero, required this.secao, required this.onTap});

  final int numero;
  final SecaoManual secao;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: GranjexCores.branco,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        side: const BorderSide(color: GranjexCores.linha),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.md, vertical: GranjexEspaco.md),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: GranjexCores.verdeBroto,
                  child: Text(
                    '$numero',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: GranjexCores.verdeMata,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: GranjexEspaco.md),
                Expanded(
                  child: Text(secao.titulo, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                const Icon(Icons.chevron_right, color: GranjexCores.cinzaTexto),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Uma seção do manual: subtítulos, passos numerados, itens e dicas.
class ManualSecaoScreen extends StatelessWidget {
  const ManualSecaoScreen({super.key, required this.secao});

  final SecaoManual secao;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(secao.titulo)),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: GranjexEspaco.larguraFormulario),
            child: ListView(
              key: const Key('manual_secao_texto'),
              padding: const EdgeInsets.fromLTRB(
                GranjexEspaco.lg,
                GranjexEspaco.lg,
                GranjexEspaco.lg,
                GranjexEspaco.xxl,
              ),
              children: [
                Text(
                  secao.titulo,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: GranjexEspaco.md),
                for (final b in secao.blocos) BlocoManualView(bloco: b),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Desenha um bloco do manual.
class BlocoManualView extends StatelessWidget {
  const BlocoManualView({super.key, required this.bloco});

  final BlocoManual bloco;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final corpo = theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.tinta, height: 1.4);
    Widget rico(String texto, TextStyle? estilo) => Text.rich(
      TextSpan(
        children: [
          for (final t in trechosComNegrito(texto))
            TextSpan(
              text: t.texto,
              style: t.negrito ? const TextStyle(fontWeight: FontWeight.w700) : null,
            ),
        ],
      ),
      style: estilo,
    );

    switch (bloco.tipo) {
      case TipoBloco.subtitulo:
        return Padding(
          padding: const EdgeInsets.only(top: GranjexEspaco.lg, bottom: GranjexEspaco.sm),
          child: Text(bloco.texto, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        );
      case TipoBloco.passo:
        return Padding(
          padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: GranjexCores.verdeCampo, shape: BoxShape.circle),
                child: FittedBox(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Text(
                      '${bloco.numero}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: GranjexCores.branco,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: GranjexEspaco.md),
              Expanded(child: rico(bloco.texto, corpo)),
            ],
          ),
        );
      case TipoBloco.item:
        return Padding(
          padding: const EdgeInsets.only(bottom: GranjexEspaco.sm, left: GranjexEspaco.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(color: GranjexCores.verdeCampo, shape: BoxShape.circle),
                ),
              ),
              const SizedBox(width: GranjexEspaco.md),
              Expanded(child: rico(bloco.texto, corpo)),
            ],
          ),
        );
      case TipoBloco.dica:
        return Container(
          margin: const EdgeInsets.symmetric(vertical: GranjexEspaco.sm),
          padding: const EdgeInsets.all(GranjexEspaco.md),
          decoration: BoxDecoration(
            color: GranjexCores.ambarClaro,
            borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lightbulb_outline, color: GranjexCores.ambarQueimado),
              const SizedBox(width: GranjexEspaco.sm),
              Expanded(child: rico(bloco.texto, corpo)),
            ],
          ),
        );
      case TipoBloco.paragrafo:
        return Padding(
          padding: const EdgeInsets.only(bottom: GranjexEspaco.md),
          child: rico(bloco.texto, corpo),
        );
    }
  }
}
