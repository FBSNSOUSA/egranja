import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/widgets/form_field_widget.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../data/operacional_api.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';

/// Simulador de resultado do lote (L2). Parte das premissas do próprio lote e
/// permite alterar peso, CA, mortalidade, preços e a regra de remuneração.
class SimuladorScreen extends StatelessWidget {
  const SimuladorScreen({super.key, this.loteId});

  final String? loteId;

  @override
  Widget build(BuildContext context) {
    return ComLoteSelecionado(
      loteId: loteId,
      icone: Icons.calculate_outlined,
      builder: (context, id) => SimuladorConteudo(key: ValueKey(id), loteId: id),
    );
  }
}

class SimuladorConteudo extends ConsumerStatefulWidget {
  const SimuladorConteudo({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<SimuladorConteudo> createState() => _SimuladorState();
}

class _SimuladorState extends ConsumerState<SimuladorConteudo> {
  final _c = <String, TextEditingController>{
    for (final k in const [
      'aves', 'idade', 'peso', 'ca', 'mort', 'racao', 'fixos', 'porKg', 'porAve', 'fixo', 'iepBase', 'porPonto', 'nome',
    ])
      k: TextEditingController(),
  };
  String _tipo = 'por_kg';
  bool _carregando = true;
  bool _calculando = false;
  String? _erro;
  Map<String, dynamic>? _resultado;
  List<Map<String, dynamic>> _salvas = const [];

  @override
  void initState() {
    super.initState();
    _inicializar();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmt(dynamic v, [int casas = 2]) => v == null ? '' : NumberUtils.formatInput(numDe(v), maxDecimals: casas);

  Future<void> _inicializar() async {
    try {
      final api = ref.read(operacionalApiProvider);
      final r = await api.simular(widget.loteId, {});
      final p = (r['premissas'] as Map).cast<String, dynamic>();
      final reg = (p['remuneracao'] as Map?)?.cast<String, dynamic>() ?? {};
      if (!mounted) return;
      setState(() {
        _c['aves']!.text = _fmt(p['aves_alojadas'], 0);
        _c['idade']!.text = _fmt(p['idade_abate_dias'], 0);
        _c['peso']!.text = _fmt(p['peso_final_g'], 0);
        _c['ca']!.text = _fmt(p['ca'], 3);
        _c['mort']!.text = _fmt(p['mortalidade_pct'], 2);
        _c['racao']!.text = _fmt(p['preco_racao_kg'], 3);
        _c['fixos']!.text = _fmt(p['custos_fixos'], 2);
        _tipo = (reg['tipo'] as String?)?.isNotEmpty == true ? reg['tipo'] as String : 'por_kg';
        _c['porKg']!.text = _fmt(reg['valor_por_kg'], 3);
        _c['porAve']!.text = _fmt(reg['valor_por_ave'], 3);
        _c['fixo']!.text = _fmt(reg['valor_fixo'], 2);
        _c['iepBase']!.text = _fmt(reg['iep_base'], 0);
        _c['porPonto']!.text = _fmt(reg['valor_por_ponto_iep'], 4);
        _resultado = (r['resultado'] as Map).cast<String, dynamic>();
        _carregando = false;
      });
      final salvas = await api.simulacoes(widget.loteId);
      if (mounted) setState(() => _salvas = salvas);
    } catch (e) {
      if (mounted) {
        setState(() {
          _erro = mensagemErro(e);
          _carregando = false;
        });
      }
    }
  }

  double _d(String k) => NumberUtils.parseDecimal(_c[k]!.text) ?? 0;

  Map<String, dynamic> _corpo({String? nome}) => {
        'nome': ?nome,
        'aves_alojadas': _d('aves').round(),
        'idade_abate_dias': _d('idade').round(),
        'peso_final_g': _d('peso'),
        'ca': _d('ca'),
        'mortalidade_pct': _d('mort'),
        'preco_racao_kg': _d('racao'),
        'custos_fixos': _d('fixos'),
        'remuneracao': {
          'tipo': _tipo,
          'valor_por_kg': _d('porKg'),
          'valor_por_ave': _d('porAve'),
          'valor_fixo': _d('fixo'),
          'iep_base': _d('iepBase'),
          'valor_por_ponto_iep': _d('porPonto'),
        },
      };

  Future<void> _simular() async {
    setState(() {
      _calculando = true;
      _erro = null;
    });
    try {
      final r = await ref.read(operacionalApiProvider).simular(widget.loteId, _corpo());
      if (mounted) setState(() => _resultado = (r['resultado'] as Map).cast<String, dynamic>());
    } catch (e) {
      if (mounted) setState(() => _erro = mensagemErro(e));
    } finally {
      if (mounted) setState(() => _calculando = false);
    }
  }

  Future<void> _salvar() async {
    final nome = _c['nome']!.text.trim();
    if (nome.isEmpty) {
      mostrarSnack(context, 'Dê um nome ao cenário para salvar.', erro: true);
      return;
    }
    try {
      final api = ref.read(operacionalApiProvider);
      await api.salvarSimulacao(widget.loteId, _corpo(nome: nome));
      final salvas = await api.simulacoes(widget.loteId);
      if (mounted) {
        setState(() => _salvas = salvas);
        mostrarSnack(context, 'Cenário "$nome" salvo.');
      }
    } catch (e) {
      if (mounted) mostrarSnack(context, mensagemErro(e), erro: true);
    }
  }

  Widget _campo(String k, String rotulo, {String? sufixo, int casas = 2}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FormFieldWidget(
          key: Key('sim_$k'),
          label: rotulo,
          suffix: sufixo,
          controller: _c[k],
          keyboardType: NumericInput.decimalKeyboard,
          inputFormatters: NumericInput.decimal(decimalDigits: casas),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_carregando) return const Center(child: CircularProgressIndicator());
    final r = _resultado;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const AvisoVeterinario(
        texto: 'Simulação com as premissas do lote e as que você alterar. Não é garantia de resultado.',
      ),
      const SizedBox(height: 12),
      SecaoCard(
        titulo: 'Premissas',
        child: Column(children: [
          _campo('aves', 'Aves alojadas', casas: 0),
          _campo('idade', 'Idade de abate', sufixo: 'dias', casas: 0),
          _campo('peso', 'Peso final', sufixo: 'g', casas: 0),
          _campo('ca', 'Conversão alimentar (CA)', casas: 3),
          _campo('mort', 'Mortalidade', sufixo: '%'),
          _campo('racao', 'Preço da ração', sufixo: 'R\$/kg', casas: 3),
          _campo('fixos', 'Outros custos previstos', sufixo: 'R\$'),
        ]),
      ),
      SecaoCard(
        titulo: 'Remuneração',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DropdownButtonFormField<String>(
            key: const Key('sim_tipo'),
            initialValue: _tipo,
            decoration: const InputDecoration(labelText: 'Tipo de remuneração'),
            items: const [
              DropdownMenuItem(value: 'por_kg', child: Text('Por kg entregue')),
              DropdownMenuItem(value: 'por_ave', child: Text('Por ave entregue')),
              DropdownMenuItem(value: 'por_iep', child: Text('Por IEP')),
              DropdownMenuItem(value: 'fixa', child: Text('Valor fixo por lote')),
            ],
            onChanged: (v) => setState(() => _tipo = v ?? 'por_kg'),
          ),
          const SizedBox(height: 12),
          if (_tipo == 'por_kg' || _tipo == 'por_iep') _campo('porKg', 'Valor por kg', sufixo: 'R\$/kg', casas: 3),
          if (_tipo == 'por_ave') _campo('porAve', 'Valor por ave', sufixo: 'R\$/ave', casas: 3),
          if (_tipo == 'fixa') _campo('fixo', 'Valor fixo', sufixo: 'R\$'),
          if (_tipo == 'por_iep') ...[
            _campo('iepBase', 'IEP base', casas: 0),
            _campo('porPonto', 'Valor por ponto de IEP', sufixo: 'R\$/kg', casas: 4),
          ],
          OpBotao(key: const Key('sim_calcular'), rotulo: 'Simular', icone: Icons.calculate, carregando: _calculando, onPressed: _simular),
        ]),
      ),
      if (_erro != null)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_erro!, style: const TextStyle(color: AppColors.danger))),
      if (r != null) _ResultadoCard(r: r),
      SecaoCard(
        titulo: 'Salvar cenário',
        child: Column(children: [
          FormFieldWidget(key: const Key('sim_nome'), label: 'Nome do cenário', controller: _c['nome']),
          const SizedBox(height: 12),
          OpBotao(key: const Key('sim_salvar'), rotulo: 'Salvar cenário', icone: Icons.bookmark_add_outlined, secundario: true, onPressed: _salvar),
        ]),
      ),
      if (_salvas.isNotEmpty)
        SecaoCard(
          titulo: 'Cenários salvos',
          child: Column(children: [
            for (final s in _salvas)
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: 48,
                title: Text('${s['nome']}'),
                subtitle: Text('Resultado ${fmtMoeda(numDe((s['resultado'] as Map?)?['resultado']))}'),
              ),
          ]),
        ),
    ]);
  }
}

