import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/utils/decimal_input.dart';
import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/features/granja/presentation/providers/granja_provider.dart';

/// Cadastro de galpão (aviário) dentro de uma granja. Sem galpão não há como
/// alojar um lote, então este fluxo fecha o caminho granja → galpão → lote.
class GalpaoFormScreen extends ConsumerStatefulWidget {
  const GalpaoFormScreen({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<GalpaoFormScreen> createState() => _GalpaoFormScreenState();
}

class _GalpaoFormScreenState extends ConsumerState<GalpaoFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nome = TextEditingController();
  final _numeroAviario = TextEditingController();
  final _capacidade = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _comprimento = TextEditingController();
  final _largura = TextEditingController();
  String _ventilacao = 'convencional';
  bool _salvando = false;

  static const _ventilacoes = {
    'convencional': 'Convencional',
    'tunel': 'Túnel',
    'dark_house': 'Dark house',
    'misto': 'Misto',
  };

  @override
  void dispose() {
    for (final c in [_nome, _numeroAviario, _capacidade, _latitude, _longitude, _comprimento, _largura]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) =>
      c.text.trim().isEmpty ? null : NumberUtils.parseDecimal(c.text);

  Future<void> _salvar() async {
    if (!_formKey.currentState!.validate() || _salvando) return;
    setState(() => _salvando = true);
    try {
      final cap = _capacidade.text.trim().isEmpty ? null : int.tryParse(_capacidade.text.trim());
      final body = <String, dynamic>{
        'granja_id': widget.granjaId,
        'nome': _nome.text.trim(),
        if (_numeroAviario.text.trim().isNotEmpty) 'numero_aviario': _numeroAviario.text.trim(),
        'tipo_ventilacao': _ventilacao,
        'capacidade': ?cap,
        'latitude': ?_num(_latitude),
        'longitude': ?_num(_longitude),
        'comprimento_m': ?_num(_comprimento),
        'largura_m': ?_num(_largura),
      };
      await ref.read(apiClientProvider).dio.post('/galpaos', data: body);
      ref.invalidate(granjaListProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Galpão criado com sucesso!')));
      context.pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não foi possível criar o galpão: ${mensagemDoErro(e)}')));
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Novo galpão')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('galpao_nome'),
                  controller: _nome,
                  decoration: const InputDecoration(labelText: 'Nome do galpão *'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o nome do galpão' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('galpao_numero_aviario'),
                  controller: _numeroAviario,
                  maxLength: 20,
                  decoration: const InputDecoration(
                    labelText: 'Nº do aviário',
                    helperText: 'Número do galpão na integradora (aparece na ficha do lote)',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('galpao_capacidade'),
                  controller: _capacidade,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Capacidade (aves)'),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    final n = int.tryParse(v.trim());
                    return (n == null || n <= 0) ? 'Informe um número inteiro maior que zero' : null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('galpao_ventilacao'),
                  initialValue: _ventilacao,
                  decoration: const InputDecoration(labelText: 'Tipo de ventilação'),
                  items: [
                    for (final e in _ventilacoes.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _ventilacao = v ?? _ventilacao),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('galpao_comprimento'),
                      controller: _comprimento,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: NumericInput.decimal(decimalDigits: 2),
                      decoration: const InputDecoration(labelText: 'Comprimento (m)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('galpao_largura'),
                      controller: _largura,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: NumericInput.decimal(decimalDigits: 2),
                      decoration: const InputDecoration(labelText: 'Largura (m)'),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('galpao_latitude'),
                      controller: _latitude,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      inputFormatters: NumericInput.decimal(decimalDigits: 6, allowNegative: true),
                      decoration: const InputDecoration(labelText: 'Latitude', hintText: '-27,0961'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      key: const Key('galpao_longitude'),
                      controller: _longitude,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      inputFormatters: NumericInput.decimal(decimalDigits: 6, allowNegative: true),
                      decoration: const InputDecoration(labelText: 'Longitude', hintText: '-52,6179'),
                    ),
                  ),
                ]),
                const SizedBox(height: 24),
                FilledButton(
                  key: const Key('galpao_salvar'),
                  onPressed: _salvando ? null : _salvar,
                  child: Text(_salvando ? 'Salvando…' : 'Criar galpão'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
