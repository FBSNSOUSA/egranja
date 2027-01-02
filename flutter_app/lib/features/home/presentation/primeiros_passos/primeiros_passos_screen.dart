import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/area_segura.dart';
import 'package:egranja_flutter/features/home/presentation/primeiros_passos/primeiros_passos.dart';
import 'package:egranja_flutter/features/home/presentation/screens/novo_lote_screen.dart' show VerificarVazio;
import 'package:egranja_flutter/features/operacional/presentation/widgets/vazio_dialog.dart';

/// Uma pergunta do assistente.
enum _Pergunta { nomeGranja, cidade, escolherGranja, nomeGalpao, capacidade, escolherGalpao, dataLote, avesLote }

/// "Primeiros passos" (D143): granja → galpão → primeiro lote, uma pergunta
/// por tela, botões grandes. Começa no que falta (o produtor convidado pelo
/// técnico já chega com granja e galpão).
class PrimeirosPassosScreen extends ConsumerStatefulWidget {
  const PrimeirosPassosScreen({super.key, this.verificarVazio});

  /// Para testes: substitui a consulta do vazio sanitário.
  final VerificarVazio? verificarVazio;

  @override
  ConsumerState<PrimeirosPassosScreen> createState() => _PrimeirosPassosScreenState();
}

class _PrimeirosPassosScreenState extends ConsumerState<PrimeirosPassosScreen> {
  PassoInicial? _passo;
  int _indice = 0;
  bool _salvando = false;
  String? _erro;

  final _nomeGranja = TextEditingController();
  final _cidade = TextEditingController();
  final _nomeGalpao = TextEditingController(text: 'Galpão 1');
  final _capacidade = TextEditingController();
  final _aves = TextEditingController();
  String? _granjaId;
  String? _galpaoId;
  DateTime _chegada = DateTime.now();

  @override
  void dispose() {
    for (final c in [_nomeGranja, _cidade, _nomeGalpao, _capacidade, _aves]) {
      c.dispose();
    }
    super.dispose();
  }

  List<_Pergunta> _perguntas(PassoInicial passo, ProgressoPrimeiroUso p) => switch (passo) {
    PassoInicial.granja => [_Pergunta.nomeGranja, _Pergunta.cidade],
    PassoInicial.galpao => [
      if (p.granjas.length > 1) _Pergunta.escolherGranja,
      _Pergunta.nomeGalpao,
      _Pergunta.capacidade,
    ],
    PassoInicial.lote => [if (p.galpoes.length > 1) _Pergunta.escolherGalpao, _Pergunta.dataLote, _Pergunta.avesLote],
  };

