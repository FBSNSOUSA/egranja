import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/auth/secure_storage_native.dart'
    if (dart.library.js_interop) 'package:egranja_flutter/core/auth/secure_storage_web.dart'
    as platform_storage;

/// O que o usuário já viu pela primeira vez neste aparelho (D143): o tour de
/// boas-vindas e as dicas dos formulários do dia a dia.
///
/// Guardado no mesmo armazenamento local do app (Keystore no celular,
/// localStorage na web), numa chave só, como lista de marcas. Sobrevive ao
/// logout: quem já viu o tour não o vê de novo a cada entrada.
class PrimeiroUsoStore {
  static const _chave = 'granjex_primeiro_uso';

  Future<Set<String>> _ler() async {
    final s = await platform_storage.read(key: _chave);
    if (s == null || s.isEmpty) return <String>{};
    return {for (final v in jsonDecode(s) as List<dynamic>) v.toString()};
  }

  /// `true` se [marca] já foi vista. Sem acesso ao armazenamento (teste sem
  /// plugin, aparelho com problema) responde `true`: melhor não mostrar a
  /// dica do que mostrá-la toda vez.
  Future<bool> visto(String marca) async {
    try {
      return (await _ler()).contains(marca);
    } catch (e) {
      debugPrint('[PrimeiroUso] Erro ao ler: $e');
      return true;
    }
  }

  Future<void> marcar(String marca) async {
    try {
      final atual = await _ler()
        ..add(marca);
      await platform_storage.write(key: _chave, value: jsonEncode(atual.toList()));
    } catch (e) {
      debugPrint('[PrimeiroUso] Erro ao salvar: $e');
    }
  }

  /// Esquece tudo: o tour e as dicas voltam a aparecer ("Rever o tour").
  Future<void> reiniciar() async {
    try {
      await platform_storage.delete(key: _chave);
    } catch (e) {
      debugPrint('[PrimeiroUso] Erro ao limpar: $e');
    }
  }
}

/// Marcas conhecidas.
abstract final class MarcaPrimeiroUso {
  static const tour = 'tour';
  static const dicaRacao = 'dica_racao';
  static const dicaPesagem = 'dica_pesagem';
  static const dicaMortalidade = 'dica_mortalidade';
}

/// Armazenamento em memória (testes e prints).
class PrimeiroUsoEmMemoria extends PrimeiroUsoStore {
  PrimeiroUsoEmMemoria([Set<String>? vistos]) : vistos = vistos ?? <String>{};

  final Set<String> vistos;

  @override
  Future<bool> visto(String marca) async => vistos.contains(marca);

  @override
  Future<void> marcar(String marca) async => vistos.add(marca);

  @override
  Future<void> reiniciar() async => vistos.clear();
}

final primeiroUsoStoreProvider = Provider<PrimeiroUsoStore>((_) => PrimeiroUsoStore());
