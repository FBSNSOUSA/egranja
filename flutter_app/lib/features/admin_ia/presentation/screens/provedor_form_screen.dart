import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/admin_ia/domain/admin_ia_entities.dart';
import 'package:egranja_flutter/features/admin_ia/presentation/providers/admin_ia_providers.dart';

/// Cadastro e edição de provedor de IA, com "Testar conexão" antes de
/// salvar. A chave nunca é exibida nem guardada no aparelho; na edição, o
/// campo vazio mantém a chave atual.
class ProvedorFormScreen extends ConsumerStatefulWidget {
  final ProvedorIA? provedor;

  const ProvedorFormScreen({super.key, this.provedor});

  @override
  ConsumerState<ProvedorFormScreen> createState() => _ProvedorFormScreenState();
}

class _ProvedorFormScreenState extends ConsumerState<ProvedorFormScreen> {
  final _form = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _baseUrl = TextEditingController();
  final _modelo = TextEditingController();
  final _chave = TextEditingController();
  final _timeout = TextEditingController(text: '20000');
  final _maxTokens = TextEditingController(text: '1024');
  final _precoEntrada = TextEditingController();
  final _precoSaida = TextEditingController();
  final _limite = TextEditingController();
  final _moeda = TextEditingController(text: 'USD');

  String? _tipo;
  Set<String> _caps = {'text'};
  Map<String, dynamic> _opcoes = {};
  bool _externo = true;
  bool _ativo = true;
  bool _removerChave = false;
  bool _salvando = false;
  bool _testando = false;
  TesteConexao? _teste;
  List<String> _sugestoes = const [];

  bool get _editando => widget.provedor != null;

  @override
  void initState() {
    super.initState();
    final p = widget.provedor;
    if (p != null) {
      _nome.text = p.nome;
      _baseUrl.text = p.baseUrl ?? '';
      _modelo.text = p.modelo;
      _timeout.text = '${p.timeoutMs}';
      _maxTokens.text = '${p.maxTokens}';
      _precoEntrada.text = NumberUtils.formatInput(p.precoEntradaPorMTok, maxDecimals: 6);
      _precoSaida.text = NumberUtils.formatInput(p.precoSaidaPorMTok, maxDecimals: 6);
      _limite.text = NumberUtils.formatInput(p.limiteCustoMensal, maxDecimals: 2);
      _moeda.text = p.moeda;
      _tipo = p.tipoAdaptador;
      _caps = p.capacidades.toSet();
      _opcoes = Map.of(p.opcoes);
      _externo = p.externo;
      _ativo = p.ativo;
    }
  }

  @override
  void dispose() {
    for (final c in [_nome, _baseUrl, _modelo, _chave, _timeout, _maxTokens, _precoEntrada, _precoSaida, _limite, _moeda]) {
      c.dispose();
    }
    super.dispose();
  }

  AdaptadorIA? _adaptador(List<AdaptadorIA> lista) {
    for (final a in lista) {
      if (a.tipo == _tipo) return a;
    }
    return null;
  }

  void _aplicarPreset(AdaptadorIA a, PresetIA p) {
    setState(() {
      _tipo = a.tipo;
      if (p.baseUrl.isNotEmpty) _baseUrl.text = p.baseUrl;
      if (_nome.text.isEmpty) _nome.text = p.nome;
      _externo = p.externo;
      _opcoes = {..._opcoes, ...p.opcoes};
      _sugestoes = p.modelosSugeridos;
      if (_modelo.text.isEmpty && p.modelosSugeridos.isNotEmpty) {
        _modelo.text = p.modelosSugeridos.first;
      }
      _caps = _caps.where(a.capacidades.contains).toSet();
      if (_caps.isEmpty && a.capacidades.isNotEmpty) _caps = {a.capacidades.first};
    });
  }

