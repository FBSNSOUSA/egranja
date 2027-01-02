import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

/// Largura abaixo da qual a tela é de celular.
const kLarguraCelular = 760.0;

/// Visão simples do lote: produtor (e colaborador) no celular. Mostra as três
/// ações do dia e poucos números; o resto fica recolhido, a um toque. O
/// técnico e qualquer pessoa no computador continuam com a visão completa.
bool visaoSimplesDoLote(WidgetRef ref, BuildContext context) {
  final tipo = ref.watch(authNotifierProvider.select((s) => s.user?.tipo));
  return tipo != 'tecnico' && MediaQuery.sizeOf(context).width < kLarguraCelular;
}
