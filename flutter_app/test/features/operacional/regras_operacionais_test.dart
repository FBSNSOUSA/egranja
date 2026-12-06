import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/core/database/local_store.dart';
import 'package:egranja_flutter/core/sync/sync_entities.dart';
import 'package:egranja_flutter/features/operacional/domain/regras_operacionais.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/equipe_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/caixa_screen.dart';
import 'package:egranja_flutter/features/operacional/presentation/screens/tarefas_screen.dart';

import '../../helpers/offline_test_helpers.dart';

void main() {
  group('semaforoCloro (limiares a validar pelo veterinario)', () {
    test('dentro da faixa e verde, inclusive nas bordas', () {
      expect(semaforoCloro(1.0), 'verde');
      expect(semaforoCloro(2.0), 'verde');
      expect(semaforoCloro(3.0), 'verde');
    });
    test('ate 20% da largura fora da faixa e amarelo', () {
      // faixa 1-3: margem 0,4 -> 0,6 a 3,4
      expect(semaforoCloro(0.6), 'amarelo');
      expect(semaforoCloro(3.4), 'amarelo');
    });
    test('alem da margem e vermelho', () {
      expect(semaforoCloro(0.5), 'vermelho');
      expect(semaforoCloro(3.5), 'vermelho');
      expect(semaforoCloro(0), 'vermelho');
    });
    test('respeita a faixa da granja', () {
      expect(semaforoCloro(4.0, min: 3, max: 5), 'verde');
      expect(semaforoCloro(1.0, min: 3, max: 5), 'vermelho');
    });
  });

  group('situacaoPonto', () {
    final hoje = DateTime(2026, 12, 10);
    test('em dia dentro da periodicidade', () {
      expect(
        situacaoPonto(ativo: true, periodicidadeDias: 7, ultimaInspecao: DateTime(2026, 12, 3), criadoEm: DateTime(2026, 1, 1), hoje: hoje),
        'em_dia',
      );
    });
    test('atrasado depois da periodicidade', () {
      expect(
        situacaoPonto(ativo: true, periodicidadeDias: 7, ultimaInspecao: DateTime(2026, 12, 2), criadoEm: DateTime(2026, 1, 1), hoje: hoje),
        'atrasado',
      );
    });
    test('sem inspecao conta a partir da criacao e inativo nunca atrasa', () {
      expect(situacaoPonto(ativo: true, periodicidadeDias: 7, ultimaInspecao: null, criadoEm: DateTime(2026, 12, 1), hoje: hoje), 'atrasado');
      expect(situacaoPonto(ativo: false, periodicidadeDias: 7, ultimaInspecao: null, criadoEm: DateTime(2026, 1, 1), hoje: hoje), 'inativo');
    });
  });

  test('aves entregues = carregadas - mortas - condenadas', () {
    expect(avesEntregues(1000, 4, 6), 990);
  });

  group('chave da NF-e', () {
    // Chave real de teste do fixture do backend (DV modulo 11).
    String comDv(String corpo) {
      var soma = 0, peso = 2;
      for (var i = corpo.length - 1; i >= 0; i--) {
        soma += int.parse(corpo[i]) * peso;
        peso = peso == 9 ? 2 : peso + 1;
      }
      final r = soma % 11;
      return '$corpo${(r == 0 || r == 1) ? 0 : 11 - r}';
    }

    final corpo = '3524${'1'.padLeft(39, '2')}'.substring(0, 43);
    test('aceita 44 digitos com DV correto, com ou sem formatacao', () {
      final chave = comDv(corpo);
      expect(chave.length, 44);
      expect(chaveNfeValida(chave), isTrue);
      expect(chaveNfeValida('${chave.substring(0, 4)} ${chave.substring(4)}'), isTrue);
    });
    test('recusa DV errado e tamanho errado', () {
      final chave = comDv(corpo);
      final errada = '${chave.substring(0, 43)}${(int.parse(chave[43]) + 1) % 10}';
      expect(chaveNfeValida(errada), isFalse);
      expect(chaveNfeValida(chave.substring(1)), isFalse);
    });
  });

  test('somaRateio e ehUuid', () {
    expect(somaRateio([60.0, 40.0]), 100.0);
    expect(ehUuid('0a3f2b3c-1111-4222-8333-444455556666'), isTrue);
    expect(ehUuid('abc'), isFalse);
  });

  test('operador e visualizador nao gerem tarefas', () {
    expect(podeGerirTarefas('operador'), isFalse);
    expect(podeGerirTarefas('visualizador'), isFalse);
    expect(podeGerirTarefas('tecnico'), isFalse);
    expect(podeGerirTarefas('proprietario'), isTrue);
    expect(podeGerirTarefas('editor'), isTrue);
  });

  test('tarefa atrasada so quando pendente e vencida', () {
    final agora = DateTime(2026, 12, 10, 12);
    expect(tarefaAtrasada({'status': 'pendente', 'prazo': '2026-12-09T23:59:00Z'}, agora), isTrue);
    expect(tarefaAtrasada({'status': 'concluida', 'prazo': '2026-12-09T23:59:00Z'}, agora), isFalse);
    expect(tarefaAtrasada({'status': 'pendente', 'prazo': '2026-12-11T23:59:00Z'}, agora), isFalse);
    expect(tarefaAtrasada({'status': 'pendente'}, agora), isFalse);
  });

  group('sync: entidades do P3-D', () {
    test('todas as 6 tem o pai certo', () {
      expect(kSyncParentField[SyncEntity.medicaoCloro], 'galpao_id');
      expect(kSyncParentField[SyncEntity.higienizacaoCaixa], 'galpao_id');
      expect(kSyncParentField[SyncEntity.pontoPraga], 'galpao_id');
      expect(kSyncParentField[SyncEntity.inspecaoPraga], 'galpao_id');
      expect(kSyncParentField[SyncEntity.tarefa], 'granja_id');
      expect(kSyncParentField[SyncEntity.romaneio], 'lote_id');
      expect(kEntidadesDeLote, contains(SyncEntity.romaneio));
      expect(kEntidadesDeGalpao.toSet(), {
        SyncEntity.medicaoCloro,
        SyncEntity.higienizacaoCaixa,
        SyncEntity.pontoPraga,
        SyncEntity.inspecaoPraga,
      });
      expect(kEntidadesDeGranja.toSet(), {SyncEntity.tarefa});
    });

    test('purga por escopo remove filhos de galpao, granja e lote que sairam', () async {
      final db = memoryDb();
      addTearDown(db.close);
      final store = LocalStore(db);
      Future<void> srv(String entity, String id, Map<String, dynamic> rec) =>
          store.applyServerRecord('u1', entity, {'id': id, 'updated_at': '2026-12-01T00:00:00Z', ...rec});
      await srv('granja', 'G1', {});
      await srv('granja', 'G2', {});
      await srv('galpao', 'GP1', {'granja_id': 'G1'});
      await srv('galpao', 'GP2', {'granja_id': 'G2'});
      await srv('lote', 'L2', {'galpao_id': 'GP2'});
      await srv(SyncEntity.medicaoCloro, 'c1', {'galpao_id': 'GP1'});
      await srv(SyncEntity.medicaoCloro, 'c2', {'galpao_id': 'GP2'});
      await srv(SyncEntity.pontoPraga, 'p2', {'galpao_id': 'GP2'});
      await srv(SyncEntity.tarefa, 't1', {'granja_id': 'G1'});
      await srv(SyncEntity.tarefa, 't2', {'granja_id': 'G2'});
      await srv(SyncEntity.romaneio, 'r2', {'lote_id': 'L2'});

      await store.purgeOutsideGranjas('u1', {'G1'});

      expect((await store.list('u1', SyncEntity.medicaoCloro)).map((r) => r.id), ['c1']);
      expect(await store.list('u1', SyncEntity.pontoPraga), isEmpty);
      expect((await store.list('u1', SyncEntity.tarefa)).map((r) => r.id), ['t1']);
      expect(await store.list('u1', SyncEntity.romaneio), isEmpty);
    });
  });
}
