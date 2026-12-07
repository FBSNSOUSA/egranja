import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/router/route_names.dart';

import '../../domain/ia_campo_models.dart';
import '../providers/ia_campo_providers.dart';
import '../widgets/ia_campo_widgets.dart';

/// IA de campo (Beta) do lote: cards de cama, peso e som com o último
/// resultado, o selo Beta e a precisão medida. [D51]
class IACampoScreen extends ConsumerWidget {
  final String loteId;

  const IACampoScreen({super.key, required this.loteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumo = ref.watch(iaCampoResumoProvider(loteId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('IA de campo (Beta)'),
        actions: [
          IconButton(
            key: const Key('btn_rotulagem'),
            tooltip: 'Rotular capturas (técnico e veterinário)',
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () => context.pushNamed(RouteNames.iaCampoRotulagem, pathParameters: {'loteId': loteId}),
          ),
        ],
      ),
      body: resumo.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Não foi possível carregar a IA de campo.\n${mensagemDoErro(e)}', textAlign: TextAlign.center),
          ),
        ),
        data: (r) => RefreshIndicator(
          onRefresh: () => ref.refresh(iaCampoResumoProvider(loteId).future),
          child: _Conteudo(loteId: loteId, r: r),
        ),
      ),
    );
  }
}

class _Conteudo extends ConsumerWidget {
  final String loteId;
  final ResumoIACampo r;

  const _Conteudo({required this.loteId, required this.r});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    if (!r.config.algum) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: const [
          Icon(Icons.toggle_off_outlined, size: 56),
          SizedBox(height: 12),
          Text(
            'A IA de campo está desligada nesta granja.',
            key: Key('ia_campo_desligada'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 8),
          Text('O proprietário pode ligar cama, peso e som em Granja > IA de campo (Beta).', textAlign: TextAlign.center),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!r.inferenciaDisponivel)
          Card(
            key: const Key('banner_inferencia'),
            color: cs.errorContainer,
            child: ListTile(
              leading: Icon(Icons.cloud_off, color: cs.onErrorContainer),
              title: Text(r.mensagemInferencia, style: TextStyle(color: cs.onErrorContainer)),
            ),
          ),
        if (r.pendentes > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('${r.pendentes} ${r.pendentes == 1 ? 'captura' : 'capturas'} na fila de análise.', key: const Key('ia_campo_pendentes')),
          ),
        for (final tipo in TipoCaptura.todos)
          if (r.config.habilitado(tipo)) _CardRecurso(loteId: loteId, tipo: tipo, r: r),
        if (r.alertas.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Alertas (Beta)', style: Theme.of(context).textTheme.titleMedium),
          for (final a in r.alertas) _CardAlerta(loteId: loteId, a: a),
        ],
        const SizedBox(height: 16),
        const Text(
          'Estimativas por IA não substituem a balança nem o médico-veterinário. '
          'Sinais de risco não são diagnóstico: observe as aves e acione seu técnico.',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

class _CardRecurso extends StatelessWidget {
  final String loteId;
  final String tipo;
  final ResumoIACampo r;

  const _CardRecurso({required this.loteId, required this.tipo, required this.r});

  IconData get _icone => switch (tipo) {
        TipoCaptura.cama => Icons.grass,
        TipoCaptura.peso => Icons.monitor_weight_outlined,
        _ => Icons.graphic_eq,
      };

  @override
  Widget build(BuildContext context) {
    final ultimo = r.ultimo(tipo);
    final t = r.tendenciaSom;
    return Card(
      key: Key('card_ia_$tipo'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(_icone),
              const SizedBox(width: 8),
              Expanded(child: Text(TipoCaptura.rotulo(tipo), style: Theme.of(context).textTheme.titleMedium)),
              const SeloBeta(),
            ]),
            const SizedBox(height: 8),
            Text(ultimo == null ? 'Nenhuma leitura ainda.' : valorResultado(ultimo),
                key: Key('valor_ia_$tipo'), style: Theme.of(context).textTheme.headlineSmall),
            if (tipo == TipoCaptura.som && t.pontos.isNotEmpty)
              Text(
                t.atencao ? 'Atenção: ${t.motivo ?? 'acima da linha de base do galpão'}' : 'Dentro da linha de base do galpão',
                key: const Key('tendencia_som'),
              ),
            const SizedBox(height: 4),
            Text(precisaoTexto(tipo, r.desempenho), key: Key('precisao_$tipo'), style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                key: Key('btn_capturar_$tipo'),
                icon: Icon(tipo == TipoCaptura.som ? Icons.mic : Icons.photo_camera),
                label: Text(switch (tipo) {
                  TipoCaptura.cama => 'Fotografar a cama',
                  TipoCaptura.peso => 'Fotografar as aves (peso)',
                  _ => 'Gravar o som do galpão',
                }),
                onPressed: () => context.pushNamed(
                  tipo == TipoCaptura.som ? RouteNames.iaCampoAudio : RouteNames.iaCampoFoto,
                  pathParameters: {'loteId': loteId},
                  queryParameters: {'tipo': tipo},
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardAlerta extends ConsumerWidget {
  final String loteId;
  final AlertaIA a;

  const _CardAlerta({required this.loteId, required this.a});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> feedback(String estado) async {
      await ref.read(iaCampoApiProvider).feedbackAlerta(loteId, a.id, estado);
      ref.invalidate(iaCampoResumoProvider(loteId));
    }

    return Card(
      key: Key('alerta_ia_${a.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a.mensagem),
          if (a.estado == 'aberto')
            Wrap(spacing: 8, children: [
              TextButton(key: Key('btn_reconhecer_${a.id}'), onPressed: () => feedback('reconhecido'), child: const Text('Reconhecer')),
              TextButton(
                  key: Key('btn_falso_${a.id}'), onPressed: () => feedback('falso_positivo'), child: const Text('Foi alarme falso')),
            ])
          else
            Text(a.estado == 'falso_positivo' ? 'Marcado como alarme falso' : 'Reconhecido',
                style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }
}
