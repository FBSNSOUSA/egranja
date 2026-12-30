import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/network/api_client.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/lote_detail/domain/assistencia_tecnica.dart';

/// Assistência técnica (Onda C1): visitas e orientações vivem no aparelho
/// (entidades `visita_tecnica` e `orientacao_tecnica`, funcionam sem sinal);
/// o estado da ficha e as ciências do fechamento vêm do servidor.

/// Visitas do lote, da mais antiga para a mais nova (colunas da matriz).
final visitasTecnicasProvider = StreamProvider.autoDispose.family<List<VisitaTecnica>, String>((ref, loteId) {
  return ref.watch(syncedRecordsProvider).watch(SyncEntity.visitaTecnica, parentId: loteId).map((rows) {
    final l = rows.map(VisitaTecnica.fromJson).toList()..sort((a, b) => a.realizadaEm.compareTo(b.realizadaEm));
    return l;
  });
});

/// Orientações técnicas do lote.
final orientacoesProvider = StreamProvider.autoDispose.family<List<OrientacaoTecnica>, String>((ref, loteId) {
  return ref.watch(syncedRecordsProvider).watch(SyncEntity.orientacaoTecnica, parentId: loteId).map((rows) {
    final l = rows.map(OrientacaoTecnica.fromJson).toList()..sort((a, b) => a.data.compareTo(b.data));
    return l;
  });
});

/// Romaneios do lote no aparelho (para o aviso do primeiro caminhão).
final romaneiosLocaisProvider = StreamProvider.autoDispose.family<List<Map<String, dynamic>>, String>(
    (ref, loteId) => ref.watch(syncedRecordsProvider).watch(SyncEntity.romaneio, parentId: loteId));

/// Grava visitas e orientações no aparelho (fila de envio).
class AssistenciaRepo {
  final SyncedRecords _repo;

  AssistenciaRepo(this._repo);

  String novoId() => _repo.newId();

  /// Grava (ou edita) a visita com a lista inteira de avaliações. Com
  /// [visto], o técnico dá o visto agora (a visita não muda mais depois).
  Future<String> salvarVisita({
    required String loteId,
    String? id,
    required DateTime realizadaEm,
    required List<AvaliacaoItem> avaliacoes,
    String? observacoes,
    DateTime? retiradaRacaoEm,
    bool visto = false,
    List<String> midiaIds = const [],
    int? idadeDias,
    String? tecnicoNome,
  }) {
    final vid = id ?? _repo.newId();
    final obs = (observacoes ?? '').trim();
    final vistoEm = visto ? DateTime.now().toUtc().toIso8601String() : null;
    final payload = <String, dynamic>{
      'lote_id': loteId,
      'modelo': kModeloVisitaPadrao,
      'realizada_em': realizadaEm.toUtc().toIso8601String(),
      'avaliacoes': [for (final a in avaliacoes) a.toJson()],
      'midia_ids': midiaIds,
      if (obs.isNotEmpty) 'observacoes': obs,
      if (retiradaRacaoEm != null) 'retirada_racao_em': retiradaRacaoEm.toUtc().toIso8601String(),
      if (visto) 'visto': true,
      'visto_em': ?vistoEm,
    };
    return _repo.save(
      entity: SyncEntity.visitaTecnica,
      id: vid,
      payload: payload,
      record: {
        ...payload,
        'id': vid,
        'idade_dias': ?idadeDias,
        'tecnico_nome': ?tecnicoNome,
        'created_at': nowIsoUtc(),
      },
    );
  }

  /// Dá o visto numa visita salva sem visto (manda a visita inteira de novo).
  Future<String> darVisto(VisitaTecnica v) => salvarVisita(
        loteId: v.loteId,
        id: v.id,
        realizadaEm: v.realizadaEm,
        avaliacoes: v.avaliacoes.values.toList(),
        observacoes: v.observacoes,
        retiradaRacaoEm: v.retiradaRacaoEm,
        visto: true,
        midiaIds: v.midiaIds,
        idadeDias: v.idadeDias,
        tecnicoNome: v.tecnicoNome,
      );

  /// Nova orientação (com "Gerar tarefa" para o produtor).
  Future<String> salvarOrientacao({
    required String loteId,
    String? visitaId,
    required String data,
    required String texto,
    bool gerarTarefa = false,
    String? prazoTarefa,
  }) {
    final id = _repo.newId();
    final payload = <String, dynamic>{
      'lote_id': loteId,
      'visita_id': ?visitaId,
      'data': data,
      'texto': texto.trim(),
      if (gerarTarefa) 'gerar_tarefa': true,
      if (gerarTarefa) 'prazo_tarefa': ?prazoTarefa,
    };
    return _repo.save(
      entity: SyncEntity.orientacaoTecnica,
      id: id,
      payload: payload,
      record: {...payload, 'id': id, 'created_at': nowIsoUtc()},
    );
  }

  /// Ciência do produtor (dono ou editor).
  Future<String> darCiencia(OrientacaoTecnica o) {
    final payload = <String, dynamic>{'lote_id': o.loteId, 'data': o.data, 'texto': o.texto, 'ciente': true};
    return _repo.save(
      entity: SyncEntity.orientacaoTecnica,
      id: o.id,
      payload: payload,
      record: {
        'lote_id': o.loteId,
        'visita_id': o.visitaId,
        'data': o.data,
        'texto': o.texto,
        'tarefa_id': o.tarefaId,
        'prazo_tarefa': o.prazoTarefa,
        'ciente_em': nowIsoUtc(),
      },
    );
  }

  Future<void> excluir(String entity, String id) => _repo.delete(entity, id);
}

final assistenciaRepoProvider = Provider<AssistenciaRepo>((ref) => AssistenciaRepo(ref.watch(syncedRecordsProvider)));

/// Estado da ficha e ciências do fechamento (precisam de sinal).
class DossieApi {
  final ApiClient _api;

  DossieApi(this._api);

  static Map<String, dynamic> _map(dynamic j) => j as Map<String, dynamic>;

  Future<DossieLote> dossie(String loteId) async {
    final r = await _api.apiGet<Map<String, dynamic>>('/lotes/$loteId/fechamento/dossie', fromJson: _map);
    return DossieLote.fromJson(r.data);
  }

  /// Muda o estado (`pronto`, `entregue`, `rascunho`) e/ou anexa o comprovante.
  Future<DossieLote> atualizar(String loteId, {String? estado, String? comprovanteMidiaId}) async {
    final r = await _api.apiPatch<Map<String, dynamic>>('/lotes/$loteId/fechamento/dossie',
        data: {'estado': ?estado, 'comprovante_midia_id': ?comprovanteMidiaId}, fromJson: _map);
    return DossieLote.fromJson(r.data);
  }

  /// Ciência do papel (`tecnico`, `parceiro`, `veterinario` com nome e CRMV).
  Future<void> ciencia(String loteId, String papel, {String? nome, String? crmv}) async {
    await _api.apiPost<Map<String, dynamic>>('/lotes/$loteId/fechamento/ciencias',
        data: {'papel': papel, 'nome': ?nome, 'crmv': ?crmv}, fromJson: _map);
  }
}

final dossieApiProvider = Provider<DossieApi>((ref) => DossieApi(ref.watch(apiClientProvider)));

final dossieProvider = FutureProvider.autoDispose.family<DossieLote, String>((ref, loteId) {
  ref.scopeToUser();
  return ref.watch(dossieApiProvider).dossie(loteId);
});
