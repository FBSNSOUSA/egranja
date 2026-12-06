import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/widgets/escrita_guard.dart';

/// `true` se o usuário pode gravar no [nivel] dentro do lote. Enquanto o
/// papel carrega, esconde os botões (nada de botão que aparece e some); sem
/// conexão, mostra: quem decide é o servidor, e o formulário tem o próprio
/// [EscritaGuard].
bool podeGravarNoLote(WidgetRef ref, String loteId, NivelEscrita nivel) => ref
    .watch(papelNoLoteProvider(loteId))
    .when(data: (p) => papelPodeEscrever(p, nivel), loading: () => false, error: (_, _) => true);
