import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/features/lote_detail/domain/assistencia_tecnica.dart';
import '../providers/assistencia_provider.dart';
import 'ficha_widgets.dart';
import 'registro_form_layout.dart';

/// Cards da página 4 da ficha do lote (Onda C1) na aba "Ficha": a matriz de
/// visitas do técnico (só leitura), as orientações técnicas com "Ciente" e o
/// fechamento (estado da ficha, ciências e comprovante).

String _hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String _ddmm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Cores do resultado (sempre com o texto: nunca só a cor).
({Color cor, Color fundo}) corResultado(ResultadoAvaliacao r) => switch (r) {
      ResultadoAvaliacao.ok => (cor: GranjexCores.verdeCampo, fundo: GranjexCores.verdeBroto),
      ResultadoAvaliacao.atencao => (cor: GranjexCores.ambarQueimado, fundo: GranjexCores.ambarClaro),
      ResultadoAvaliacao.naoConforme => (cor: GranjexCores.erro, fundo: GranjexCores.erroFundo),
      ResultadoAvaliacao.na => (cor: GranjexCores.cinzaTexto, fundo: AppColors.gray100),
    };

// ── Matriz de visitas (D126, D127) ───────────────────────────────────────

/// "Avaliação técnica": colunas = visitas, linhas = itens da ficha, como no
/// papel. Lida dos registros do aparelho (funciona sem sinal).
class MatrizVisitasCard extends ConsumerWidget {
  const MatrizVisitasCard({super.key, required this.loteId, required this.podeRegistrar, this.loteAtivo = true});

  final String loteId;

  /// Técnico (ou dono) pode registrar visita (D129).
  final bool podeRegistrar;
  final bool loteAtivo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visitas = ref.watch(visitasTecnicasProvider(loteId)).valueOrNull ?? const <VisitaTecnica>[];
    final theme = Theme.of(context);
    final estilo = theme.textTheme.bodySmall;
    final negrito = estilo?.copyWith(fontWeight: FontWeight.w700);

    Widget celula(Widget filho, {Color? fundo, double w = 84, double h = 44}) => Container(
          width: w,
          height: h,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: fundo, border: Border.all(color: AppColors.divider, width: 0.5)),
          child: filho,
        );
    Widget rotulo(String t, {TextStyle? s}) => Container(
          width: 210,
          height: 44,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: AppColors.gray50, border: Border.all(color: AppColors.divider, width: 0.5)),
          child: Text(t, style: s ?? estilo, maxLines: 2, overflow: TextOverflow.ellipsis),
        );

    Widget celulaItem(VisitaTecnica v, String codigo) {
      final a = v.avaliacoes[codigo];
      if (a == null) return celula(Text('—', style: estilo));
      final c = corResultado(a.resultado);
      final filho = Row(mainAxisSize: MainAxisSize.min, children: [
        Text(a.resultado.curto, style: estilo?.copyWith(color: c.cor, fontWeight: FontWeight.w700)),
        if ((a.observacao ?? '').isNotEmpty) Icon(Icons.notes, size: 12, color: c.cor),
        if (a.midiaIds.isNotEmpty) Icon(Icons.photo_camera_outlined, size: 12, color: c.cor),
      ]);
      return celula(
        (a.observacao ?? '').isEmpty ? filho : Tooltip(message: a.observacao!, child: filho),
        fundo: c.fundo,
      );
    }

    return FichaCard(
      key: const Key('card_matriz_visitas'),
      titulo: 'Avaliação técnica (visitas)',
      icone: Icons.fact_check_outlined,
      acao: podeRegistrar && loteAtivo
          ? TextButton.icon(
              key: const Key('ficha_registrar_visita'),
              onPressed: () => context.pushNamed(RouteNames.visitaTecnica, pathParameters: {'loteId': loteId}),
              icon: const Icon(Icons.add),
              label: const Text('Registrar visita'),
            )
          : null,
      children: [
        if (visitas.isEmpty)
          Text('Nenhuma visita do técnico registrada neste lote.', key: const Key('matriz_vazia'), style: estilo)
        else ...[
          Text('OK, Atenção, NC (não conforme) e N.A. (não se aplica). Os ícones indicam observação e foto; toque e segure para ler a observação.',
              style: estilo),
          const SizedBox(height: GranjexEspaco.sm),
          SingleChildScrollView(
            key: const Key('matriz_visitas'),
            scrollDirection: Axis.horizontal,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                rotulo('Data da visita', s: negrito),
                for (final v in visitas)
                  celula(Text(_ddmm(v.realizadaEm), style: negrito), fundo: AppColors.gray100),
              ]),
              Row(children: [
                rotulo('Hora da visita', s: negrito),
                for (final v in visitas) celula(Text(_hhmm(v.realizadaEm), style: estilo)),
              ]),
              Row(children: [
                rotulo('Idade', s: negrito),
                for (final v in visitas) celula(Text(v.idadeDias == null ? '—' : '${v.idadeDias} d', style: estilo)),
              ]),
              for (final it in kItensAvaliacao)
                Row(children: [
                  rotulo(it.rotulo),
                  for (final v in visitas) celulaItem(v, it.codigo),
                ]),
              Row(children: [
                rotulo('Vistos do técnico', s: negrito),
                for (final v in visitas)
                  celula(
                    v.temVisto
                        ? Tooltip(
                            message: 'Visto em ${_ddmm(v.vistoEm!)} às ${_hhmm(v.vistoEm!)}'
                                '${v.tecnicoNome == null ? '' : ' por ${v.tecnicoNome}'}',
                            child: const Icon(Icons.verified_outlined, size: 18, color: GranjexCores.verdeCampo),
                          )
                        : podeRegistrar && loteAtivo && v.avaliacoes.length == kItensAvaliacao.length
                            ? TextButton(
                                key: Key('matriz_dar_visto_${v.id}'),
                                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(84, 36)),
                                onPressed: () => ref.read(assistenciaRepoProvider).darVisto(v),
                                child: const Text('Dar visto'),
                              )
                            : Text(v.pendente ? 'Enviando' : 'Sem visto', style: estilo),
                  ),
              ]),
              Row(children: [
                rotulo('Retirada de ração', s: negrito),
                for (final v in visitas)
                  celula(Text(
                    v.retiradaRacaoEm == null ? '—' : '${_ddmm(v.retiradaRacaoEm!)} ${_hhmm(v.retiradaRacaoEm!)}',
                    style: estilo,
                  )),
              ]),
            ]),
          ),
          for (final v in visitas)
            if ((v.observacoes ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: GranjexEspaco.sm),
                child: Text('${_ddmm(v.realizadaEm)}: ${v.observacoes}', style: estilo),
              ),
        ],
      ],
    );
  }
}

