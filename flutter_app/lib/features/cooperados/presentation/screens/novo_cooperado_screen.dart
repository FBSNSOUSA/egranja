import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';

import '../widgets/convite_dialog.dart';

const _ufs = [
  'AC', 'AL', 'AM', 'AP', 'BA', 'CE', 'DF', 'ES', 'GO', 'MA', 'MG', 'MS', 'MT', 'PA', //
  'PB', 'PE', 'PI', 'PR', 'RJ', 'RN', 'RO', 'RR', 'RS', 'SC', 'SE', 'SP', 'TO',
];

class _LinhaGalpao {
  final nome = TextEditingController();
  final capacidade = TextEditingController();

  void dispose() {
    nome.dispose();
    capacidade.dispose();
  }
}

/// Formulário "Novo cooperado": produtor, granja e galpões. Ao salvar, o
/// backend cria a conta convidada e devolve o link do convite.
class NovoCooperadoScreen extends ConsumerStatefulWidget {
  const NovoCooperadoScreen({super.key});

  @override
  ConsumerState<NovoCooperadoScreen> createState() => _NovoCooperadoScreenState();
}

class _NovoCooperadoScreenState extends ConsumerState<NovoCooperadoScreen> {
  final _form = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _email = TextEditingController();
  final _telefone = TextEditingController();
  final _documento = TextEditingController();
  final _granja = TextEditingController();
  final _cidade = TextEditingController();
  String? _uf;
  final List<_LinhaGalpao> _galpoes = [_LinhaGalpao()..nome.text = 'Galpão 1'];
  bool _declaracao = false;
  bool _patrocinar = false;
  String? _organizacaoId; // null = sem organização
  bool _salvando = false;
  String? _erroDeclaracao;

