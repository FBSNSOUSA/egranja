import 'package:egranja_flutter/core/utils/number_utils.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:egranja_flutter/core/config/app_config.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/router/route_names.dart';
import 'package:egranja_flutter/core/theme/app_colors.dart';
import 'package:egranja_flutter/core/utils/media_upload_helper.dart';
import 'package:egranja_flutter/core/widgets/error_widget.dart' as ew;
import 'package:egranja_flutter/core/widgets/loading_skeleton.dart'
    show SkeletonList;
import 'package:egranja_flutter/core/widgets/midia_image.dart';
import 'package:egranja_flutter/features/granja/domain/entities/granja.dart';
import 'package:egranja_flutter/features/granja/presentation/providers/granja_provider.dart';

/// Tela de detalhes de uma granja.
///
/// Exibe informacoes da granja, lista de galpoes e resumo de lotes ativos.
class GranjaDetailScreen extends ConsumerWidget {
  const GranjaDetailScreen({super.key, required this.granjaId});

  final String granjaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final granjaAsync = ref.watch(granjaDetailProvider(granjaId));

    return granjaAsync.when(
      loading: () => const SkeletonList(itemCount: 4),
      error: (error, _) => ew.AppErrorWidget(
        message: mensagemDoErro(error),
        onRetry: () => ref.invalidate(granjaDetailProvider(granjaId)),
      ),
      data: (granja) => _GranjaDetailContent(granja: granja),
    );
  }
}

class _GranjaDetailContent extends StatelessWidget {
  const _GranjaDetailContent({required this.granja});

  final Granja granja;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Cabecalho ────────────────────────────────────────────────
          Card(
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withAlpha(20),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.agriculture,
                          color: AppColors.primary,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              granja.nome,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (granja.enderecoFormatado.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.location_on_outlined,
                                    size: 16,
                                    color: AppColors.gray500,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      granja.enderecoFormatado,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(color: AppColors.gray600),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // Indicadores
                  Row(
                    children: [
                      Expanded(
                        child: _InfoTile(
                          label: 'Galpões',
                          value: '${granja.totalGalpaos}',
                          icon: Icons.warehouse_outlined,
                        ),
                      ),
                      Expanded(
                        child: _InfoTile(
                          label: 'Lotes ativos',
                          value: '${granja.totalLotesAtivos}',
                          icon: Icons.inventory_2_outlined,
                        ),
                      ),
                      Expanded(
                        child: _InfoTile(
                          label: 'Permissão',
                          value: _formatPermissao(granja.permissao),
                          icon: Icons.security_outlined,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // ── Localizacao ─────────────────────────────────────────────
          Card(
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Localização',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (granja.temLocalizacao)
                    Container(
                      height: 160,
                      decoration: BoxDecoration(
                        color: AppColors.gray100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.gray300,
                          style: BorderStyle.solid,
                        ),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.map_outlined,
                              size: 32,
                              color: AppColors.gray400,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${NumberUtils.formatDecimal(granja.latitude!, 4)}, ${NumberUtils.formatDecimal(granja.longitude!, 4)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.gray600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Container(
                      height: 100,
                      decoration: BoxDecoration(
                        color: AppColors.gray100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.gray300,
                          style: BorderStyle.solid,
                        ),
                      ),
                      child: const Center(
                        child: Text(
                          'Localização não informada',
                          style: TextStyle(color: AppColors.gray500),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // ── Acoes rapidas ───────────────────────────────────────────
          Card(
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.warehouse_outlined,
                      color: AppColors.primary),
                  title: const Text('Ver galpões'),
                  subtitle:
                      Text('${granja.totalGalpaos} galpões nesta granja'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.goNamed(RouteNames.mapaGalpoes),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('tile_novo_galpao'),
                  leading: const Icon(Icons.add_business_outlined,
                      color: AppColors.primary),
                  title: const Text('Novo galpão'),
                  subtitle: const Text('Cadastrar um aviário nesta granja'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.pushNamed(
                    RouteNames.galpaoForm,
                    pathParameters: {'granjaId': granja.id},
                  ),
                ),
                // D141: IA de campo (Beta) só com IA_CAMPO=true.
                if (AppConfig.iaCampo) ...[
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('tile_ia_campo_config'),
                    leading: const Icon(Icons.auto_awesome,
                        color: AppColors.primary),
                    title: const Text('IA de campo (Beta)'),
                    subtitle: const Text('Ligar cama, peso e som'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.pushNamed(
                      RouteNames.iaCampoConfig,
                      pathParameters: {'granjaId': granja.id},
                    ),
                  ),
                ],
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.edit_outlined,
                      color: AppColors.secondary),
                  title: const Text('Editar granja'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.goNamed(
                    RouteNames.granjaFormEdit,
                    pathParameters: {'granjaId': granja.id},
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatPermissao(String? permissao) {
    switch (permissao) {
      case 'proprietario':
        return 'Proprietário';
      case 'editor':
        return 'Editor';
      case 'visualizador':
        return 'Só consulta';
      case 'operador':
        return 'Operador';
      case 'tecnico':
        return 'Técnico';
      default:
        return permissao ?? '-';
    }
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, color: AppColors.gray500, size: 20),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.gray800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.gray500,
          ),
        ),
      ],
    );
  }
}

/// Foto da granja (midia contexto granja). Quem pode editar a granja troca a
/// foto; o app guarda so o midia_id e pede a URL na hora (expira em 15 min).
class _FotoGranja extends ConsumerStatefulWidget {
  const _FotoGranja({required this.granja});

  final Granja granja;

  @override
  ConsumerState<_FotoGranja> createState() => _FotoGranjaState();
}

class _FotoGranjaState extends ConsumerState<_FotoGranja> {
  String? _midiaId;
  String? _preview;
  bool _enviando = false;

  bool get _podeEditar => widget.granja.permissao == 'proprietario' || widget.granja.permissao == 'editor';

  @override
  void initState() {
    super.initState();
    _midiaId = widget.granja.fotoMidiaId;
  }

  Future<void> _trocar() async {
    final xFile = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, maxHeight: 1280, imageQuality: 80);
    if (xFile == null || !mounted) return;
    setState(() => _enviando = true);
    try {
      final helper = ref.read(mediaUploadHelperProvider);
      final midia = await helper.enviarXFile(xFile, granjaId: widget.granja.id, contexto: MidiaContexto.granja);
      await helper.definirFotoGranja(widget.granja.id, midia.id);
      if (!mounted) return;
      setState(() {
        _midiaId = midia.id;
        _preview = midia.url;
      });
      ref.invalidate(granjaDetailProvider(widget.granja.id));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível enviar a foto. Tente novamente.')),
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final temFoto = (_midiaId != null && _midiaId!.isNotEmpty) || _preview != null;
    if (!temFoto && !_podeEditar) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 160,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (temFoto)
              MidiaImage(midiaId: _midiaId, previewUrl: _preview)
            else
              Container(
                color: AppColors.primary.withAlpha(20),
                child: const Icon(Icons.add_a_photo_outlined, color: AppColors.primary, size: 40),
              ),
            if (_enviando) const Center(child: CircularProgressIndicator()),
            if (_podeEditar)
              Positioned(
                right: 8,
                bottom: 8,
                child: Semantics(
                  button: true,
                  label: 'Trocar foto da granja',
                  child: FilledButton.icon(
                    key: const Key('granja_trocar_foto'),
                    onPressed: _enviando ? null : _trocar,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: Text(temFoto ? 'Trocar foto' : 'Adicionar foto'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
