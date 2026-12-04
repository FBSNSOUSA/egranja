import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/features/whatsapp/data/whatsapp_repository.dart';
import 'package:egranja_flutter/features/whatsapp/domain/whatsapp_entities.dart';

final whatsappRepositoryProvider = Provider.autoDispose<WhatsappRepository>(
  (ref) => WhatsappRepository(ref.watch(apiClientProvider)),
);

/// Abre um link externo (substituível nos testes).
typedef AbrirLink = Future<bool> Function(Uri uri);

final abrirLinkProvider = Provider<AbrirLink>(
  (ref) => (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

final whatsappCloudProvider = FutureProvider.autoDispose<bool>((ref) {
  ref.cacheForScreen();
  return ref.watch(whatsappRepositoryProvider).cloudHabilitada();
});

final destinatariosWAProvider =
    FutureProvider.autoDispose.family<List<DestinatarioWA>, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(whatsappRepositoryProvider).destinatarios(loteId);
});

final historicoWAProvider =
    FutureProvider.autoDispose.family<List<HistoricoWA>, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(whatsappRepositoryProvider).historico(loteId);
});

/// Chave da prévia: lote, tipo e registro de referência.
class PreviaWAArgs {
  final String loteId;
  final String tipo;
  final String? refId;
  final String? data;

  const PreviaWAArgs(this.loteId, this.tipo, {this.refId, this.data});

  @override
  bool operator ==(Object other) =>
      other is PreviaWAArgs &&
      other.loteId == loteId &&
      other.tipo == tipo &&
      other.refId == refId &&
      other.data == data;

  @override
  int get hashCode => Object.hash(loteId, tipo, refId, data);
}

final previaWAProvider =
    FutureProvider.autoDispose.family<MensagemWA, PreviaWAArgs>((ref, a) {
  ref.scopeToUser();
  return ref
      .watch(whatsappRepositoryProvider)
      .previa(a.loteId, a.tipo, refId: a.refId, data: a.data);
});
