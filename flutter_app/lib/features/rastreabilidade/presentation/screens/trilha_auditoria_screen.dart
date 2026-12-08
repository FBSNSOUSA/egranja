import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../domain/trilha_models.dart';
import '../providers/trilha_provider.dart';

String _erro(Object e) {
  if (e is ServerException) return e.message;
  if (e is NetworkException) return e.message;
  return 'Erro inesperado. Tente novamente.';
}

/// Trilha de auditoria do lote: verificacao real, certificado honesto e elos.
class TrilhaAuditoriaScreen extends StatelessWidget {
  const TrilhaAuditoriaScreen({super.key, this.loteId});

  final String? loteId;

  @override
  Widget build(BuildContext context) {
    return ComLoteSelecionado(
      loteId: loteId,
      icone: Icons.fact_check_outlined,
      builder: (context, id) => TrilhaConteudo(key: ValueKey(id), loteId: id),
    );
  }
}

/// Conteudo da tela para um lote ja escolhido.
class TrilhaConteudo extends ConsumerStatefulWidget {
  const TrilhaConteudo({super.key, required this.loteId});

  final String loteId;

  @override
  ConsumerState<TrilhaConteudo> createState() => _TrilhaConteudoState();
}

class _TrilhaConteudoState extends ConsumerState<TrilhaConteudo> {
  TrilhaVerificacao? _verificacao;
  bool _verificando = false;
  String? _erroVerificacao;

  Future<void> _verificar() async {
    setState(() {
      _verificando = true;
      _erroVerificacao = null;
    });
    try {
      final v = await ref.read(trilhaApiProvider).verificar(widget.loteId);
      ref.invalidate(trilhaCertificadoProvider(widget.loteId));
      if (mounted) setState(() => _verificacao = v);
    } catch (e) {
      if (mounted) setState(() => _erroVerificacao = _erro(e));
    } finally {
      if (mounted) setState(() => _verificando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cadeia = ref.watch(trilhaCadeiaProvider(widget.loteId));
    final cert = ref.watch(trilhaCertificadoProvider(widget.loteId));
    final theme = Theme.of(context);

    return cadeia.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => AppErrorWidget(
        message: _erro(e),
        onRetry: () => ref.invalidate(trilhaCadeiaProvider(widget.loteId)),
      ),
      data: (c) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Trilha de auditoria',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    'Cada registro do lote fica ligado ao anterior por um código de conferência. '
                    'A verificação confere todos eles.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  _SituacaoTrilha(integra: _verificacao?.integra ?? c.integra, total: c.totalElos),
                  const SizedBox(height: 12),
                  Semantics(
                    button: true,
                    label: 'Verificar a integridade da trilha agora',
                    child: FilledButton.icon(
                      key: const Key('trilha_verificar'),
                      onPressed: _verificando ? null : _verificar,
                      icon: _verificando
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.verified_outlined),
                      label: const Text('Verificar agora'),
                    ),
                  ),
                  if (_erroVerificacao != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_erroVerificacao!,
                          key: const Key('trilha_erro'),
                          style: TextStyle(color: AppColors.danger)),
                    ),
                  if (_verificacao != null) _ResultadoVerificacao(v: _verificacao!),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          cert.when(
            loading: () => const SizedBox.shrink(),
            error: (_, _) => const SizedBox.shrink(),
            data: (c) => c == null ? const SizedBox.shrink() : _CertificadoCard(c: c),
          ),
          const SizedBox(height: 12),
          Text('Registros (${c.cadeia.length})',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (c.cadeia.isEmpty)
            const Text('Nenhum evento registrado.', key: Key('trilha_vazia'))
          else
            for (final e in c.cadeia)
              Card(
                child: ListTile(
                  key: Key('elo_${e.seq}'),
                  leading: CircleAvatar(child: Text('${e.seq}')),
                  title: Text(_rotuloEvento(e.evento)),
                  subtitle: Text(
                      '${e.criadoEm == null ? '-' : DateFormat('dd/MM/yyyy HH:mm').format(e.criadoEm!.toLocal())} · código de verificação ${e.hashCurto}'),
                ),
              ),
        ],
      ),
    );
  }
}

class _SituacaoTrilha extends StatelessWidget {
  const _SituacaoTrilha({required this.integra, required this.total});

  final bool integra;
  final int total;

  @override
  Widget build(BuildContext context) {
    final cor = integra ? AppColors.success : AppColors.danger;
    return Container(
      key: Key(integra ? 'trilha_integra' : 'trilha_comprometida'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: integra ? AppColors.successLight : AppColors.dangerLight,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(children: [
        Icon(integra ? Icons.verified_outlined : Icons.error_outline, color: cor),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            integra
                ? 'Íntegra: ${total == 1 ? '1 registro conferido' : '$total registros conferidos'}'
                : 'Integridade comprometida: algum registro foi alterado',
            style: TextStyle(fontWeight: FontWeight.w600, color: cor),
          ),
        ),
      ]),
    );
  }
}

class _ResultadoVerificacao extends StatelessWidget {
  const _ResultadoVerificacao({required this.v});

  final TrilhaVerificacao v;

  @override
  Widget build(BuildContext context) {
    final quando = v.verificadoEm == null
        ? ''
        : ' em ${DateFormat('dd/MM/yyyy HH:mm').format(v.verificadoEm!.toLocal())}';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Verificado$quando', key: const Key('trilha_verificado_em')),
          for (final p in v.problemas)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Registro ${p.seq} (${_rotuloEvento(p.evento)}): ${p.mensagem}',
                  key: Key('problema_${p.seq}_${p.codigo}'),
                  style: TextStyle(color: AppColors.danger)),
            ),
        ],
      ),
    );
  }
}

class _CertificadoCard extends StatelessWidget {
  const _CertificadoCard({required this.c});

  final CertificadoTrilha c;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('trilha_certificado'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Certificado da trilha',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('${c.totalEventos == 1 ? '1 evento' : '${c.totalEventos} eventos'} · âncora externa: '
                '${c.ancoraExterna ? 'sim' : 'não'}'),
            const SizedBox(height: 8),
            Text('O que a trilha garante',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold)),
            for (final g in c.garantias)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.check_circle_outline, size: 16, color: AppColors.success),
                  const SizedBox(width: 6),
                  Expanded(child: Text(g)),
                ]),
              ),
            const SizedBox(height: 8),
            Text('O que ela não garante',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold)),
            for (final l in c.limitacoes)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.info_outline, size: 16, color: AppColors.warning),
                  const SizedBox(width: 6),
                  Expanded(child: Text(l)),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

/// Nome do evento legível: "alojamento" -> "Alojamento".
String _rotuloEvento(String e) {
  final t = e.replaceAll('_', ' ').trim();
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}