// ── Orientações técnicas (D130) ──────────────────────────────────────────

/// Orientações por data, com a tarefa gerada e a ciência do produtor.
class OrientacoesCard extends ConsumerWidget {
  const OrientacoesCard({
    super.key,
    required this.loteId,
    required this.podeOrientar,
    required this.podeDarCiencia,
    this.loteAtivo = true,
  });

  final String loteId;

  /// Técnico (ou dono): escreve orientações.
  final bool podeOrientar;

  /// Produtor (dono ou editor): confirma a ciência.
  final bool podeDarCiencia;
  final bool loteAtivo;

  Future<void> _nova(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<NovaOrientacao>(context: context, builder: (_) => const NovaOrientacaoDialog());
    if (r == null) return;
    try {
      await ref.read(assistenciaRepoProvider).salvarOrientacao(
            loteId: loteId,
            data: dataIso(DateTime.now()),
            texto: r.texto,
            gerarTarefa: r.gerarTarefa,
            prazoTarefa: r.prazo == null ? null : dataIso(r.prazo!),
          );
      if (context.mounted) mostrarSucessoRegistro(context, 'Orientação salva no aparelho. O envio ao servidor é automático.');
    } catch (_) {
      if (context.mounted) mostrarErroRegistro(context, 'Não foi possível salvar a orientação.');
    }
  }

