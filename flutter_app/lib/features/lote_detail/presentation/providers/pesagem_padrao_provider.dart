import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/auth/secure_storage_native.dart'
    if (dart.library.js_interop) 'package:egranja_flutter/core/auth/secure_storage_web.dart'
    as platform_storage;

/// Padrão da pesagem por lote: a tara (caixa ou gaiola) e quantas aves vão em
/// cada pesagem. Informado uma vez, vale para as próximas pesagens de qualquer
/// lote, até o produtor trocar. Fica no aparelho.
@immutable
class PesagemPadrao {
  const PesagemPadrao({this.taraG = 0, this.avesPorPesagem = 0});

  /// Tara em gramas (0 = sem tara).
  final double taraG;

  /// Aves em cada pesagem (0 = não informado).
  final int avesPorPesagem;

  static const vazio = PesagemPadrao();

  Map<String, Object> toJson() =>
      {'tara_g': taraG, 'aves_por_pesagem': avesPorPesagem};

  factory PesagemPadrao.fromJson(Map<String, dynamic> j) => PesagemPadrao(
        taraG: (j['tara_g'] as num?)?.toDouble() ?? 0,
        avesPorPesagem: (j['aves_por_pesagem'] as num?)?.toInt() ?? 0,
      );

  @override
  bool operator ==(Object other) =>
      other is PesagemPadrao &&
      other.taraG == taraG &&
      other.avesPorPesagem == avesPorPesagem;

  @override
  int get hashCode => Object.hash(taraG, avesPorPesagem);
}

/// Onde o padrão é guardado (trocável nos testes).
class PesagemPadraoStore {
  static const _chave = 'granjex_pesagem_padrao';

  Future<PesagemPadrao> ler() async {
    try {
      final s = await platform_storage.read(key: _chave);
      if (s == null || s.isEmpty) return PesagemPadrao.vazio;
      return PesagemPadrao.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('[PesagemPadrao] Erro ao ler: $e');
      return PesagemPadrao.vazio;
    }
  }

  Future<void> salvar(PesagemPadrao p) async {
    try {
      await platform_storage.write(key: _chave, value: jsonEncode(p.toJson()));
    } catch (e) {
      debugPrint('[PesagemPadrao] Erro ao salvar: $e');
    }
  }
}

final pesagemPadraoStoreProvider =
    Provider<PesagemPadraoStore>((_) => PesagemPadraoStore());
