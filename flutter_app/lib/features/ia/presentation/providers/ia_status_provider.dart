import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';

/// Situação da IA para o lote: disponibilidade, provedores externos (aviso
/// LGPD), cota diária e a ressalva exibida junto das respostas.
class IAStatus {
  final bool disponivel;
  final List<String> provedoresExternos;
  final int limiteDiario;
  final int usadasHoje;
  final String ressalva;

  /// A próxima consulta iria a um provedor externo sem o consentimento do
  /// usuário (LGPD): o app pergunta antes de enviar.
  final bool consentimentoNecessario;

  const IAStatus({
    this.disponivel = false,
    this.provedoresExternos = const [],
    this.limiteDiario = 0,
    this.usadasHoje = 0,
    this.ressalva = '',
    this.consentimentoNecessario = false,
  });

  factory IAStatus.fromJson(Map<String, dynamic> j) => IAStatus(
        disponivel: j['disponivel'] as bool? ?? false,
        provedoresExternos: (j['provedores_externos'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
        limiteDiario: (j['limite_diario'] as num?)?.toInt() ?? 0,
        usadasHoje: (j['usadas_hoje'] as num?)?.toInt() ?? 0,
        ressalva: j['ressalva'] as String? ?? '',
        consentimentoNecessario: j['consentimento_necessario'] as bool? ?? false,
      );

  /// Texto do aviso de privacidade (vazio quando só há provedores internos).
  String get avisoLGPD => provedoresExternos.isEmpty
      ? ''
      : 'Suas perguntas e os indicadores do lote (sem nomes nem localização) são processados por: ${provedoresExternos.join(', ')}.';

  String get cota => limiteDiario <= 0
      ? ''
      : 'Consultas hoje: $usadasHoje de $limiteDiario';
}

final iaStatusProvider =
    FutureProvider.autoDispose.family<IAStatus, String>((ref, loteId) async {
  ref.scopeToUser();
  final r = await ref.watch(apiClientProvider).apiGet<IAStatus>(
        '/lotes/$loteId/ia/status',
        fromJson: (j) => IAStatus.fromJson(j as Map<String, dynamic>),
      );
  return r.data;
});

/// Faixa com o aviso LGPD, a cota e a indisponibilidade da IA.
class IAAvisoBanner extends ConsumerWidget {
  final String loteId;

  const IAAvisoBanner({super.key, required this.loteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (loteId.isEmpty) return const SizedBox.shrink();
    final st = ref.watch(iaStatusProvider(loteId)).valueOrNull;
    if (st == null) return const SizedBox.shrink();
    final linhas = <String>[
      if (!st.disponivel) 'O assistente de IA ainda não está disponível na sua conta.',
      if (st.avisoLGPD.isNotEmpty) st.avisoLGPD,
      if (st.cota.isNotEmpty) st.cota,
    ];
    if (linhas.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: 'Aviso sobre o processamento por IA',
      child: Container(
        key: const Key('ia_aviso_lgpd'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        color: st.disponivel ? cs.secondaryContainer : cs.errorContainer,
        child: Text(
          linhas.join('\n'),
          style: TextStyle(color: st.disponivel ? cs.onSecondaryContainer : cs.onErrorContainer, fontSize: 13),
        ),
      ),
    );
  }
}
