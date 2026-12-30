import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/widgets/empty_state.dart';

/// Tipo de gravação que o formulário faz (espelha `authz.Registro` e `authz.Write`).
enum NivelEscrita {
  /// Registro diário do galpão (pesagem, mortalidade, ração, água): dono, editor e operador.
  registro,

  /// Sanidade, financeiro e finalização: dono e editor.
  escrita,

  /// Visita técnica, orientações e visto (D129): técnico vinculado, mesmo com
  /// acesso de leitura, e o dono (`authz.Visita`).
  visita,
}

/// Papel devolvido quando o servidor nega ou esconde o recurso (403/404).
const kPapelSemAcesso = 'sem-acesso';

/// `true` se o [papel] na granja pode gravar no [nivel]. Papel desconhecido
/// (carregando ou sem conexão) não bloqueia: quem decide é o servidor.
bool papelPodeEscrever(String? papel, NivelEscrita nivel) {
  if (nivel == NivelEscrita.visita) {
    return switch (papel) {
      null || '' || 'proprietario' || 'tecnico' || 'tecnico_gestor' => true,
      _ => false,
    };
  }
  switch (papel) {
    case kPapelSemAcesso:
      return false;
    case null:
    case '':
    case 'proprietario':
    case 'editor':
    // Técnico com acesso de gestão (cooperado que ele cadastrou ou a quem o
    // produtor deu gestão): grava registro e escrita (`authz.TecnicoGestao`).
    case 'tecnico_gestor':
      return true;
    case 'operador':
      return nivel == NivelEscrita.registro;
    default: // tecnico, visualizador
      return false;
  }
}

Future<String?> _buscarPapel(Ref ref, String caminho) async {
  try {
    final r = await ref.watch(apiClientProvider).apiGet<String?>(
          caminho,
          fromJson: (json) => json is Map ? json['permissao'] as String? : null,
        );
    return r.data;
  } on ServerException catch (e) {
    return (e.statusCode == 403 || e.statusCode == 404) ? kPapelSemAcesso : null;
  } catch (_) {
    return null; // sem conexao: quem decide e o servidor
  }
}

/// Papel do usuário num lote (`permissao` do detalhe do lote). `null` se não deu para saber.
final papelNoLoteProvider = FutureProvider.autoDispose.family<String?, String>((ref, loteId) async {
  ref.scopeToUser();
  return _buscarPapel(ref, '/lotes/$loteId');
});

/// Papel do usuário numa granja (`permissao` do detalhe da granja).
final papelNaGranjaApiProvider = FutureProvider.autoDispose.family<String?, String>((ref, granjaId) async {
  ref.scopeToUser();
  return _buscarPapel(ref, '/granjas/$granjaId');
});

/// Mostra o formulário só para quem pode gravar; os demais veem "somente leitura"
/// em vez de preencher um formulário que o servidor recusaria.
class EscritaGuard extends ConsumerWidget {
  const EscritaGuard({
    super.key,
    this.loteId = '',
    this.granjaId = '',
    required this.nivel,
    required this.child,
  });

  /// Lote do formulário. Vazio: não dá para saber o papel, mostra o formulário.
  final String loteId;

  /// Granja do formulário (quando não há lote). Vazio: mostra o formulário.
  final String granjaId;
  final NivelEscrita nivel;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (loteId.isEmpty && granjaId.isEmpty) return child;
    final papel = loteId.isNotEmpty ? ref.watch(papelNoLoteProvider(loteId)) : ref.watch(papelNaGranjaApiProvider(granjaId));
    return papel.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (_, _) => child,
      data: (p) {
        if (papelPodeEscrever(p, nivel)) return child;
        final semAcesso = p == kPapelSemAcesso;
        // Dentro do shell (que já tem a barra com o título): só um selo, sem segunda barra.
        return _TelaBloqueada(
          selo: semAcesso ? 'Sem acesso' : 'Somente leitura',
          child: EmptyState(
            icon: Icons.lock_outline,
            titulo: semAcesso ? 'Você não tem acesso a este cadastro' : 'Seu acesso é só de consulta',
            descricao: semAcesso
                ? 'Este lote ou granja não está na sua conta. Fale com o proprietário da granja.'
                : 'Seu acesso não permite registrar ou alterar dados aqui. Fale com o proprietário da granja.',
          ),
        );
      },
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

/// `true` quando todas as granjas do usuário o têm só como operador: ele registra
/// o dia a dia, mas o servidor nega financeiro, relatórios e IA (`authz.ReadGestao`).
bool soOperador(Iterable<String?> papeis) {
  final lista = papeis.toList();
  return lista.isNotEmpty && lista.every((p) => p == 'operador');
}

/// Papéis do usuário em cada granja (`permissao` de `GET /granjas`).
final papeisNasGranjasProvider = FutureProvider.autoDispose<List<String?>>((ref) async {
  ref.scopeToUser();
  try {
    final r = await ref.watch(apiClientProvider).apiGet<List<String?>>(
          '/granjas',
          fromJson: (json) => json is List ? [for (final g in json) g is Map ? g['permissao'] as String? : null] : <String?>[],
        );
    return r.data;
  } catch (_) {
    return const <String?>[]; // sem conexão: quem decide é o servidor
  }
});

/// Tela de gestão (financeiro, relatórios, IA): o operador vê "sem acesso" em
/// vez de uma tela que o servidor recusaria.
class GestaoGuard extends ConsumerWidget {
  const GestaoGuard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(papeisNasGranjasProvider).when(
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, _) => child,
          data: (papeis) {
            if (!soOperador(papeis)) return child;
            return const _TelaBloqueada(
              selo: 'Sem acesso',
              child: EmptyState(
                icon: Icons.lock_outline,
                titulo: 'Você não tem acesso a esta área',
                descricao: 'Financeiro, relatórios e IA são da gestão da granja. Fale com o proprietário.',
              ),
            );
          },
        );
  }
}

/// Corpo de tela bloqueada: selo discreto no topo e o aviso no centro.
class _TelaBloqueada extends StatelessWidget {
  const _TelaBloqueada({required this.selo, required this.child});

  final String selo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.lock_outline, size: 16, color: cs.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(selo, style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
