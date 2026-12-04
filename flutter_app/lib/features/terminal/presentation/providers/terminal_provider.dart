import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/features/auth/presentation/providers/auth_provider.dart';

import '../../data/terminal_api.dart';

final terminalApiProvider = Provider<TerminalApi>((ref) {
  return TerminalApi(storage: ref.watch(secureStorageProvider));
});

/// Chave do dispositivo guardada no tablet (`null` = tablet não configurado).
final terminalChaveProvider = FutureProvider.autoDispose<String?>((ref) {
  return ref.watch(secureStorageProvider).getTerminalKey();
});

/// Operadores com PIN neste galpão.
final terminalOperadoresProvider = FutureProvider.autoDispose.family<List<OperadorTerminal>, String>((ref, chave) {
  return ref.watch(terminalApiProvider).operadores(chave);
});

/// Contexto do terminal: galpão, lote ativo e operador. Com rede vem do
/// servidor e fica guardado; sem rede usa o último guardado.
final terminalContextoProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  ref.scopeToUser();
  final storage = ref.watch(secureStorageProvider);
  try {
    final r = await ref.watch(apiClientProvider).apiGet<Map<String, dynamic>>(
          '/terminal/contexto',
          fromJson: (j) => ((j as Map?) ?? const {}).cast<String, dynamic>(),
        );
    await storage.saveTerminalContext(jsonEncode(r.data));
    return r.data;
  } catch (_) {
    final guardado = await storage.getTerminalContext();
    if (guardado == null || guardado.isEmpty) return null;
    return (jsonDecode(guardado) as Map).cast<String, dynamic>();
  }
});
