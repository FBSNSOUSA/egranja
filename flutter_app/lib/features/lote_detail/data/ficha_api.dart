import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/network/api_client.dart';

/// Relatórios da ficha do lote, página 2 (Onda B1): balanço de ração (D112),
/// pesagem programada × realizada (D115, D116) e os dados da ficha do lote
/// (perfil de pesagem e início da ração final).

double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;
double? _dn(dynamic v) => (v as num?)?.toDouble();
int? _in(dynamic v) => (v as num?)?.toInt();

/// Linha de movimento de ração na ficha (recebida, entre criadores).
class MovimentoFicha {
  final String id;
  final String data;
  final String movimento;
  final String? nfNumero;
  final String? tipoRacao;
  final String? parceiro;
  final double pesoKg;

  const MovimentoFicha({
    required this.id,
    required this.data,
    required this.movimento,
    this.nfNumero,
    this.tipoRacao,
    this.parceiro,
    required this.pesoKg,
  });

  factory MovimentoFicha.fromJson(Map<String, dynamic> j) => MovimentoFicha(
        id: j['id'] as String? ?? '',
        data: j['data'] as String? ?? '',
        movimento: j['movimento'] as String? ?? '',
        nfNumero: j['nf_numero'] as String?,
        tipoRacao: j['tipo_racao'] as String?,
        parceiro: j['parceiro'] as String?,
        pesoKg: _d(j['peso_kg']),
      );
}

List<MovimentoFicha> _movs(dynamic v) =>
    ((v as List<dynamic>?) ?? const []).map((e) => MovimentoFicha.fromJson(e as Map<String, dynamic>)).toList();

/// Balanço de ração no formato da ficha (GET /lotes/:id/racao/balanco).
class BalancoRacao {
  final int frangosConsumoProprio;
  final double sobraLoteAnteriorKg;
  final double recebidoFabricaKg;
  final double recebidoCriadoresKg;
  final double totalRecebidoKg;
  final double transferidoCriadoresKg;
  final double totalConsumidoKg;

  /// `estoque` (entradas − sobra) ou `registros_diarios`.
  final String consumoFonte;
  final double consumoRegistradoKg;
  final double? sobraDesteLoteKg;
  final double saldoAtualKg;
  final String? dataInicioRacaoFinal;

  /// `informada` ou `derivada` (primeiro recebimento de ração final).
  final String? dataInicioRacaoFinalFonte;
  final List<MovimentoFicha> recebimentos;
  final List<MovimentoFicha> recebidosCriadores;
  final List<MovimentoFicha> transferidosCriadores;

  const BalancoRacao({
    this.frangosConsumoProprio = 0,
    this.sobraLoteAnteriorKg = 0,
    this.recebidoFabricaKg = 0,
    this.recebidoCriadoresKg = 0,
    this.totalRecebidoKg = 0,
    this.transferidoCriadoresKg = 0,
    this.totalConsumidoKg = 0,
    this.consumoFonte = 'estoque',
    this.consumoRegistradoKg = 0,
    this.sobraDesteLoteKg,
    this.saldoAtualKg = 0,
    this.dataInicioRacaoFinal,
    this.dataInicioRacaoFinalFonte,
    this.recebimentos = const [],
    this.recebidosCriadores = const [],
    this.transferidosCriadores = const [],
  });

  factory BalancoRacao.fromJson(Map<String, dynamic> j) => BalancoRacao(
        frangosConsumoProprio: _in(j['frangos_consumo_proprio']) ?? 0,
        sobraLoteAnteriorKg: _d(j['sobra_lote_anterior_kg']),
        recebidoFabricaKg: _d(j['recebido_fabrica_kg']),
        recebidoCriadoresKg: _d(j['recebido_criadores_kg']),
        totalRecebidoKg: _d(j['total_recebido_kg']),
        transferidoCriadoresKg: _d(j['transferido_criadores_kg']),
        totalConsumidoKg: _d(j['total_consumido_kg']),
        consumoFonte: j['consumo_fonte'] as String? ?? 'estoque',
        consumoRegistradoKg: _d(j['consumo_registrado_kg']),
        sobraDesteLoteKg: _dn(j['sobra_deste_lote_kg']),
        saldoAtualKg: _d(j['saldo_atual_kg']),
        dataInicioRacaoFinal: j['data_inicio_racao_final'] as String?,
        dataInicioRacaoFinalFonte: j['data_inicio_racao_final_fonte'] as String?,
        recebimentos: _movs(j['recebimentos']),
        recebidosCriadores: _movs(j['recebidos_criadores']),
        transferidosCriadores: _movs(j['transferidos_criadores']),
      );
}

