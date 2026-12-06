import 'dart:async';

import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/app_theme.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/network/cobranca_avisos.dart';

import '../../domain/conta_models.dart';
import '../providers/conta_providers.dart';
import 'cobranca_ui.dart';

/// Escuta os bloqueios de cobrança (402) de qualquer tela e mostra um aviso
/// amigável com o atalho "Ver meu plano".
class CobrancaListener extends ConsumerStatefulWidget {
  const CobrancaListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CobrancaListener> createState() => _CobrancaListenerState();
}

class _CobrancaListenerState extends ConsumerState<CobrancaListener> {
  StreamSubscription<ServerException>? _sub;
  DateTime? _ultimo;
  bool _dialogoAberto = false;

  @override
  void initState() {
    super.initState();
    _sub = CobrancaAvisos.stream.listen(_mostrar);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _mostrar(ServerException e) {
    if (!mounted) return;
    ref.invalidate(estadoContaBannerProvider);
    if (e.code == 'LIMITE_GALPOES') {
      if (_dialogoAberto) return;
      _dialogoAberto = true;
      mostrarLimiteGalpoes(context, e).whenComplete(() => _dialogoAberto = false);
      return;
    }
    // Escrita bloqueada: um aviso por minuto (o sync pode repetir o 402).
    final agora = DateTime.now();
    if (_ultimo != null && agora.difference(_ultimo!) < const Duration(minutes: 1)) return;
    _ultimo = agora;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        backgroundColor: GranjexCores.ambarQueimado,
        behavior: SnackBarBehavior.floating,
        content: const Text(
          'Novos registros estão bloqueados pela assinatura. Seus dados continuam disponíveis para consulta e exportação.',
        ),
        action: SnackBarAction(
          label: 'Ver meu plano',
          textColor: Colors.white,
          onPressed: () => GoRouter.maybeOf(context)?.go('/conta/plano'),
        ),
      ));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Diálogo de limite de galpões, com o plano sugerido.
Future<void> mostrarLimiteGalpoes(BuildContext context, ServerException e) {
  final sugerido = Plano.tryParse(e.details['plano_sugerido']);
  final limite = e.details['limite'];
  final emUso = e.details['em_uso'];
  final atual = e.details['plano_atual'];
  return showDialog<void>(
    context: context,
    builder: (ctx) => TemaCompacto(child: AlertDialog(
      icon: const Icon(Icons.warehouse_outlined, color: GranjexCores.ambarQueimado, size: 36),
      title: const Text('Limite de galpões do plano'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              limite != null
                  ? 'Seu plano${atual is String && atual.isNotEmpty ? ' $atual' : ''} permite $limite galpões e você já tem ${emUso ?? limite}.'
                  : e.message,
            ),
            if (sugerido != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: GranjexCores.verdeBroto, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(sugerido.nome,
                              style: const TextStyle(fontWeight: FontWeight.w700, color: GranjexCores.verdeMata)),
                          Text(faixaGalpoes(sugerido.maxGalpoes), style: const TextStyle(color: GranjexCores.verdeMata)),
                        ],
                      ),
                    ),
                    Text('${formatarCentavos(sugerido.precoCentavos)}/mês',
                        style: const TextStyle(fontWeight: FontWeight.w800, color: GranjexCores.verdeMata)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Agora não')),
        FilledButton(
          key: const Key('limite_ver_planos'),
          onPressed: () {
            Navigator.of(ctx).pop();
            GoRouter.maybeOf(context)?.go('/conta/plano');
          },
          child: const Text('Ver planos'),
        ),
      ],
    )),
  );
}

/// Banner discreto no topo das telas do produtor: trial acabando, pagamento
/// pendente, carência ou escrita bloqueada.
class PlanoBanner extends ConsumerWidget {
  const PlanoBanner({super.key, this.esconder = false});

  /// Esconde (ex.: na própria tela do plano).
  final bool esconder;

  /// Decide se/como mostrar. Público para teste.
  static ({GxTom tom, String texto})? conteudo(EstadoConta e, {DateTime? hoje}) {
    if (!e.escritaLiberada || e.situacao == 'bloqueada') {
      return (
        tom: GxTom.erro,
        texto: 'Novos registros bloqueados pela assinatura. Seus dados continuam disponíveis para consulta e exportação.',
      );
    }
    switch (e.situacao) {
      case 'aviso_pagamento':
        return (tom: GxTom.aviso, texto: e.aviso ?? 'Há uma fatura em aberto. Pague para evitar o bloqueio de novos registros.');
      case 'carencia':
        return (
          tom: GxTom.aviso,
          texto: e.aviso ??
              'O patrocínio do seu plano terminou. Assine até ${formatarData(e.assinatura?.carenciaAte)} para continuar registrando.',
        );
      case 'trial':
        final dias = e.diasTrialRestantes(hoje ?? DateTime.now());
        if (dias != null && dias <= 3) {
          return (
            tom: GxTom.aviso,
            texto: dias <= 0
                ? 'Seu teste grátis termina hoje. Assine para continuar registrando.'
                : 'Seu teste grátis termina em ${dias == 1 ? '1 dia' : '$dias dias'}.',
          );
        }
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (esconder) return const SizedBox.shrink();
    final estado = ref.watch(estadoContaBannerProvider).valueOrNull;
    if (estado == null) return const SizedBox.shrink();
    final c = conteudo(estado);
    if (c == null) return const SizedBox.shrink();
    final est = estiloTom(c.tom);
    return Material(
      key: const Key('plano_banner'),
      color: est.fundo,
      child: InkWell(
        onTap: () => GoRouter.maybeOf(context)?.go('/conta/plano'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(est.icone, color: est.texto, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(c.texto, style: TextStyle(color: est.texto, fontSize: 14, height: 1.3))),
              const SizedBox(width: 8),
              Text('Ver meu plano', style: TextStyle(color: est.texto, fontWeight: FontWeight.w700)),
              Icon(Icons.chevron_right, color: est.texto),
            ],
          ),
        ),
      ),
    );
  }
}