  ProvedorInput _input() {
    String? chave;
    if (_chave.text.trim().isNotEmpty) {
      chave = _chave.text.trim();
    } else if (_removerChave) {
      chave = '';
    }
    return ProvedorInput(
      nome: _nome.text.trim(),
      tipoAdaptador: _tipo ?? '',
      baseUrl: _baseUrl.text.trim(),
      modelo: _modelo.text.trim(),
      apiKey: chave,
      capacidades: kCapacidades.where(_caps.contains).toList(),
      opcoes: _opcoes,
      timeoutMs: NumberUtils.parseInt(_timeout.text) ?? 20000,
      maxTokens: NumberUtils.parseInt(_maxTokens.text) ?? 1024,
      precoEntradaPorMTok: NumberUtils.parseDecimal(_precoEntrada.text),
      precoSaidaPorMTok: NumberUtils.parseDecimal(_precoSaida.text),
      moeda: _moeda.text.trim().toUpperCase(),
      limiteCustoMensal: NumberUtils.parseDecimal(_limite.text),
      externo: _externo,
      ativo: _ativo,
    );
  }

  Future<void> _testar() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _testando = true;
      _teste = null;
    });
    try {
      final r = await ref
          .read(adminIARepositoryProvider)
          .testarRascunho(_input(), providerId: widget.provedor?.id);
      if (mounted) setState(() => _teste = r);
    } catch (e) {
      if (mounted) {
        setState(() => _teste = TesteConexao(ok: false, erro: mensagemErro(e)));
      }
    } finally {
      if (mounted) setState(() => _testando = false);
    }
  }

  Future<void> _salvar() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _salvando = true);
    final repo = ref.read(adminIARepositoryProvider);
    try {
      if (_editando) {
        await repo.atualizar(widget.provedor!.id, _input());
      } else {
        await repo.criar(_input());
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensagemErro(e))));
      }
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  String? _obrigatorio(String? v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null;

  @override
  Widget build(BuildContext context) {
    final adaptadores = ref.watch(adaptadoresIAProvider);
    return Scaffold(
      appBar: AppBar(title: Text(_editando ? 'Editar provedor' : 'Novo provedor')),
      body: adaptadores.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(mensagemErro(e))),
        data: (lista) {
          final a = _adaptador(lista);
          return Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DropdownButtonFormField<String>(
                  key: const Key('campo_tipo_adaptador'),
                  initialValue: _tipo,
                  decoration: const InputDecoration(labelText: 'Tipo de adaptador'),
                  items: [
                    for (final x in lista) DropdownMenuItem(value: x.tipo, child: Text(x.nome)),
                  ],
                  validator: (v) => v == null ? 'Escolha o adaptador' : null,
                  onChanged: (v) => setState(() {
                    _tipo = v;
                    final novo = _adaptador(lista);
                    if (novo != null) {
                      _caps = _caps.where(novo.capacidades.contains).toSet();
                      if (_caps.isEmpty && novo.capacidades.isNotEmpty) _caps = {novo.capacidades.first};
                      if (_baseUrl.text.isEmpty) _baseUrl.text = novo.baseUrlPadrao;
                    }
                  }),
                ),
                if (a != null && a.presets.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final p in a.presets)
                        ActionChip(
                          key: Key('preset_${p.nome}'),
                          label: Text(p.nome),
                          onPressed: () => _aplicarPreset(a, p),
                        ),
                    ],
                  ),
                ],
                TextFormField(
                  key: const Key('campo_nome'),
                  controller: _nome,
                  decoration: const InputDecoration(labelText: 'Nome'),
                  validator: _obrigatorio,
                ),
                TextFormField(
                  key: const Key('campo_base_url'),
                  controller: _baseUrl,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: 'URL base',
                    helperText: a?.exigeBaseUrl == true ? 'Obrigatória (ex.: https://api.openai.com/v1)' : 'Opcional',
                  ),
                  validator: (v) => a?.exigeBaseUrl == true ? _obrigatorio(v) : null,
                ),
                TextFormField(
                  key: const Key('campo_modelo'),
                  controller: _modelo,
                  decoration: const InputDecoration(labelText: 'Modelo'),
                  validator: _obrigatorio,
                ),
                if (_sugestoes.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final m in _sugestoes)
                        ChoiceChip(
                          label: Text(m),
                          selected: _modelo.text == m,
                          onSelected: (_) => setState(() => _modelo.text = m),
                        ),
                    ],
                  ),
                TextFormField(
                  key: const Key('campo_chave'),
                  controller: _chave,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Chave de API',
                    helperText: widget.provedor?.temChave == true
                        ? 'Deixe em branco para manter ••••${widget.provedor?.apiKeyLast4 ?? ''}'
                        : 'Provedores locais (Ollama, vLLM) podem não exigir chave',
                  ),
                ),
                if (widget.provedor?.temChave == true)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _removerChave,
                    onChanged: (v) => setState(() => _removerChave = v ?? false),
                    title: const Text('Remover a chave salva'),
                  ),
                const SizedBox(height: 12),
                Text('Capacidades', style: Theme.of(context).textTheme.titleSmall),
                for (final c in kCapacidades)
                  CheckboxListTile(
                    key: Key('cap_$c'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(rotuloCapacidade(c)),
                    subtitle: a != null && !a.capacidades.contains(c)
                        ? const Text('Não suportada por este adaptador')
                        : null,
                    value: _caps.contains(c),
                    onChanged: a != null && !a.capacidades.contains(c)
                        ? null
                        : (v) => setState(() => v == true ? _caps.add(c) : _caps.remove(c)),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _timeout,
                        keyboardType: NumericInput.integerKeyboard,
                        inputFormatters: NumericInput.integer(),
                        decoration: const InputDecoration(labelText: 'Timeout (ms)'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _maxTokens,
                        keyboardType: NumericInput.integerKeyboard,
                        inputFormatters: NumericInput.integer(),
                        decoration: const InputDecoration(labelText: 'Máx. de tokens'),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _precoEntrada,
                        keyboardType: NumericInput.decimalKeyboard,
                        inputFormatters: NumericInput.decimal(decimalDigits: 6),
                        decoration: const InputDecoration(labelText: 'Preço entrada / 1M tokens'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _precoSaida,
                        keyboardType: NumericInput.decimalKeyboard,
                        inputFormatters: NumericInput.decimal(decimalDigits: 6),
                        decoration: const InputDecoration(labelText: 'Preço saída / 1M tokens'),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: TextFormField(
                        controller: _moeda,
                        maxLength: 3,
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z]'))],
                        decoration: const InputDecoration(labelText: 'Moeda', counterText: ''),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        key: const Key('campo_limite_mensal'),
                        controller: _limite,
                        keyboardType: NumericInput.decimalKeyboard,
                        inputFormatters: NumericInput.decimal(decimalDigits: 2),
                        decoration: const InputDecoration(labelText: 'Teto de custo mensal (vazio = sem teto)'),
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  key: const Key('switch_externo'),
                  contentPadding: EdgeInsets.zero,
                  value: _externo,
                  onChanged: (v) => setState(() => _externo = v),
                  title: const Text('Envia dados para fora da nossa infraestrutura'),
                  subtitle: const Text('Provedores externos aparecem no aviso de privacidade (LGPD) ao produtor.'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _ativo,
                  onChanged: (v) => setState(() => _ativo = v),
                  title: const Text('Ativo'),
                ),
                const SizedBox(height: 8),
                if (_teste != null)
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      key: const Key('resultado_teste'),
                      padding: const EdgeInsets.all(12),
                      color: _teste!.ok
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.errorContainer,
                      child: Text(_teste!.ok
                          ? 'Conexão OK · ${NumberUtils.formatInt(_teste!.latenciaMs)} ms · ${_teste!.modelo}'
                          : 'Falhou: ${_teste!.erro}'),
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('btn_testar_conexao'),
                        onPressed: _testando ? null : _testar,
                        icon: _testando
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.network_check),
                        label: const Text('Testar conexão'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('btn_salvar_provedor'),
                        onPressed: _salvando ? null : _salvar,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Salvar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
