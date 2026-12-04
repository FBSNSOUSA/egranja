import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/features/checklist/data/models/checklist_model.dart';
import 'package:egranja_flutter/features/checklist/domain/entities/checklist.dart';
import 'package:egranja_flutter/features/checklist/domain/entities/checklist_item.dart';
import 'package:egranja_flutter/features/checklist/domain/repositories/checklist_repository.dart';

/// [ChecklistRepository] offline-first (P2-B): lê e grava no aparelho; o
/// sync envia em segundo plano. Um checklist por lote e dia: se dois
/// aparelhos criarem o do mesmo dia, o servidor mescla e devolve o id dele,
/// que substitui o local.
class ChecklistRepositoryImpl implements ChecklistRepository {
  final SyncedRecords _repo;
  final DateTime Function() _now;

  ChecklistRepositoryImpl({required SyncedRecords repo, DateTime Function()? now})
      : _repo = repo,
        _now = now ?? DateTime.now;

  /// Itens padrao do checklist diario de manejo avicola.
  ///
  /// Ordem segue a rotina matinal recomendada pela Embrapa/ABPA:
  /// 1. Mortalidade primeiro (recolher aves mortas e registrar)
  /// 2. Ambiencia (temperatura, umidade)
  /// 3. Agua e racao (disponibilidade e funcionamento)
  /// 4. Ventilacao e cortinas
  /// 5. Observacao comportamental do lote
  /// 6. Cama (qualidade e umidade)
  /// 7. Registros de consumo
  /// 8. Iluminacao (programa de luz)
  /// 9. Equipamentos (aquecedores, ventiladores, nebulizadores)
  static const _itensPadrao = [
    {'descricao': 'Verificar mortalidade (recolher aves mortas)', 'completado': false},
    {'descricao': 'Verificar temperatura e umidade do galpao', 'completado': false},
    {'descricao': 'Verificar disponibilidade de agua (nipples/bebedouros)', 'completado': false},
    {'descricao': 'Verificar comedouros e nivel de racao', 'completado': false},
    {'descricao': 'Verificar ventilacao e cortinas', 'completado': false},
    {'descricao': 'Observar comportamento das aves', 'completado': false},
    {'descricao': 'Verificar cama (umidade, compactacao)', 'completado': false},
    {'descricao': 'Registrar consumo de agua e racao', 'completado': false},
    {'descricao': 'Verificar iluminacao (programa de luz)', 'completado': false},
    {'descricao': 'Inspecionar equipamentos (aquecedores, ventiladores, nebulizadores)', 'completado': false},
  ];

  static String _dia(String data) => data.length >= 10 ? data.substring(0, 10) : data;

  Future<Map<String, dynamic>?> _doDia(String loteId, String data) async {
    for (final r in await _repo.list(SyncEntity.checklist, parentId: loteId)) {
      if (_dia((r['data'] ?? '').toString()) == data) return r;
    }
    return null;
  }

  static Map<String, dynamic> _comPorcentagem(Map<String, dynamic> r) {
    final itens = (r['itens'] as List?) ?? const [];
    final feitos = itens.where((e) => (e as Map)['completado'] == true).length;
    return {
      ...r,
      'porcentagem_conclusao': itens.isEmpty ? 0.0 : feitos * 100.0 / itens.length,
    };
  }

  @override
  Future<Checklist?> fetchChecklist(String loteId, String data) async {
    final existente = await _doDia(loteId, data);
    if (existente != null) return ChecklistModel.fromJson(_comPorcentagem(existente));

    // Nenhum checklist para esta data: cria o de hoje com os itens padrao.
    final hoje = _now();
    final hojeStr =
        '${hoje.year}-${hoje.month.toString().padLeft(2, '0')}-${hoje.day.toString().padLeft(2, '0')}';
    if (data != hojeStr) return null;
    return _salvar(loteId, data, _itensPadrao.map((e) => Map<String, dynamic>.from(e)).toList(), null);
  }

  @override
  Future<Checklist> atualizarItens(String loteId, String data, List<ChecklistItem> itens) async {
    final existente = await _doDia(loteId, _dia(data));
    return _salvar(loteId, _dia(data), itens.map((e) => e.toJson()).toList(), existente);
  }

  Future<Checklist> _salvar(
    String loteId,
    String data,
    List<Map<String, dynamic>> itens,
    Map<String, dynamic>? existente,
  ) async {
    final id = existente?['id'] as String? ?? _repo.newId();
    final completo = itens.isNotEmpty && itens.every((e) => e['completado'] == true);
    final payload = <String, dynamic>{'lote_id': loteId, 'data': data, 'itens': itens};
    final agora = nowIsoUtc();
    final record = <String, dynamic>{
      ...?existente,
      ...payload,
      'id': id,
      'completado': completo,
      'created_at': existente?['created_at'] ?? agora,
      'updated_at': existente?['updated_at'] ?? agora,
    };
    await _repo.save(entity: SyncEntity.checklist, id: id, payload: payload, record: record);
    return ChecklistModel.fromJson(_comPorcentagem(record));
  }
}