class _ResultadoCard extends StatelessWidget {
  const _ResultadoCard({required this.r});

  final Map<String, dynamic> r;

  @override
  Widget build(BuildContext context) {
    final resultado = numDe(r['resultado']);
    final positivo = resultado >= 0;
    Widget linha(String t, String v, {bool forte = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(t)),
            Text(v, style: TextStyle(fontWeight: forte ? FontWeight.bold : FontWeight.normal)),
          ]),
        );
    return SecaoCard(
      titulo: 'Resultado simulado',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(
          label: 'Resultado do lote ${fmtMoeda(resultado)}',
          child: Text(
            fmtMoeda(resultado),
            key: const Key('sim_resultado'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: positivo ? AppColors.success : AppColors.danger),
          ),
        ),
        const SizedBox(height: 8),
        linha('Receita', fmtMoeda(numDe(r['receita']))),
        // A conta do custo, parcela por parcela, fechando com o total.
        linha('Custo da ração', fmtMoeda(numDe(r['custo_racao']))),
        linha('Outros custos previstos', fmtMoeda(numDe(r['custos_previstos']))),
        if (numDe(r['custos_lancados']) > 0)
          linha('Custos já lançados no lote', fmtMoeda(numDe(r['custos_lancados']))),
        linha('Custo total', fmtMoeda(numDe(r['custo_total'])), forte: true),
        linha('Margem por kg', fmtMoeda(numDe(r['margem_por_kg']))),
        linha('Margem por ave', fmtMoeda(numDe(r['margem_por_ave']))),
        linha('Margem', numDe(r['receita']) > 0 ? '${fmtDec(numDe(r['margem_pct']), 1)}%' : '—'),
        linha('Aves finais', NumberUtils.formatInt(numDe(r['aves_finais']))),
        linha('Peso total', '${fmtDec(numDe(r['peso_total_kg']), 0)} kg'),
        linha('GPD', '${fmtDec(numDe(r['gpd_g']), 1)} g/dia'),
        linha('Viabilidade', '${fmtDec(numDe(r['viabilidade_pct']), 1)}%'),
        if (r['iep'] != null) linha('IEP', '${fmtDec(numDe(r['iep']), 0)} (${r['classificacao_iep'] ?? '-'})'),
        for (final p in (r['pendencias'] as List? ?? const []))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('$p', style: const TextStyle(color: AppColors.warning)),
          ),
        if (r['sem_regra_de_remuneracao'] == true)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Sem regra de remuneração: a receita não foi calculada.', style: TextStyle(color: AppColors.warning)),
          ),
        if ('${r['aviso'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${r['aviso']}')),
      ]),
    );
  }
}
