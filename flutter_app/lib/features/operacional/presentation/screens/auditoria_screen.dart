import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/features/relatorios/data/relatorio_arquivo_service.dart';
import 'package:egranja_flutter/features/sanidade/presentation/widgets/seletores.dart';

import '../../data/operacional_api.dart';
import '../providers/operacional_providers.dart';
import '../widgets/op_widgets.dart';
import 'nfe_screen.dart' show registrosLotesProvider;

/// Compartilha o PDF (substituível nos testes).
final compartilharAuditoriaProvider = Provider<CompartilharArquivo>((ref) => compartilharComSharePlus);

/// PDF de auditoria sanitária (L12) por granja ou por lote: vacinas,
/// medicamentos e carência, biosseguridade, cloro, pragas, visitantes
/// (documento mascarado) e mortalidade.
class AuditoriaScreen extends StatelessWidget {
  const AuditoriaScreen({super.key, this.granjaId});

  final String? granjaId;

  @override
  Widget build(BuildContext context) {
    return ComGranjaSelecionada(
      granjaId: granjaId,
      icone: Icons.fact_check_outlined,
      builder: (context, id) => AuditoriaConteudo(key: ValueKey(id), granjaId: id),
    );
  }
}

class AuditoriaConteudo extends ConsumerStatefulWidget {
  const AuditoriaConteudo({super.key, required this.granjaId});

  final String granjaId;

  @override
  ConsumerState<AuditoriaConteudo> createState() => _AuditoriaState();
}

class _AuditoriaState extends ConsumerState<AuditoriaConteudo> {
  String? _gerando;

  Future<void> _gerar(String chave, String path, String nome) async {
    setState(() => _gerando = chave);
    try {
      final bytes = await ref.read(operacionalApiProvider).baixarPdf(path);
      final arq = ArquivoRelatorio(bytes: bytes, nome: nome, mimeType: 'application/pdf');
      if (!arq.pareceSerPdf) {
        throw const FormatException('O arquivo recebido não é um PDF.');
      }
      await ref.read(compartilharAuditoriaProvider)(arq, texto: 'Auditoria sanitária - eGranja');
    } catch (e) {
      if (mounted) mostrarSnack(context, e is FormatException ? e.message : mensagemErro(e), erro: true);
    } finally {
      if (mounted) setState(() => _gerando = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final galpoes = ref.watch(galpoesLocaisProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    final nomes = {for (final g in galpoes.where((g) => g['granja_id'] == widget.granjaId)) '${g['id']}': '${g['nome']}'};
    final lotes = (ref.watch(registrosLotesProvider).valueOrNull ?? const <Map<String, dynamic>>[])
        .where((l) => nomes.containsKey('${l['galpao_id']}'))
        .toList()
      ..sort((a, b) => '${b['data_alojamento']}'.compareTo('${a['data_alojamento']}'));
    return ListView(padding: const EdgeInsets.all(16), children: [
      SecaoCard(
        titulo: 'Da granja inteira',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Reúne os registros sanitários de todos os lotes da granja.'),
          const SizedBox(height: 12),
          OpBotao(
            key: const Key('auditoria_granja'),
            rotulo: 'Gerar PDF da granja',
            icone: Icons.picture_as_pdf_outlined,
            carregando: _gerando == 'granja',
            onPressed: () => _gerar('granja', '/granjas/${widget.granjaId}/auditoria-sanitaria.pdf', 'auditoria-sanitaria-granja.pdf'),
          ),
        ]),
      ),
      SecaoCard(
        titulo: 'De um lote',
        child: lotes.isEmpty
            ? const Text('Nenhum lote da granja no aparelho.')
            : Column(children: [
                for (final l in lotes)
                  ListTile(
                    key: Key('auditoria_lote_${l['id']}'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 56,
                    title: Text('${nomes['${l['galpao_id']}']} - alojado em ${fmtData(l['data_alojamento'])}'),
                    subtitle: Text(l['status'] == 'ativo' ? 'Lote ativo' : 'Lote finalizado'),
                    trailing: _gerando == '${l['id']}'
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.picture_as_pdf_outlined),
                    onTap: _gerando != null
                        ? null
                        : () => _gerar('${l['id']}', '/lotes/${l['id']}/auditoria-sanitaria.pdf', 'auditoria-sanitaria-lote.pdf'),
                  ),
              ]),
      ),
    ]);
  }
}
