import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';

import '../../domain/privacidade_models.dart';
import '../providers/privacidade_provider.dart';
import '../widgets/aviso_privacidade_view.dart';

/// Privacidade: aceite do aviso, consentimentos (D60) e acesso a "Meus dados".
class PrivacidadeScreen extends ConsumerStatefulWidget {
  const PrivacidadeScreen({super.key});

  @override
  ConsumerState<PrivacidadeScreen> createState() => _PrivacidadeScreenState();
}

class _PrivacidadeScreenState extends ConsumerState<PrivacidadeScreen> {
  String? _salvando; // tipo em gravacao

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  String _mensagem(Object e) {
    if (e is ServerException) return e.message;
    if (e is NetworkException) return e.message;
    return 'Erro inesperado. Tente novamente.';
  }

  Future<void> _aceitar(String versao) async {
    try {
      await ref.read(privacidadeApiProvider).aceitar(versao);
      ref.invalidate(privacidadeStatusProvider);
      _snack('Aviso de privacidade aceito.');
    } catch (e) {
      _snack(_mensagem(e));
    }
  }

  Future<void> _alternar(Consentimento c, bool valor) async {
    setState(() => _salvando = c.tipo);
    try {
      await ref
          .read(privacidadeApiProvider)
          .definirConsentimento(c.tipo, valor);
      ref.invalidate(privacidadeStatusProvider);
      _snack(valor ? 'Consentimento concedido.' : 'Consentimento revogado.');
    } catch (e) {
      _snack(_mensagem(e));
    } finally {
      if (mounted) setState(() => _salvando = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(privacidadeStatusProvider);
    return status.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => AppErrorWidget(
        message: _mensagem(e),
        onRetry: () => ref.invalidate(privacidadeStatusProvider),
      ),
      data: (s) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _CartaoAceite(status: s, onAceitar: () => _aceitar(s.versaoAtual)),
          const SizedBox(height: 16),
          _CartaoConsentimentos(
            itens: s.consentimentos,
            salvando: _salvando,
            onChanged: _alternar,
          ),
          const SizedBox(height: 16),
          const _CartaoAviso(),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              key: const Key('privacidade_meus_dados'),
              leading: const Icon(Icons.folder_shared_outlined),
              title: const Text('Meus dados'),
              subtitle:
                  const Text('Exportar uma cópia dos seus dados ou excluir a conta'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/privacidade/dados'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartaoAceite extends StatelessWidget {
  const _CartaoAceite({required this.status, required this.onAceitar});

  final PrivacidadeStatus status;
  final VoidCallback onAceitar;

  @override
  Widget build(BuildContext context) {
    final vigente = status.aceiteVigente;
    return Card(
      color: vigente ? AppColors.successLight : AppColors.warningLight,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(vigente ? Icons.verified_user_outlined : Icons.info_outline,
                  color: vigente ? AppColors.success : AppColors.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  vigente
                      ? 'Aviso de privacidade aceito (versão ${_dataVersao(status.versaoAceita)}).'
                      : 'Há uma versão nova do aviso de privacidade (${_dataVersao(status.versaoAtual)}).',
                  key: const Key('privacidade_situacao'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ]),
            if (!vigente) ...[
              const SizedBox(height: 12),
              Semantics(
                button: true,
                label: 'Aceitar o aviso de privacidade vigente',
                child: FilledButton(
                  key: const Key('privacidade_aceitar'),
                  onPressed: onAceitar,
                  child: const Text('Li e aceito o aviso'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CartaoConsentimentos extends StatelessWidget {
  const _CartaoConsentimentos({
    required this.itens,
    required this.salvando,
    required this.onChanged,
  });

  final List<Consentimento> itens;
  final String? salvando;
  final Future<void> Function(Consentimento, bool) onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('Consentimentos',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Recursos opcionais só funcionam com o seu consentimento. '
                'Você pode revogar quando quiser.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: AppColors.textSecondary),
              ),
            ),
            for (final c in itens)
              SwitchListTile(
                key: Key('consent_${c.tipo}'),
                title: Text(TipoConsentimento.rotulo(c.tipo)),
                subtitle: Text(c.descricao),
                value: c.concedido,
                onChanged: salvando == null ? (v) => onChanged(c, v) : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _CartaoAviso extends ConsumerWidget {
  const _CartaoAviso();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aviso = ref.watch(avisoPrivacidadeProvider);
    return Card(
      child: ExpansionTile(
        key: const Key('privacidade_aviso'),
        leading: const Icon(Icons.policy_outlined),
        title: const Text('Aviso de privacidade'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          aviso.when(
            data: (a) => AvisoPrivacidadeView(aviso: a),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => const Text('Não foi possível carregar o aviso.'),
          ),
        ],
      ),
    );
  }
}

/// A versão do aviso vem como data ISO (2026-12-03); exibe dd/MM/yyyy.
String _dataVersao(String? v) {
  if (v == null) return '';
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(v);
  return m == null ? v : '${m[3]}/${m[2]}/${m[1]}';
}