  Future<void> _ciente(BuildContext context, WidgetRef ref, OrientacaoTecnica o) async {
    try {
      await ref.read(assistenciaRepoProvider).darCiencia(o);
      if (context.mounted) mostrarSucessoRegistro(context, 'Ciência registrada no aparelho. O envio ao servidor é automático.');
    } catch (_) {
      if (context.mounted) mostrarErroRegistro(context, 'Não foi possível registrar a ciência.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(orientacoesProvider(loteId)).valueOrNull ?? const <OrientacaoTecnica>[];
    final theme = Theme.of(context);
    final grupos = orientacoesPorData(lista);
    final semCiencia = lista.where((o) => !o.ciente).length;
    return FichaCard(
      key: const Key('card_orientacoes'),
      titulo: 'Orientações técnicas',
      icone: Icons.campaign_outlined,
      acao: podeOrientar && loteAtivo
          ? TextButton.icon(
              key: const Key('orientacao_nova'),
              onPressed: () => _nova(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Orientação'),
            )
          : null,
      children: [
        if (lista.isEmpty)
          Text('Nenhuma orientação do técnico neste lote.', style: theme.textTheme.bodySmall)
        else if (podeDarCiencia && semCiencia > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
            child: AvisoRegistro(
              estado: GranjexEstado.atencao,
              texto: semCiencia == 1
                  ? '1 orientação aguarda a sua ciência.'
                  : '$semCiencia orientações aguardam a sua ciência.',
            ),
          ),
        for (final g in grupos) ...[
          Padding(
            padding: const EdgeInsets.only(top: GranjexEspaco.sm),
            child: Text(dataIsoParaBr(g.key), style: theme.textTheme.titleSmall),
          ),
          for (final o in g.value)
            ListTile(
              key: Key('orientacao_${o.id}'),
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              leading: const Icon(Icons.arrow_right_alt),
              title: Text(o.texto, style: theme.textTheme.bodyMedium),
              subtitle: Wrap(spacing: GranjexEspaco.sm, children: [
                if (o.tarefaId != null || o.prazoTarefa != null)
                  Text('Tarefa para o produtor${o.prazoTarefa == null ? '' : ' até ${dataIsoParaBr(o.prazoTarefa)}'}',
                      style: theme.textTheme.bodySmall?.copyWith(color: GranjexCores.info)),
                if (o.ciente)
                  Text('Ciente em ${_ddmm(o.cienteEm!)}',
                      style: theme.textTheme.bodySmall?.copyWith(color: GranjexCores.verdeCampo)),
                if (o.pendente) Text('Aguardando envio', style: theme.textTheme.bodySmall),
              ]),
              trailing: podeDarCiencia && !o.ciente
                  ? OutlinedButton(
                      key: Key('orientacao_ciente_${o.id}'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
                      onPressed: () => _ciente(context, ref, o),
                      child: const Text('Ciente'),
                    )
                  : null,
            ),
        ],
      ],
    );
  }
}

/// Resultado do diálogo de nova orientação.
typedef NovaOrientacao = ({String texto, bool gerarTarefa, DateTime? prazo});

/// Diálogo da orientação: texto, "Gerar tarefa para o produtor" e prazo.
class NovaOrientacaoDialog extends StatefulWidget {
  const NovaOrientacaoDialog({super.key});

  @override
  State<NovaOrientacaoDialog> createState() => _NovaOrientacaoDialogState();
}

class _NovaOrientacaoDialogState extends State<NovaOrientacaoDialog> {
  final _texto = TextEditingController();
  bool _tarefa = false;
  DateTime? _prazo;
  String? _erro;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Orientação técnica'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          key: const Key('orientacao_texto'),
          controller: _texto,
          minLines: 2,
          maxLines: 5,
          maxLength: 4000,
          decoration: InputDecoration(hintText: 'Ex.: manter o papel até os 14 dias', errorText: _erro),
        ),
        CheckboxListTile(
          key: const Key('orientacao_gerar_tarefa'),
          contentPadding: EdgeInsets.zero,
          value: _tarefa,
          onChanged: (v) => setState(() => _tarefa = v ?? false),
          title: const Text('Gerar tarefa para o produtor'),
        ),
        if (_tarefa)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _prazo ?? DateTime.now().add(const Duration(days: 1)),
                firstDate: DateTime.now().subtract(const Duration(days: 1)),
                lastDate: DateTime.now().add(const Duration(days: 90)),
                helpText: 'Prazo da tarefa',
              );
              if (d != null) setState(() => _prazo = d);
            },
            icon: const Icon(Icons.event),
            label: Text(_prazo == null ? 'Prazo (opcional)' : 'Prazo: ${dataBr(_prazo!)}'),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('orientacao_salvar'),
          onPressed: () {
            final t = _texto.text.trim();
            if (t.isEmpty) {
              setState(() => _erro = 'Escreva a orientação.');
              return;
            }
            Navigator.pop<NovaOrientacao>(context, (texto: t, gerarTarefa: _tarefa, prazo: _tarefa ? _prazo : null));
          },
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}

// ── Fechamento: estado da ficha e ciências (D132, D133) ──────────────────

/// Fechamento da ficha: estado (rascunho → pronta → entregue), ciência do
/// técnico, do parceiro e do veterinário e a foto do papel assinado.
class FechamentoFichaCard extends ConsumerStatefulWidget {
  const FechamentoFichaCard({super.key, required this.loteId, required this.papel});