/// Linha do plano de pesagem (planejado × realizado).
class LinhaPlanoPesagem {
  final int idadeProgramada;
  final String dataPrevista;

  /// realizada | hoje | pendente | atrasada
  final String situacao;

  /// informada | sugerida (pesagem sem idade programada, até 3 dias)
  final String? vinculo;
  final String? pesagemId;
  final String? dataReal;
  final int? idadeReal;
  final int? aves;
  final double? pesoMedioG;
  final double? pesoPadraoG;
  final double? ca;

  /// consumo_diario | estoque
  final String? caFonte;

  const LinhaPlanoPesagem({
    required this.idadeProgramada,
    required this.dataPrevista,
    required this.situacao,
    this.vinculo,
    this.pesagemId,
    this.dataReal,
    this.idadeReal,
    this.aves,
    this.pesoMedioG,
    this.pesoPadraoG,
    this.ca,
    this.caFonte,
  });

  factory LinhaPlanoPesagem.fromJson(Map<String, dynamic> j) => LinhaPlanoPesagem(
        idadeProgramada: _in(j['idade_programada']) ?? 0,
        dataPrevista: j['data_prevista'] as String? ?? '',
        situacao: j['situacao'] as String? ?? 'pendente',
        vinculo: j['vinculo'] as String?,
        pesagemId: j['pesagem_id'] as String?,
        dataReal: j['data_real'] as String?,
        idadeReal: _in(j['idade_real']),
        aves: _in(j['aves']),
        pesoMedioG: _dn(j['peso_medio_g']),
        pesoPadraoG: _dn(j['peso_padrao_g']),
        ca: _dn(j['ca']),
        caFonte: j['ca_fonte'] as String?,
      );
}

/// Pesagem programada × realizada (GET /lotes/:id/relatorio/pesagem-programada).
class PlanoPesagem {
  final String perfil;

  /// informado | derivado (pela data prevista de abate)
  final String perfilFonte;
  final List<LinhaPlanoPesagem> linhas;
  final List<LinhaPlanoPesagem> extras;

  const PlanoPesagem({required this.perfil, required this.perfilFonte, this.linhas = const [], this.extras = const []});

  factory PlanoPesagem.fromJson(Map<String, dynamic> j) {
    List<LinhaPlanoPesagem> l(dynamic v) =>
        ((v as List<dynamic>?) ?? const []).map((e) => LinhaPlanoPesagem.fromJson(e as Map<String, dynamic>)).toList();
    return PlanoPesagem(
      perfil: j['perfil'] as String? ?? 'pesado',
      perfilFonte: j['perfil_fonte'] as String? ?? 'derivado',
      linhas: l(j['linhas']),
      extras: l(j['extras']),
    );
  }
}

class FichaApi {
  final ApiClient _api;

  FichaApi(this._api);

  Future<BalancoRacao> balanco(String loteId) async {
    final r = await _api.apiGet<BalancoRacao>('/lotes/$loteId/racao/balanco',
        fromJson: (j) => BalancoRacao.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  Future<PlanoPesagem> planoPesagem(String loteId) async {
    final r = await _api.apiGet<PlanoPesagem>('/lotes/$loteId/relatorio/pesagem-programada',
        fromJson: (j) => PlanoPesagem.fromJson(j as Map<String, dynamic>));
    return r.data;
  }

  /// PATCH /lotes/:id/ficha: perfil de pesagem (leve, pesado ou `null` para
  /// voltar ao derivado) e data de início da ração final.
  Future<void> atualizarFicha(String loteId,
      {String? perfilPesagem, bool limparPerfil = false, String? dataInicioRacaoFinal}) async {
    await _api.apiPatch<Object?>(
      '/lotes/$loteId/ficha',
      data: {
        'perfil_pesagem': ?perfilPesagem,
        if (limparPerfil) 'limpar_perfil': true,
        'data_inicio_racao_final': ?dataInicioRacaoFinal,
      },
      fromJson: (j) => j,
    );
  }
}

final fichaApiProvider = Provider<FichaApi>((ref) => FichaApi(ref.watch(apiClientProvider)));

final balancoRacaoProvider = FutureProvider.autoDispose.family<BalancoRacao, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(fichaApiProvider).balanco(loteId);
});

final planoPesagemProvider = FutureProvider.autoDispose.family<PlanoPesagem, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(fichaApiProvider).planoPesagem(loteId);
});
