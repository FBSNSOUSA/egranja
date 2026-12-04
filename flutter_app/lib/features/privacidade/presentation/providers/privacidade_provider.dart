import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';

import '../../data/privacidade_api.dart';
import '../../domain/privacidade_models.dart';

/// API de privacidade.
final privacidadeApiProvider = Provider<PrivacidadeApi>((ref) {
  return PrivacidadeApi(ref.watch(apiClientProvider));
});

/// Aviso de privacidade vigente (publico, usado tambem no cadastro).
final avisoPrivacidadeProvider =
    FutureProvider.autoDispose<AvisoPrivacidade>((ref) {
  return ref.watch(privacidadeApiProvider).fetchAviso();
});

/// Aceite e consentimentos do usuario logado.
final privacidadeStatusProvider =
    FutureProvider.autoDispose<PrivacidadeStatus>((ref) {
  ref.scopeToUser();
  return ref.watch(privacidadeApiProvider).fetchStatus();
});