  @override
  void dispose() {
    for (final c in [_nome, _email, _telefone, _documento, _granja, _cidade]) {
      c.dispose();
    }
    for (final g in _galpoes) {
      g.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar() async {
    final ok = _form.currentState?.validate() ?? false;
    if (!_declaracao) {
      setState(() => _erroDeclaracao = 'Confirme que o produtor autorizou o cadastro dos dados dele.');
    }
    if (!ok || !_declaracao) return;
    FocusScope.of(context).unfocus();
    setState(() => _salvando = true);
    final novo = NovoCooperado(
      nome: _nome.text.trim(),
      email: _email.text.trim().toLowerCase(),
      telefone: _telefone.text.trim(),
      cpfCnpj: soDigitos(_documento.text),
      granjaNome: _granja.text.trim(),
      cidade: _cidade.text.trim(),
      estado: _uf ?? '',
      galpoes: [
        for (final g in _galpoes)
          (nome: g.nome.text.trim(), capacidade: int.tryParse(soDigitos(g.capacidade.text))),
      ],
      patrocinar: _patrocinar,
      organizacaoId: _organizacaoId,
    );
    try {
      final r = await ref.read(contaApiProvider).criarCooperado(novo);
      ref.invalidate(cooperadosProvider);
      if (_patrocinar) ref.invalidate(patrociniosProvider('/tecnico/patrocinios'));
      if (!mounted) return;
      setState(() => _salvando = false);
      await mostrarConviteDialog(context, produtorNome: r.cooperado.nome, convite: r.convite, titulo: 'Cooperado cadastrado');
      if (mounted) context.go('/tecnico/cooperados');
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  String? _obrigatorio(String? v, String campo) => (v == null || v.trim().isEmpty) ? 'Informe $campo' : null;

  @override
  Widget build(BuildContext context) {
    final largo = MediaQuery.sizeOf(context).width >= 720;
    final orgs = [
      for (final o in ref.watch(perfilContaProvider).valueOrNull?.organizacoes ?? const <OrganizacaoResumo>[])
        if (o.papel == 'tecnico' || o.papel == 'gestor') o,
    ];
    Widget par(Widget a, Widget b) => largo
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: a),
            const SizedBox(width: 12),
            Expanded(child: b),
          ])
        : Column(children: [a, const SizedBox(height: 12), b]);

    return Form(
      key: _form,
      child: GxPagina(
        maxWidth: 820,
        children: [
          const GxCabecalho(
            titulo: 'Novo cooperado',
            descricao:
                'Você administra os dados até o produtor ativar a conta. Depois da ativação, ele é o dono e você continua com acesso de gestão.',
          ),
          GxSecao(
            titulo: 'Produtor',
            subtitulo: 'O convite vai para este e-mail e pode ser enviado pelo WhatsApp.',
            child: Column(
              children: [
                TextFormField(
                  key: const Key('coop_nome'),
                  controller: _nome,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nome completo', prefixIcon: Icon(Icons.person_outline)),
                  validator: (v) => _obrigatorio(v, 'o nome do produtor'),
                ),
                const SizedBox(height: 12),
                par(
                  TextFormField(
                    key: const Key('coop_email'),
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline)),
                    validator: (v) {
                      final e = _obrigatorio(v, 'o e-mail');
                      if (e != null) return e;
                      return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(v!.trim()) ? null : 'E-mail inválido';
                    },
                  ),
                  TextFormField(
                    key: const Key('coop_telefone'),
                    controller: _telefone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Celular com DDD (WhatsApp)',
                      hintText: '(49) 99999-0000',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                    validator: (v) {
                      final e = _obrigatorio(v, 'o celular');
                      if (e != null) return e;
                      return soDigitos(v!).length < 10 ? 'Informe DDD e número' : null;
                    },
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('coop_documento'),
                  controller: _documento,
                  keyboardType: TextInputType.number,
                  inputFormatters: [DocumentoInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'CPF ou CNPJ (opcional)',
                    helperText: 'Só é necessário se o produtor for pagar o próprio plano.',
                    helperMaxLines: 2,
                    helperStyle: TextStyle(fontSize: 12.5, color: GranjexCores.cinzaTexto),
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty || documentoValido(v)) ? null : 'CPF ou CNPJ inválido',
                ),
              ],
            ),
          ),
          GxSecao(
            titulo: 'Granja',
            child: Column(
              children: [
                TextFormField(
                  key: const Key('coop_granja'),
                  controller: _granja,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nome da granja', prefixIcon: Icon(Icons.agriculture_outlined)),
                  validator: (v) => _obrigatorio(v, 'o nome da granja'),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        key: const Key('coop_cidade'),
                        controller: _cidade,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(labelText: 'Cidade', prefixIcon: Icon(Icons.location_city_outlined)),
                        validator: (v) => _obrigatorio(v, 'a cidade'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<String>(
                        key: const Key('coop_uf'),
                        initialValue: _uf,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'UF'),
                        items: [for (final u in _ufs) DropdownMenuItem(value: u, child: Text(u))],
                        onChanged: (v) => setState(() => _uf = v),
                        validator: (v) => v == null ? 'Escolha a UF' : null,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          GxSecao(
            titulo: 'Galpões',
            subtitulo: plural(_galpoes.length, 'galpão será cadastrado', 'galpões serão cadastrados'),
            acao: TextButton.icon(
              key: const Key('coop_add_galpao'),
              onPressed: () => setState(() => _galpoes.add(_LinhaGalpao()..nome.text = 'Galpão ${_galpoes.length + 1}')),
              icon: const Icon(Icons.add),
              label: const Text('Adicionar'),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _galpoes.length; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                    child: Builder(builder: (context) {
                      final nome = TextFormField(
                        key: Key('coop_galpao_nome_$i'),
                        controller: _galpoes[i].nome,
                        decoration: InputDecoration(labelText: 'Nome do galpão ${i + 1}'),
                        validator: (v) => _obrigatorio(v, 'o nome'),
                      );
                      final capacidade = TextFormField(
                        key: Key('coop_galpao_cap_$i'),
                        controller: _galpoes[i].capacidade,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: const InputDecoration(labelText: 'Capacidade (cabeças)', hintText: 'Opcional'),
                      );
                      final remover = SizedBox(
                        width: 48,
                        child: _galpoes.length > 1
                            ? IconButton(
                                tooltip: 'Remover galpão',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => setState(() => _galpoes.removeAt(i).dispose()),
                              )
                            : null,
                      );
                      // Celular: nome numa linha e capacidade embaixo (rótulos inteiros).
                      if (!largo) {
                        return Column(
                          children: [
                            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: nome), remover]),
                            const SizedBox(height: 8),
                            Row(children: [Expanded(child: capacidade), const SizedBox(width: 48)]),
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: nome),
                          const SizedBox(width: 12),
                          Expanded(flex: 2, child: capacidade),
                          remover,
                        ],
                      );
                    }),
                  ),
              ],
            ),
          ),
          GxSecao(
            titulo: 'Plano e autorização',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Organização (cooperativa/integradora) em que o técnico atua:
                // o produtor entra como membro produtor dela.
                if (orgs.isNotEmpty) ...[
                  DropdownButtonFormField<String?>(
                    key: const Key('coop_organizacao'),
                    initialValue: _organizacaoId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Organização',
                      helperText: 'O produtor entra como membro da organização escolhida.',
                      helperMaxLines: 2,
                      prefixIcon: Icon(Icons.apartment_outlined),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Nenhuma')),
                      for (final o in orgs) DropdownMenuItem<String?>(value: o.id, child: Text(o.nome)),
                    ],
                    onChanged: _salvando ? null : (v) => setState(() => _organizacaoId = v),
                  ),
                  const SizedBox(height: 12),
                ],
                SwitchListTile(
                  key: const Key('coop_patrocinar'),
                  contentPadding: EdgeInsets.zero,
                  value: _patrocinar,
                  onChanged: (v) => setState(() => _patrocinar = v),
                  title: const Text('Patrocinar o plano deste cooperado'),
                  subtitle: const Text(
                      'Você paga o plano numa fatura única com os demais patrocinados. A faixa é calculada pelo total de galpões.'),
                ),
                const Divider(color: GranjexCores.linha),
                CheckboxListTile(
                  key: const Key('coop_declaracao'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _declaracao,
                  onChanged: (v) => setState(() {
                    _declaracao = v ?? false;
                    if (_declaracao) _erroDeclaracao = null;
                  }),
                  title: const Text('Declaro que o produtor autorizou o cadastro dos dados dele'),
                  subtitle: const Text(
                      'Exigência da LGPD. Na ativação, o produtor lê e aceita o termo de uso e o aviso de privacidade.'),
                ),
                if (_erroDeclaracao != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 12, bottom: 4),
                    child: Text(_erroDeclaracao!,
                        key: const Key('coop_erro_declaracao'), style: const TextStyle(color: GranjexCores.erro)),
                  ),
              ],
            ),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(onPressed: _salvando ? null : () => context.go('/tecnico/cooperados'), child: const Text('Cancelar')),
              FilledButton.icon(
                key: const Key('coop_salvar'),
                onPressed: _salvando ? null : _salvar,
                icon: _salvando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.send_outlined),
                label: const Text('Cadastrar e gerar convite'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
