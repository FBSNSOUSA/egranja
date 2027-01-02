import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/features/ajuda/data/primeiro_uso_store.dart';

/// Um cartão do tour.
typedef CartaoTour = ({IconData icone, String titulo, String texto});

/// O tour de boas-vindas (D143): poucos cartões, uma ideia por cartão.
const List<CartaoTour> kCartoesTour = [
  (
    icone: Icons.touch_app_outlined,
    titulo: 'As 3 ações do dia',
    texto:
        'Na tela de início ficam três botões grandes: Receber ração, Pesagem e Mortalidade. '
        'É só isso que você precisa fazer todo dia.',
  ),
  (
    icone: Icons.house_siding_outlined,
    titulo: 'O lote',
    texto:
        'O lote são as aves que chegaram juntas no galpão. '
        'Toque no cartão do lote para ver a idade, as mortes e o peso.',
  ),
  (
    icone: Icons.cloud_off_outlined,
    titulo: 'Funciona sem internet',
    texto:
        'Pode registrar no galpão mesmo sem sinal. O app guarda no celular '
        'e envia sozinho quando a internet voltar.',
  ),
  (
    icone: Icons.help_outline,
    titulo: 'Precisa de ajuda?',
    texto:
        'Abra o menu ☰ e toque em Ajuda. Lá tem o manual, este tour '
        'e o contato do técnico.',
  ),
];

/// Abre o tour por cima de qualquer tela. Ao terminar ou pular, marca como
/// visto.
Future<void> abrirTour(BuildContext context) {
  return Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const TourScreen()));
}

/// Cartões deslizáveis com "Pular", "Próximo" e "Começar".
class TourScreen extends ConsumerStatefulWidget {
  const TourScreen({super.key});

  @override
  ConsumerState<TourScreen> createState() => _TourScreenState();
}

class _TourScreenState extends ConsumerState<TourScreen> {
  final _paginas = PageController();
  int _atual = 0;

  @override
  void dispose() {
    _paginas.dispose();
    super.dispose();
  }

  bool get _ultimo => _atual == kCartoesTour.length - 1;

  void _fechar() {
    ref.read(primeiroUsoStoreProvider).marcar(MarcaPrimeiroUso.tour);
    Navigator.of(context).pop();
  }

  void _proximo() {
    if (_ultimo) {
      _fechar();
      return;
    }
    _paginas.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      key: const Key('tour'),
      backgroundColor: GranjexCores.papel,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(GranjexEspaco.sm),
                child: TextButton(
                  key: const Key('tour_pular'),
                  style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
                  onPressed: _fechar,
                  child: const Text('Pular'),
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _paginas,
                onPageChanged: (i) => setState(() => _atual = i),
                children: [for (final c in kCartoesTour) _Cartao(cartao: c)],
              ),
            ),
            Semantics(
              label: 'Cartão ${_atual + 1} de ${kCartoesTour.length}',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < kCartoesTour.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _atual ? 24 : 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: i == _atual ? GranjexCores.verdeCampo : GranjexCores.linha,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                GranjexEspaco.lg,
                GranjexEspaco.lg,
                GranjexEspaco.lg,
                GranjexEspaco.lg,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('tour_proximo'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 56),
                    textStyle: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  onPressed: _proximo,
                  child: Text(_ultimo ? 'Começar' : 'Próximo'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cartao extends StatelessWidget {
  const _Cartao({required this.cartao});

  final CartaoTour cartao;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Rola com a fonte grande em celular pequeno (nada cortado).
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.xl),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            children: [
              const SizedBox(height: GranjexEspaco.lg),
              Container(
                width: 112,
                height: 112,
                decoration: const BoxDecoration(color: GranjexCores.verdeBroto, shape: BoxShape.circle),
                child: Icon(cartao.icone, size: 56, color: GranjexCores.verdeCampo),
              ),
              const SizedBox(height: GranjexEspaco.xl),
              Text(
                cartao.titulo,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: GranjexCores.tinta),
              ),
              const SizedBox(height: GranjexEspaco.md),
              Text(
                cartao.texto,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.cinzaTexto, height: 1.4),
              ),
              const SizedBox(height: GranjexEspaco.lg),
            ],
          ),
        ),
      ),
    );
  }
}
