import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/providers.dart';

/// Imagem de uma mídia guardada pelo `midia_id` (foto do checklist, da granja
/// ou de perfil). A URL pré-assinada é pedida na hora (`GET /midias/{id}`),
/// porque expira em 15 min. [previewUrl] mostra a foto recém-enviada sem
/// nova consulta.
class MidiaImage extends ConsumerWidget {
  final String? midiaId;
  final String? previewUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget? placeholder;

  const MidiaImage({
    super.key,
    required this.midiaId,
    this.previewUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
  });

  Widget _vazio() =>
      placeholder ??
      SizedBox(
        width: width,
        height: height,
        child: const Icon(Icons.image_not_supported_outlined),
      );

  Widget _rede(String url) => Image.network(
        url,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _vazio(),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (previewUrl != null && previewUrl!.isNotEmpty) return _rede(previewUrl!);
    final id = midiaId;
    if (id == null || id.isEmpty) return _vazio();
    return ref.watch(midiaUrlProvider(id)).when(
          data: (url) => url.isEmpty ? _vazio() : _rede(url),
          loading: () => SizedBox(
            width: width,
            height: height,
            child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          error: (_, _) => _vazio(),
        );
  }
}
