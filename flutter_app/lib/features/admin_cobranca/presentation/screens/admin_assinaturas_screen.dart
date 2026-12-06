import 'dart:async';

import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';

/// Selo da situação calculada da conta.
GxSelo seloSituacao(String situacao) {
  switch (situacao) {
    case 'trial':
      return const GxSelo('Teste', tom: GxTom.info, icone: Icons.hourglass_top_rounded);
    case 'ativa':
      return const GxSelo('Em dia', tom: GxTom.sucesso);
    case 'patrocinada':
      return const GxSelo('Patrocinada', tom: GxTom.sucesso, icone: Icons.handshake_outlined);
    case 'aviso_pagamento':
      return const GxSelo('Pagamento pendente', tom: GxTom.aviso);
    case 'carencia':
      return const GxSelo('Carência', tom: GxTom.aviso, icone: Icons.schedule);
    case 'bloqueada':
      return const GxSelo('Escrita bloqueada', tom: GxTom.erro, icone: Icons.lock_outline);
    case 'cancelada':
      return const GxSelo('Cancelada', tom: GxTom.neutro, icone: Icons.cancel_outlined);
    default:
      return GxSelo(situacao.isEmpty ? '—' : situacao);
  }
}

String rotuloPagador(String t) => t == 'organizacao' ? 'Organização' : (t == 'tecnico' ? 'Técnico' : 'Produtor');

/// Admin: todas as assinaturas, com busca por nome ou e-mail.
class AdminAssinaturasScreen extends ConsumerStatefulWidget {
  const AdminAssinaturasScreen({super.key});

  @override
  ConsumerState<AdminAssinaturasScreen> createState() => _AdminAssinaturasScreenState();
}

class _AdminAssinaturasScreenState extends ConsumerState<AdminAssinaturasScreen> {
  Timer? _debounce;
  late final _busca = TextEditingController(text: ref.read(adminBuscaAssinaturaProvider));

  @override
  void dispose() {
    _debounce?.cancel();
    _busca.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(adminAssinaturasProvider);
    return GxPagina(
      onRefresh: () async => ref.invalidate(adminAssinaturasProvider),
      children: [
        const GxCabecalho(
          titulo: 'Assinaturas',
          descricao: 'Produtores, técnicos e organizações pagantes, com a situação calculada pela cobrança.',
        ),
        TextField(
          key: const Key('admin_busca_assinatura'),
          controller: _busca,
          decoration: const InputDecoration(
            hintText: 'Buscar por nome ou e-mail',
            prefixIcon: Icon(Icons.search),
            filled: true,
            fillColor: Colors.white,
          ),
          onChanged: (v) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 350), () {
              if (mounted) ref.read(adminBuscaAssinaturaProvider.notifier).state = v.trim();
            });
          },
        ),
        async.when(
          loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(adminAssinaturasProvider)),
          data: (l) => GxSecao(
            titulo: 'Resultado',
            subtitulo: plural(l.length, 'assinatura', 'assinaturas'),
            child: l.isEmpty
                ? const GxVazio(icone: Icons.search_off, titulo: 'Nada encontrado', texto: 'Tente outro nome ou e-mail.')
                : Column(children: [
                    for (var i = 0; i < l.length; i++) ...[
                      if (i > 0) const Divider(height: 1, color: GranjexCores.linha),
                      _AssinaturaLinha(a: l[i]),
                    ],
                  ]),
          ),
        ),
      ],
    );
  }
}

class _AssinaturaLinha extends StatelessWidget {
  const _AssinaturaLinha({required this.a});

  final AssinaturaAdmin a;

  @override
  Widget build(BuildContext context) {
    final detalhes = <String>[
      rotuloPagador(a.pagadorTipo),
      if (a.planoNome.isNotEmpty) a.planoNome,
      plural(a.galpoes, 'galpão', 'galpões'),
      if (a.patrocinados > 0) plural(a.patrocinados, 'patrocinado', 'patrocinados'),
      if (a.situacao == 'trial' && a.trialAte != null) 'teste até ${formatarData(a.trialAte)}',
      if (a.faturaVencidaDesde != null) 'vencida desde ${formatarData(a.faturaVencidaDesde)}',
    ];
    final icone = a.pagadorTipo == 'organizacao'
        ? Icons.apartment_outlined
        : (a.pagadorTipo == 'tecnico' ? Icons.engineering_outlined : Icons.agriculture_outlined);
    return Padding(
      key: Key('assinatura_${a.id}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          CircleAvatar(backgroundColor: GranjexCores.verdeBroto, foregroundColor: GranjexCores.verdeMata, child: Icon(icone, size: 20)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(a.pagadorNome, style: const TextStyle(fontWeight: FontWeight.w700, color: GranjexCores.tinta)),
                  seloSituacao(a.situacao),
                ]),
                if (a.pagadorEmail.isNotEmpty)
                  Text(a.pagadorEmail, style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
                Text(detalhes.join(' · '), style: const TextStyle(color: GranjexCores.cinzaTexto, fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatarCentavos(a.valorMensalCentavos),
                  style: const TextStyle(fontWeight: FontWeight.w800, color: GranjexCores.verdeMata)),
              const Text('/mês', style: TextStyle(color: GranjexCores.cinzaTexto, fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }
}