  @override
  Widget build(BuildContext context) {
    final progresso = ref.watch(progressoPrimeiroUsoProvider);
    return Scaffold(
      key: const Key('primeiros_passos'),
      appBar: AppBar(title: const Text('Primeiros passos')),
      body: progresso.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(mensagemDoErro(e))),
        data: (p) {
          final passo = p.proximo;
          if (passo != _passo) {
            // Passo novo (o anterior foi salvo, ou o sync trouxe dados).
            _passo = passo;
            _indice = 0;
            _erro = null;
          }
          if (passo == null) return _Pronto(onInicio: () => context.goNamed(RouteNames.home));
          final perguntas = _perguntas(passo, p);
          if (_indice >= perguntas.length) _indice = perguntas.length - 1;
          return _tela(passo, p, perguntas);
        },
      ),
    );
  }

  Widget _tela(PassoInicial passo, ProgressoPrimeiroUso p, List<_Pergunta> perguntas) {
    final theme = Theme.of(context);
    final pergunta = perguntas[_indice];
    final ultima = _indice == perguntas.length - 1;
    final online = ref.watch(connectivityProvider).maybeWhen(data: (v) => v, orElse: () => true);
    final precisaInternet = passo != PassoInicial.lote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: GranjexEspaco.larguraFormulario),
              child: ListView(
                key: ValueKey('pp_${pergunta.name}'),
                padding: const EdgeInsets.fromLTRB(
                  GranjexEspaco.lg,
                  GranjexEspaco.lg,
                  GranjexEspaco.lg,
                  GranjexEspaco.xl,
                ),
                children: [
                  Text(
                    'Passo ${passo.index + 1} de 3 · ${tituloPasso(passo)}',
                    key: const Key('pp_passo'),
                    style: theme.textTheme.labelLarge?.copyWith(color: GranjexCores.verdeCampo),
                  ),
                  const SizedBox(height: GranjexEspaco.sm),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: (passo.index + 1) / 3, minHeight: 6),
                  ),
                  const SizedBox(height: GranjexEspaco.xl),
                  if (precisaInternet && !online) ...[
                    const _Aviso('Sem internet. A granja e o galpão precisam de sinal para salvar.'),
                    const SizedBox(height: GranjexEspaco.lg),
                  ],
                  ..._conteudo(pergunta, p, theme),
                  if (_erro != null) ...[
                    const SizedBox(height: GranjexEspaco.md),
                    Text(
                      _erro!,
                      key: const Key('pp_erro'),
                      style: theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.erro),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        RodapeFixo(
          child: Row(
            children: [
              if (_indice > 0) ...[
                OutlinedButton(
                  key: const Key('pp_voltar'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56)),
                  onPressed: _salvando
                      ? null
                      : () => setState(() {
                          _indice--;
                          _erro = null;
                        }),
                  child: const Text('Voltar'),
                ),
                const SizedBox(width: GranjexEspaco.md),
              ],
              Expanded(
                child: FilledButton(
                  key: const Key('pp_continuar'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 56),
                    textStyle: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  onPressed: _salvando ? null : () => _avancar(passo, p, pergunta, ultima),
                  child: _salvando
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: GranjexCores.branco),
                        )
                      : FittedBox(fit: BoxFit.scaleDown, child: Text(ultima ? 'Salvar' : 'Continuar', maxLines: 1)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Perguntas ─────────────────────────────────────────────────────────

  List<Widget> _conteudo(_Pergunta pergunta, ProgressoPrimeiroUso p, ThemeData theme) {
    switch (pergunta) {
      case _Pergunta.nomeGranja:
        return _texto(
          theme,
          'Qual o nome da sua granja?',
          'Como você chama o sítio ou a granja. Ex.: Sítio Boa Vista.',
          _nomeGranja,
          const Key('pp_nome_granja'),
        );
      case _Pergunta.cidade:
        return _texto(
          theme,
          'Em que cidade ela fica?',
          'Ajuda na previsão do tempo. Pode deixar em branco.',
          _cidade,
          const Key('pp_cidade'),
        );
      case _Pergunta.nomeGalpao:
        return _texto(
          theme,
          'Qual o nome do galpão?',
          'Pode ser o número. Ex.: Galpão 1.',
          _nomeGalpao,
          const Key('pp_nome_galpao'),
        );
      case _Pergunta.capacidade:
        return _texto(
          theme,
          'Quantas aves cabem nele?',
          'Um número aproximado. Pode deixar em branco e completar depois.',
          _capacidade,
          const Key('pp_capacidade'),
          numero: true,
        );
      case _Pergunta.avesLote:
        return _texto(
          theme,
          'Quantos pintinhos foram alojados?',
          'Os pintinhos vivos colocados no galpão. Ex.: 20.000.',
          _aves,
          const Key('pp_aves'),
          numero: true,
        );
      case _Pergunta.escolherGranja:
        _granjaId ??= p.granjas.keys.first;
        return _escolha(theme, 'Em qual granja fica o galpão?', p.granjas, _granjaId!, (v) => _granjaId = v);
      case _Pergunta.escolherGalpao:
        _galpaoId ??= p.galpoes.keys.first;
        return _escolha(theme, 'Em qual galpão estão as aves?', p.galpoes, _galpaoId!, (v) => _galpaoId = v);
      case _Pergunta.dataLote:
        return _data(theme);
    }
  }

  Widget _titulo(ThemeData theme, String texto) => Text(
    texto,
    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: GranjexCores.tinta),
  );

  List<Widget> _texto(
    ThemeData theme,
    String titulo,
    String ajuda,
    TextEditingController c,
    Key chave, {
    bool numero = false,
  }) {
    return [
      _titulo(theme, titulo),
      const SizedBox(height: GranjexEspaco.sm),
      Text(ajuda, style: theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.cinzaTexto)),
      const SizedBox(height: GranjexEspaco.lg),
      TextField(
        key: chave,
        controller: c,
        autofocus: true,
        style: theme.textTheme.headlineSmall,
        textCapitalization: numero ? TextCapitalization.none : TextCapitalization.sentences,
        keyboardType: numero ? NumericInput.integerKeyboard : TextInputType.text,
        inputFormatters: numero ? NumericInput.quantidade() : [LengthLimitingTextInputFormatter(100)],
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(border: OutlineInputBorder()),
      ),
    ];
  }

  List<Widget> _escolha(
    ThemeData theme,
    String titulo,
    Map<String, String> opcoes,
    String atual,
    ValueChanged<String> onEscolher,
  ) {
    return [
      _titulo(theme, titulo),
      const SizedBox(height: GranjexEspaco.lg),
      for (final e in opcoes.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: GranjexEspaco.sm),
          child: _Opcao(
            key: Key('pp_opcao_${e.key}'),
            rotulo: e.value.isEmpty ? 'Sem nome' : e.value,
            selecionada: e.key == atual,
            onTap: () => setState(() => onEscolher(e.key)),
          ),
        ),
    ];
  }

  List<Widget> _data(ThemeData theme) {
    final hoje = DateUtils.dateOnly(DateTime.now());
    final ontem = hoje.subtract(const Duration(days: 1));
    final dia = DateUtils.dateOnly(_chegada);
    return [
      _titulo(theme, 'Quando os pintinhos chegaram?'),
      const SizedBox(height: GranjexEspaco.sm),
      Text(
        'Se ainda vão chegar, escolha o dia da chegada.',
        style: theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.cinzaTexto),
      ),
      const SizedBox(height: GranjexEspaco.lg),
      _Opcao(
        key: const Key('pp_data_hoje'),
        rotulo: 'Hoje',
        selecionada: dia == hoje,
        onTap: () => setState(() => _chegada = hoje),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      _Opcao(
        key: const Key('pp_data_ontem'),
        rotulo: 'Ontem',
        selecionada: dia == ontem,
        onTap: () => setState(() => _chegada = ontem),
      ),
      const SizedBox(height: GranjexEspaco.sm),
      _Opcao(
        key: const Key('pp_data_outro'),
        rotulo: dia == hoje || dia == ontem ? 'Outro dia' : 'Outro dia: ${DateFormat('dd/MM/yyyy').format(dia)}',
        selecionada: dia != hoje && dia != ontem,
        onTap: () async {
          final escolhido = await showDatePicker(
            context: context,
            initialDate: dia,
            firstDate: hoje.subtract(const Duration(days: 90)),
            lastDate: hoje.add(const Duration(days: 1)),
            helpText: 'Dia da chegada',
          );
          if (escolhido != null && mounted) setState(() => _chegada = escolhido);
        },
      ),
    ];
  }

  // ── Avançar e salvar ──────────────────────────────────────────────────

  Future<void> _avancar(PassoInicial passo, ProgressoPrimeiroUso p, _Pergunta pergunta, bool ultima) async {
    final erro = _validar(pergunta);
    if (erro != null) {
      setState(() => _erro = erro);
      return;
    }
    if (!ultima) {
      setState(() {
        _indice++;
        _erro = null;
      });
      return;
    }
    setState(() {
      _salvando = true;
      _erro = null;
    });
    final servico = ref.read(primeirosPassosServiceProvider);
    try {
      switch (passo) {
        case PassoInicial.granja:
          await servico.criarGranja(nome: _nomeGranja.text.trim(), cidade: _txt(_cidade));
        case PassoInicial.galpao:
          await servico.criarGalpao(
            granjaId: _granjaId ?? p.granjas.keys.first,
            nome: _nomeGalpao.text.trim(),
            capacidade: _int(_capacidade),
          );
        case PassoInicial.lote:
          final galpaoId = _galpaoId ?? p.galpoes.keys.first;
          final verificar = widget.verificarVazio ?? pedirJustificativaDeVazio;
          final justificativa = await verificar(context, ref, galpaoId);
          if (justificativa == false) return;
          await servico.criarLote(
            galpaoId: galpaoId,
            alojamento: _chegada,
            quantidade: _int(_aves)!,
            vazioJustificativa: justificativa is String ? justificativa : null,
          );
      }
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não deu para salvar: ${mensagemDoErro(e)}');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  String? _txt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
  int? _int(TextEditingController c) => c.text.trim().isEmpty ? null : NumberUtils.parseInt(c.text);

  String? _validar(_Pergunta pergunta) {
    switch (pergunta) {
      case _Pergunta.nomeGranja:
        return _txt(_nomeGranja) == null ? 'Escreva o nome da granja.' : null;
      case _Pergunta.nomeGalpao:
        return _txt(_nomeGalpao) == null ? 'Escreva o nome do galpão.' : null;
      case _Pergunta.capacidade:
        final c = _int(_capacidade);
        return _txt(_capacidade) != null && (c == null || c <= 0) ? 'Digite só números, maior que zero.' : null;
      case _Pergunta.avesLote:
        final a = _int(_aves);
        return a == null || a <= 0 ? 'Digite quantos pintinhos foram alojados.' : null;
      case _Pergunta.cidade:
      case _Pergunta.escolherGranja:
      case _Pergunta.escolherGalpao:
      case _Pergunta.dataLote:
        return null;
    }
  }
}

class _Opcao extends StatelessWidget {
  const _Opcao({super.key, required this.rotulo, required this.selecionada, required this.onTap});

  final String rotulo;
  final bool selecionada;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: selecionada,
      button: true,
      child: Material(
        color: selecionada ? GranjexCores.verdeBroto : GranjexCores.branco,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          side: BorderSide(
            color: selecionada ? GranjexCores.verdeCampo : GranjexCores.cinzaBorda,
            width: selecionada ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: GranjexEspaco.lg, vertical: GranjexEspaco.md),
              child: Row(
                children: [
                  Icon(
                    selecionada ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    color: selecionada ? GranjexCores.verdeCampo : GranjexCores.cinzaBorda,
                  ),
                  const SizedBox(width: GranjexEspaco.md),
                  Expanded(child: Text(rotulo, style: theme.textTheme.titleMedium)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('pp_sem_internet'),
      padding: const EdgeInsets.all(GranjexEspaco.md),
      decoration: BoxDecoration(
        color: GranjexCores.ambarClaro,
        borderRadius: BorderRadius.circular(GranjexEspaco.raioMedio),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.wifi_off, color: GranjexCores.ambarQueimado),
          const SizedBox(width: GranjexEspaco.sm),
          Expanded(child: Text(texto, style: Theme.of(context).textTheme.bodyLarge)),
        ],
      ),
    );
  }
}

class _Pronto extends StatelessWidget {
  const _Pronto({required this.onInicio});

  final VoidCallback onInicio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(GranjexEspaco.xl),
              child: Column(
                key: const Key('pp_pronto'),
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: const BoxDecoration(color: GranjexCores.verdeBroto, shape: BoxShape.circle),
                    child: const Icon(Icons.check_circle, size: 56, color: GranjexCores.verdeCampo),
                  ),
                  const SizedBox(height: GranjexEspaco.lg),
                  Text(
                    'Tudo pronto!',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: GranjexEspaco.sm),
                  Text(
                    'Agora é só usar os 3 botões do início todo dia: Receber ração, Pesagem e Mortalidade.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(color: GranjexCores.cinzaTexto),
                  ),
                  const SizedBox(height: GranjexEspaco.sm),
                  Text(
                    'O resto do lote (origem dos pintinhos, GTA, nº na integradora) você completa depois, no lote.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: GranjexCores.cinzaTexto),
                  ),
                ],
              ),
            ),
          ),
        ),
        RodapeFixo(
          child: FilledButton(
            key: const Key('pp_ir_inicio'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            onPressed: onInicio,
            child: const Text('Ir para o início'),
          ),
        ),
      ],
    );
  }
}
