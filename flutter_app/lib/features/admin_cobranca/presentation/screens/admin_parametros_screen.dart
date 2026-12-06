import 'package:flutter/material.dart';
import 'package:egranja_flutter/core/theme/granjex_tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/providers/conta_providers.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';

/// Admin: parâmetros de cobrança (carências, vencimento e plano do teste).
class AdminParametrosScreen extends ConsumerWidget {
  const AdminParametrosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final params = ref.watch(adminParametrosProvider);
    final planos = ref.watch(adminPlanosProvider);
    return params.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => GxErro(mensagem: mensagemConta(e), onRetry: () => ref.invalidate(adminParametrosProvider)),
      data: (p) => _Form(parametros: p, planos: planos.valueOrNull ?? const []),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.parametros, required this.planos});

  final ParametrosCobranca parametros;
  final List<Plano> planos;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  final _form = GlobalKey<FormState>();
  late final _inad = TextEditingController(text: '${widget.parametros.carenciaInadimplenciaDias}');
  late final _patr = TextEditingController(text: '${widget.parametros.carenciaPatrocinioDias}');
  late final _venc = TextEditingController(text: '${widget.parametros.diasVencimento}');
  late String? _trial = widget.parametros.trialPlanoId;
  bool _salvando = false;

  @override
  void dispose() {
    for (final c in [_inad, _patr, _venc]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _salvar() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _salvando = true);
    try {
      await ref.read(contaApiProvider).adminSalvarParametros(ParametrosCobranca(
            carenciaInadimplenciaDias: int.parse(_inad.text),
            carenciaPatrocinioDias: int.parse(_patr.text),
            diasVencimento: int.parse(_venc.text),
            trialPlanoId: _trial,
            gateway: widget.parametros.gateway,
          ));
      ref.invalidate(adminParametrosProvider);
      if (mounted) mostrarMensagem(context, 'Parâmetros salvos.');
    } catch (e) {
      if (mounted) mostrarMensagem(context, mensagemConta(e), erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Widget _dias(Key k, TextEditingController c, String rotulo, String ajuda) => TextFormField(
        key: k,
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: rotulo, helperText: ajuda, helperMaxLines: 3, helperStyle: const TextStyle(fontSize: 12.5, color: GranjexCores.cinzaTexto), suffixText: 'dias'),
        validator: (v) {
          final n = int.tryParse(v ?? '');
          return (n == null || n < 0 || n > 365) ? 'Entre 0 e 365' : null;
        },
      );

  @override
  Widget build(BuildContext context) {
    final fake = widget.parametros.gateway != 'asaas';
    final ativos = widget.planos.where((p) => p.ativo).toList();
    return Form(
      key: _form,
      child: GxPagina(
        maxWidth: 760,
        children: [
          const GxCabecalho(
            titulo: 'Parâmetros de cobrança',
            descricao: 'Regras aplicadas a todas as assinaturas. A inadimplência bloqueia só novos registros, nunca a consulta ou a exportação.',
          ),
          GxFaixa(
            tom: fake ? GxTom.aviso : GxTom.info,
            icone: Icons.account_balance_outlined,
            titulo: fake ? 'Gateway de pagamento: simulado (desenvolvimento)' : 'Gateway de pagamento: Asaas',
            texto: fake
                ? 'Nenhuma cobrança real é emitida. Configure a chave do Asaas (sandbox) no servidor para testar pagamentos de verdade.'
                : 'PIX, boleto, cartão e NFS-e pelo Asaas. A troca de gateway é feita na configuração do servidor.',
          ),
          GxSecao(
            titulo: 'Prazos',
            child: Column(children: [
              _dias(const Key('param_inadimplencia'), _inad, 'Carência por inadimplência',
                  'Dias após o vencimento antes de bloquear novos registros.'),
              const SizedBox(height: 12),
              _dias(const Key('param_patrocinio'), _patr, 'Carência ao fim do patrocínio',
                  'Prazo para o produtor assinar por conta própria quando o patrocínio termina.'),
              const SizedBox(height: 12),
              _dias(const Key('param_vencimento'), _venc, 'Prazo de vencimento da fatura',
                  'Dias entre a emissão e o vencimento.'),
            ]),
          ),
          GxSecao(
            titulo: 'Teste grátis',
            subtitulo: 'Plano usado no período de teste dos novos produtores.',
            child: DropdownButtonFormField<String>(
              key: const Key('param_trial_plano'),
              initialValue: ativos.any((p) => p.id == _trial) ? _trial : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Plano do teste'),
              items: [
                for (final p in ativos)
                  DropdownMenuItem(value: p.id, child: Text('${p.nome} · ${p.trialDias} dias')),
              ],
              onChanged: (v) => setState(() => _trial = v),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const Key('param_salvar'),
              onPressed: _salvando ? null : _salvar,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Salvar parâmetros'),
            ),
          ),
        ],
      ),
    );
  }
}
