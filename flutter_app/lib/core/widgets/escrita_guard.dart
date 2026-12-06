import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';

/// Tipo de gravação que o formulário faz (espelha `authz.Registro` e `authz.Write`).
enum NivelEscrita {
  /// Registro diário do galpão (pesagem, mortalidade, ração, água): dono, editor e operador.
  registro,

  /// Sanidade, financeiro e finalização: dono e editor.
  escrita,
}

/// `true` se o [papel] na granja pode gravar no [nivel]. Papel desconhecido
/// (carregando ou sem conexão) não bloqueia: quem decide é o servidor.
bool papelPodeEscrever(String? papel, NivelEscrita nivel) {
  switch (papel) {
    case null:
    case '':
    case 'proprietario':
    case 'editor':
      return true;
    case 'operador':
      return nivel == NivelEscrita.registro;
    default: // tecnico, visualizador
      return false;
  }
}

/// Papel do usuário num lote (`permissao` do detalhe do lote). `null` se não deu para saber.
final papelNoLoteProvider = FutureProvider.autoDispose.family<String?, String>((
  ref,
  loteId,
) async {
  ref.scopeToUser();
  try {
    final r = await ref
        .watch(apiClientProvider)
        .apiGet<String?>(
          '/lotes/$loteId',
          fromJson: (json) => json is Map ? json['permissao'] as String? : null,
        );
    return r.data;
  } catch (_) {
    return null;
  }
});

/// Mostra o formulário só para quem pode gravar; os demais veem "somente leitura"
/// em vez de preencher um formulário que o servidor recusaria.
class EscritaGuard extends ConsumerWidget {
  const EscritaGuard({
    super.key,
    required this.loteId,
    required this.nivel,
    required this.child,
  });

  /// Lote do formulário. Vazio: não dá para saber o papel, mostra o formulário.
  final String loteId;
  final NivelEscrita nivel;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (loteId.isEmpty) return child;
    final papel = ref.watch(papelNoLoteProvider(loteId));
    return papel.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => child,
      data: (p) => papelPodeEscrever(p, nivel)
          ? child
          : Scaffold(
              appBar: AppBar(title: const Text('Somente leitura')),
              body: const EmptyState(
                icon: Icons.lock_outline,
                titulo: 'Você só pode consultar este lote',
                descricao:
                    'Seu acesso não permite registrar ou alterar dados aqui. Fale com o proprietário da granja.',
              ),
            ),
    );
  }
}

/// Indica aos botões de gravação dos filhos que a tela está em modo somente
/// leitura (ficam desabilitados em vez de falhar com 403 ao tocar).
class ModoLeitura extends InheritedWidget {
  const ModoLeitura({
    super.key,
    required this.somenteLeitura,
    required super.child,
  });

  final bool somenteLeitura;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ModoLeitura>()
          ?.somenteLeitura ??
      false;

  @override
  bool updateShouldNotify(ModoLeitura old) =>
      old.somenteLeitura != somenteLeitura;
}

/// Envolve [child] em [ModoLeitura] conforme o [papel] e o [nivel] de gravação.
/// Sem [nivel] (ou papel desconhecido) nada muda.
Widget comModoLeitura({
  required String? papel,
  required NivelEscrita? nivel,
  required Widget child,
}) {
  if (nivel == null) return child;
  return ModoLeitura(
    somenteLeitura: !papelPodeEscrever(papel, nivel),
    child: child,
  );
}
