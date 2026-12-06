import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/error/exceptions.dart';

/// Leituras da balança automática (sensor IoT `peso`) do galpão no dia.
///
/// Vem de `GET /galpoes/{id}/iot/balanca?de=&ate=` (pesos já em gramas).
/// Precisa de internet: as leituras chegam ao servidor pelo gateway da
/// granja e não são sincronizadas para o aparelho.
class LeiturasBalanca {
  const LeiturasBalanca({
    required this.temBalanca,
    this.status,
    this.ultimaLeituraEm,
    this.pesosG = const [],
    this.horarios = const [],
    this.truncado = false,
  });

  /// Há sensor de peso cadastrado no galpão.
  final bool temBalanca;

  /// online / offline / desconhecido.
  final String? status;
  final DateTime? ultimaLeituraEm;

  /// Cada leitura vale uma ave (g), da mais antiga para a mais nova.
  final List<double> pesosG;
  final List<DateTime> horarios;
  final bool truncado;

  factory LeiturasBalanca.fromJson(Map<String, dynamic> json) {
    final sensor = json['sensor'] as Map<String, dynamic>?;
    final leituras = (json['leituras'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    return LeiturasBalanca(
      temBalanca: sensor != null,
      status: sensor?['status'] as String?,
      ultimaLeituraEm:
          DateTime.tryParse(sensor?['ultima_leitura_em'] as String? ?? '')?.toLocal(),
      pesosG: [for (final l in leituras) (l['peso_g'] as num).toDouble()],
      horarios: [
        for (final l in leituras)
          DateTime.tryParse(l['timestamp'] as String? ?? '')?.toLocal() ??
              DateTime.now(),
      ],
      truncado: json['truncado'] as bool? ?? false,
    );
  }
}

/// Resultado da consulta: leituras, sem conexão ou erro.
sealed class ConsultaBalanca {
  const ConsultaBalanca();
}

class BalancaOk extends ConsultaBalanca {
  const BalancaOk(this.leituras);
  final LeiturasBalanca leituras;
}

class BalancaSemConexao extends ConsultaBalanca {
  const BalancaSemConexao();
}

class BalancaErro extends ConsultaBalanca {
  const BalancaErro(this.mensagem);
  final String mensagem;
}

/// Parâmetro: (galpaoId, dia). O dia vai de 00:00 a 24:00 no fuso do aparelho.
typedef BalancaDia = ({String galpaoId, DateTime dia});

final leiturasBalancaProvider = FutureProvider.autoDispose
    .family<ConsultaBalanca, BalancaDia>((ref, p) async {
  final inicio = DateTime(p.dia.year, p.dia.month, p.dia.day);
  final fim = inicio.add(const Duration(days: 1));
  try {
    final r = await ref.watch(apiClientProvider).apiGet<LeiturasBalanca>(
      '/galpoes/${p.galpaoId}/iot/balanca',
      queryParams: {
        'de': '${inicio.toUtc().toIso8601String().split('.').first}Z',
        'ate': '${fim.toUtc().toIso8601String().split('.').first}Z',
      },
      fromJson: (json) =>
          LeiturasBalanca.fromJson(json as Map<String, dynamic>),
    );
    return BalancaOk(r.data);
  } on NetworkException {
    return const BalancaSemConexao();
  } on ServerException catch (e) {
    return BalancaErro(e.message);
  } catch (_) {
    return const BalancaErro('Não foi possível carregar as leituras da balança.');
  }
});
