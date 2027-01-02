import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:egranja_flutter/core/di/provider_cache.dart';
import 'package:egranja_flutter/core/di/providers.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/core/sync/sync_state.dart';
import 'package:egranja_flutter/core/sync/synced_records.dart';
import 'package:egranja_flutter/core/widgets/escrita_guard.dart';
import 'package:egranja_flutter/features/granja/domain/entities/granja_form.dart';
import 'package:egranja_flutter/features/granja/presentation/providers/granja_provider.dart';
import 'package:egranja_flutter/features/home/data/models/novo_lote_payload.dart';
import 'package:egranja_flutter/features/home/presentation/providers/home_provider.dart';

/// Os três primeiros passos do produtor (D143): granja, galpão e lote.
enum PassoInicial { granja, galpao, lote }

/// O que já existe no aparelho. Produtor convidado pelo técnico já chega
/// com granja e galpão: o assistente pula direto para o que falta.
class ProgressoPrimeiroUso {
  const ProgressoPrimeiroUso({required this.granjas, required this.galpoes, required this.temLote});

  /// Granjas visíveis (id → nome).
  final Map<String, String> granjas;

  /// Galpões visíveis (id → nome).
  final Map<String, String> galpoes;

  /// Já houve algum lote (ativo ou encerrado).
  final bool temLote;

  bool get temGranja => granjas.isNotEmpty;
  bool get temGalpao => galpoes.isNotEmpty;

  bool feito(PassoInicial p) => switch (p) {
    PassoInicial.granja => temGranja || temGalpao,
    PassoInicial.galpao => temGalpao,
    PassoInicial.lote => temLote,
  };

  /// Próximo passo que falta (`null`: tudo pronto).
  PassoInicial? get proximo {
    for (final p in PassoInicial.values) {
      if (!feito(p)) return p;
    }
    return null;
  }

  bool get completo => proximo == null;
}

/// Progresso lido do aparelho e atualizado sozinho quando o sync traz ou o
/// usuário cria granja, galpão ou lote.
final progressoPrimeiroUsoProvider = StreamProvider.autoDispose<ProgressoPrimeiroUso>((ref) {
  final repo = ref.watch(syncedRecordsProvider);
  final ctrl = StreamController<ProgressoPrimeiroUso>();
  List<Map<String, dynamic>>? granjas, galpoes, lotes;
  Map<String, String> nomes(List<Map<String, dynamic>> rows) => {
    for (final r in rows) r['id'].toString(): (r['nome'] ?? '').toString(),
  };
  void emitir() {
    if (granjas == null || galpoes == null || lotes == null || ctrl.isClosed) return;
    ctrl.add(ProgressoPrimeiroUso(granjas: nomes(granjas!), galpoes: nomes(galpoes!), temLote: lotes!.isNotEmpty));
  }

  final subs = [
    repo.watch(SyncEntity.granja).listen((r) {
      granjas = r;
      emitir();
    }),
    repo.watch(SyncEntity.galpao).listen((r) {
      galpoes = r;
      emitir();
    }),
    repo.watch(SyncEntity.lote).listen((r) {
      lotes = r;
      emitir();
    }),
  ];
  ref.onDispose(() {
    for (final s in subs) {
      s.cancel();
    }
    ctrl.close();
  });
  return ctrl.stream;
});

/// Cria granja, galpão e o primeiro lote com o mínimo de perguntas,
/// reaproveitando os mesmos caminhos das telas completas:
/// - granja e galpão vão pela API (o servidor não aceita criá-los pelo sync)
///   e são gravados no aparelho na hora, para o passo seguinte já enxergar;
/// - o lote é criado no aparelho pelo [homeRepositoryProvider] (funciona sem
///   sinal) com o mesmo payload do assistente "Alojamento"; o resto (origens,
///   recebimento, GTA, nº na integradora) fica para completar depois.
class PrimeirosPassosService {
  PrimeirosPassosService(this._ref);

  final Ref _ref;

  Future<void> _gravarLocal(String entity, Map<String, dynamic> registro) async {
    final user = _ref.read(currentUserIdProvider);
    if (user == null) return;
    await _ref.read(localStoreProvider).applyServerRecord(user, entity, registro);
  }

  void _sincronizar() {
    _ref.invalidate(granjaListProvider);
    _ref.invalidate(galpaosProvider);
    _ref.invalidate(papeisNasGranjasProvider);
    unawaited(_ref.read(syncProvider.notifier).triggerSync().catchError((_) => null));
  }

  /// Cria a granja (nome e cidade). Devolve o id.
  Future<String> criarGranja({required String nome, String? cidade}) async {
    final granja = await _ref.read(granjaRepositoryProvider).criarGranja(GranjaFormPayload(nome: nome, cidade: cidade));
    await _gravarLocal(SyncEntity.granja, {
      'id': granja.id,
      'nome': granja.nome,
      'cidade': ?granja.cidade,
      'usuario_id': granja.usuarioId,
      'permissao': ?granja.permissao,
    });
    _sincronizar();
    return granja.id;
  }

  /// Cria o galpão (nome e capacidade). Devolve o id.
  Future<String> criarGalpao({required String granjaId, required String nome, int? capacidade}) async {
    final r = await _ref
        .read(apiClientProvider)
        .apiPost<Map<String, dynamic>>(
          '/galpaos',
          data: {'granja_id': granjaId, 'nome': nome, 'capacidade': ?capacidade},
          fromJson: (json) => Map<String, dynamic>.from(json as Map),
        );
    final galpao = {'granja_id': granjaId, 'nome': nome, 'capacidade': ?capacidade, ...r.data};
    await _gravarLocal(SyncEntity.galpao, galpao);
    _sincronizar();
    return galpao['id'].toString();
  }

  /// Aloja o primeiro lote (data de chegada e aves). Grava no aparelho.
  Future<void> criarLote({
    required String galpaoId,
    required DateTime alojamento,
    required int quantidade,
    String? vazioJustificativa,
  }) async {
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    await _ref
        .read(homeRepositoryProvider)
        .criarLote(
          NovoLotePayload(
            galpaoId: galpaoId,
            dataAlojamento: iso(alojamento),
            // Mesma sugestão do assistente completo: alojamento + 42 dias.
            dataPrevistaAbate: iso(alojamento.add(const Duration(days: 42))),
            quantidade: quantidade,
            tipo: 'Misto',
            pesoInicialG: 42,
            vazioJustificativa: vazioJustificativa,
          ),
        );
    _ref.read(homeProvider.notifier).refresh();
  }
}

final primeirosPassosServiceProvider = Provider<PrimeirosPassosService>((ref) => PrimeirosPassosService(ref));

/// Texto curto de um passo, para o cartão e a tela.
String tituloPasso(PassoInicial p) => switch (p) {
  PassoInicial.granja => 'Sua granja',
  PassoInicial.galpao => 'Seu galpão',
  PassoInicial.lote => 'Primeiro lote',
};

String dicaPasso(PassoInicial p) => switch (p) {
  PassoInicial.granja => 'Só o nome e a cidade',
  PassoInicial.galpao => 'Nome e quantas aves cabem',
  PassoInicial.lote => 'Dia que os pintinhos chegaram e quantos',
};