  final String loteId;

  /// Papel do usuário no lote (`proprietario`, `editor`, `tecnico`...).
  final String? papel;

  @override
  ConsumerState<FechamentoFichaCard> createState() => _FechamentoFichaCardState();
}

class _FechamentoFichaCardState extends ConsumerState<FechamentoFichaCard> {
  bool _ocupado = false;

  bool get _produtor => widget.papel == 'proprietario' || widget.papel == 'editor';
  bool get _tecnico => widget.papel == 'tecnico' || widget.papel == 'tecnico_gestor';
  bool get _participa => _produtor || _tecnico;

  Future<void> _executar(Future<void> Function() f, String ok) async {
    setState(() => _ocupado = true);
    try {
      await f();
      ref.invalidate(dossieProvider(widget.loteId));
      if (mounted) mostrarSucessoRegistro(context, ok);
    } catch (_) {
      if (mounted) mostrarErroRegistro(context, 'Não foi possível concluir. O fechamento precisa de conexão.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _cienciaVeterinario() async {
    final r = await showDialog<({String nome, String crmv})>(context: context, builder: (_) => const _VeterinarioDialog());
    if (r == null) return;
    final n = r.nome, c = r.crmv;
    if (n.isEmpty || c.isEmpty) {
      if (mounted) mostrarErroRegistro(context, 'Informe o nome e o CRMV do médico veterinário.');
      return;
    }
    await _executar(() => ref.read(dossieApiProvider).ciencia(widget.loteId, 'veterinario', nome: n, crmv: c),
        'Ciência do veterinário registrada.');
  }

  Future<void> _comprovante() async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
    if (x == null || !mounted) return;
    await _executar(() async {
      final m = await ref
          .read(mediaUploadHelperProvider)
          .enviarXFile(x, loteId: widget.loteId, contexto: MidiaContexto.fechamento);
      await ref.read(dossieApiProvider).atualizar(widget.loteId, comprovanteMidiaId: m.id);
    }, 'Foto do papel assinado guardada.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const titulo = 'Fechamento da ficha';
    const icone = Icons.assignment_turned_in_outlined;
    return ref.watch(dossieProvider(widget.loteId)).when(
          loading: () => const FichaCard(titulo: titulo, icone: icone, children: [LinearProgressIndicator()]),
          error: (_, _) => FichaCard(titulo: titulo, icone: icone, children: [
            Row(children: [
              Expanded(
                  child: Text('O fechamento vem do servidor. Sem conexão agora.', style: theme.textTheme.bodySmall)),
              TextButton(
                  onPressed: () => ref.invalidate(dossieProvider(widget.loteId)), child: const Text('Tentar de novo')),
            ]),
          ]),
          data: (d) {
            final api = ref.read(dossieApiProvider);
            Widget linhaCiencia(String papel, {VoidCallback? acao}) {
              final c = d.ciencia(papel);
              return ListTile(
                key: Key('ciencia_$papel'),
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                leading: Icon(
                  c == null ? Icons.radio_button_unchecked : (c.vigente ? Icons.check_circle : Icons.error_outline),
                  color: c == null ? AppColors.warning : (c.vigente ? AppColors.success : AppColors.warning),
                ),
                title: Text(rotuloPapelCiencia(papel)),
                subtitle: Text(c == null
                    ? 'Pendente'
                    : '${c.nome}${c.crmv == null ? '' : ' (CRMV ${c.crmv})'} · ${_ddmm(c.cienteEm)} às ${_hhmm(c.cienteEm)}'
                        '${c.vigente ? '' : ' · a ficha mudou depois'}'),
                trailing: acao == null
                    ? null
                    : OutlinedButton(
                        key: Key('ciencia_dar_$papel'),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
                        onPressed: _ocupado ? null : acao,
                        child: Text(c == null ? 'Dar ciência' : 'Renovar'),
                      ),
              );
            }

            return FichaCard(
              key: const Key('card_fechamento_ficha'),
              titulo: titulo,
              icone: icone,
              children: [
                Row(children: [
                  Chip(
                    key: const Key('ficha_estado'),
                    avatar: Icon(
                        d.estado == 'entregue'
                            ? Icons.local_shipping_outlined
                            : (d.estado == 'pronto' ? Icons.task_alt : Icons.edit_note),
                        size: 18),
                    label: Text(rotuloEstadoFicha(d.estado)),
                  ),
                  const SizedBox(width: GranjexEspaco.sm),
                  Expanded(
                    child: Text(
                      d.dataFechamento == null ? 'Lote em andamento' : 'Fechamento: ${dataIsoParaBr(d.dataFechamento)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ]),
                if (d.documentoAlterado)
                  const Padding(
                    padding: EdgeInsets.only(top: GranjexEspaco.sm),
                    child: AvisoRegistro(
                      estado: GranjexEstado.atencao,
                      texto: 'A ficha mudou depois de marcada como pronta. Confira e renove as ciências.',
                    ),
                  ),
                const SizedBox(height: GranjexEspaco.sm),
                linhaCiencia('tecnico',
                    acao: _tecnico ? () => _executar(() => api.ciencia(widget.loteId, 'tecnico'), 'Ciência do técnico registrada.') : null),
                linhaCiencia('parceiro',
                    acao: _produtor ? () => _executar(() => api.ciencia(widget.loteId, 'parceiro'), 'Ciência do parceiro registrada.') : null),
                linhaCiencia('veterinario', acao: _participa ? _cienciaVeterinario : null),
                Text(
                  'Ciência digital: registra quem conferiu a ficha e quando. Não substitui a assinatura no papel. '
                  'Código do documento: ${d.hashAtual.length >= 12 ? d.hashAtual.substring(0, 12) : d.hashAtual}.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: GranjexEspaco.sm),
                Text(
                  d.comprovanteMidiaId == null
                      ? 'Sem foto do papel assinado.'
                      : 'Foto do papel assinado guardada como comprovante.',
                  key: const Key('ficha_comprovante'),
                  style: theme.textTheme.bodySmall,
                ),
                if (_participa)
                  Wrap(spacing: GranjexEspaco.sm, runSpacing: GranjexEspaco.sm, children: [
                    if (d.estado == 'rascunho')
                      FilledButton.icon(
                        key: const Key('ficha_marcar_pronta'),
                        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                        onPressed: _ocupado
                            ? null
                            : () => _executar(() => api.atualizar(widget.loteId, estado: 'pronto'), 'Ficha marcada como pronta.'),
                        icon: const Icon(Icons.task_alt),
                        label: const Text('Marcar como pronta'),
                      ),
                    if (d.estado == 'pronto') ...[
                      FilledButton.icon(
                        key: const Key('ficha_marcar_entregue'),
                        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                        onPressed: _ocupado
                            ? null
                            : () => _executar(
                                () => api.atualizar(widget.loteId, estado: 'entregue'), 'Ficha marcada como entregue.'),
                        icon: const Icon(Icons.local_shipping_outlined),
                        label: const Text('Ficha entregue'),
                      ),
                      TextButton(
                        onPressed: _ocupado
                            ? null
                            : () => _executar(() => api.atualizar(widget.loteId, estado: 'rascunho'), 'Ficha voltou a rascunho.'),
                        child: const Text('Voltar a rascunho'),
                      ),
                    ],
                    OutlinedButton.icon(
                      key: const Key('ficha_foto_comprovante'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: _ocupado ? null : _comprovante,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Foto do papel assinado'),
                    ),
                  ]),
              ],
            );
          },
        );
  }
}

/// Nome e CRMV do médico veterinário (D133).
class _VeterinarioDialog extends StatefulWidget {
  const _VeterinarioDialog();

  @override
  State<_VeterinarioDialog> createState() => _VeterinarioDialogState();
}

class _VeterinarioDialogState extends State<_VeterinarioDialog> {
  final _nome = TextEditingController();
  final _crmv = TextEditingController();

  @override
  void dispose() {
    _nome.dispose();
    _crmv.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ciência do médico veterinário'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(key: const Key('vet_nome'), controller: _nome, decoration: const InputDecoration(labelText: 'Nome')),
        const SizedBox(height: GranjexEspaco.md),
        TextField(
          key: const Key('vet_crmv'),
          controller: _crmv,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'CRMV (ex.: SC-1234)'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('vet_salvar'),
          onPressed: () => Navigator.pop(context, (nome: _nome.text.trim(), crmv: _crmv.text.trim())),
          child: const Text('Registrar'),
        ),
      ],
    );
  }
}
