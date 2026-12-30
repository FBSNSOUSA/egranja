import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/lote_detail/domain/entities/mortalidade.dart';
import 'package:egranja_flutter/features/lote_detail/domain/ficha_mortalidade.dart';
import 'package:egranja_flutter/features/lote_detail/domain/plano_pesagem.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/sanidade_models.dart';

Mortalidade _m(String data, int q, String causa, {String tipo = 'natural', String? obs}) => Mortalidade(
      id: '$data-$causa',
      loteId: 'L1',
      data: data,
      quantidade: q,
      causa: causa,
      tipoBaixa: tipo,
      observacao: obs,
      createdAt: '${data}T08:00:00Z',
    );

/// Ficha do lote, página 2 (Onda B1, D110-D116).
void main() {
  group('grupo da ficha (D110)', () {
    test('natural é sempre natural; eliminado vai pelo grupo da causa', () {
      expect(grupoDaBaixa('natural', 'Problemas Locomotores'), GrupoFicha.natural);
      expect(grupoDaBaixa('eliminado', 'Problemas Locomotores'), GrupoFicha.locomotor);
      expect(grupoDaBaixa('eliminado', 'Caquetico'), GrupoFicha.refugo);
      expect(grupoDaBaixa('eliminado', 'Refugo'), GrupoFicha.refugo);
      expect(grupoDaBaixa('eliminado', 'Indefinida'), GrupoFicha.outros);
      // A lista do servidor vale mais que o mapa local.
      const causas = [CausaMortalidade(codigo: 'Nova', nome: 'Nova', grupoFicha: 'locomotor', tiposAceitos: 'eliminado')];
      expect(grupoDaBaixa('eliminado', 'Nova', causas: causas), GrupoFicha.locomotor);
    });
  });

  group('grade semanal (D111)', () {
    final aloj = DateTime(2026, 12, 7); // segunda-feira

    test('distribui por semana e dia, com total, acumulado e % sobre as alojadas', () {
      final g = montarGradeMortalidade(aloj, 10000, [
        (data: DateTime(2026, 12, 7), quantidade: 3, grupo: GrupoFicha.natural), // dia 0 entra no dia 1
        (data: DateTime(2026, 12, 8), quantidade: 12, grupo: GrupoFicha.natural),
        (data: DateTime(2026, 12, 10), quantidade: 4, grupo: GrupoFicha.refugo),
        (data: DateTime(2026, 12, 15), quantidade: 6, grupo: GrupoFicha.locomotor), // dia 8: semana 2
        (data: DateTime(2026, 12, 15), quantidade: 2, grupo: 'desconhecido'), // vira outros
      ]);
      expect(g.semanas, hasLength(kSemanasFicha));
      expect(g.diasSemana.first, 'Ter', reason: 'a coluna 1 é o dia seguinte ao alojamento');
      final s1 = g.semanas[0];
      expect(s1.datas.first, DateTime(2026, 12, 8));
      expect(s1.linhas[0].dias[0], 15);
      expect(s1.linhas[2].dias[2], 4);
      expect(s1.totalDia(0), 15);
      expect(s1.totalSemana, 19);
      expect(s1.pctSemanal, 0.19);
      final s2 = g.semanas[1];
      expect(s2.linhas[1].dias[0], 6);
      expect(s2.linhas[3].total, 2);
      expect(s2.acumulado, 27);
      expect(s2.pctAcumulado, 0.27);
      expect(g.totalPorGrupo, {'natural': 15, 'locomotor': 6, 'refugo_caquetico': 4, 'outros': 2});
      expect(g.total, 27);
    });

    test('baixa depois da semana 9 abre mais semanas', () {
      final g = montarGradeMortalidade(aloj, 1000, [(data: DateTime(2027, 2, 10), quantidade: 1, grupo: 'natural')]);
      expect(g.semanas.length, greaterThan(kSemanasFicha));
      expect(g.semanas.last.totalSemana, 1);
    });

    test('a grade dos registros classifica pelo tipo de baixa', () {
      final g = gradeDosRegistros(aloj, 1000, [
        _m('2026-12-08', 2, 'Natural'),
        _m('2026-12-08', 1, 'Problemas Locomotores', tipo: 'eliminado'),
        _m('2026-12-09', 1, 'Eliminado Outros', tipo: 'eliminado'),
      ]);
      expect(g.totalPorGrupo, {'natural': 2, 'locomotor': 1, 'refugo_caquetico': 0, 'outros': 1});
    });
  });

  group('lançamento rápido (D114)', () {
    test('contadores do dia vêm só dos registros do lançamento rápido', () {
      final c = contadoresDoDia([
        _m('2026-12-08', 3, 'Natural', obs: kMarcaLancamentoRapido),
        _m('2026-12-08', 2, 'Caquetico', tipo: 'eliminado', obs: kMarcaLancamentoRapido),
        _m('2026-12-08', 9, 'Ascite'), // formulário detalhado: fica fora
        _m('2026-12-09', 5, 'Natural', obs: kMarcaLancamentoRapido), // outro dia
      ], '2026-12-08');
      expect(c[GrupoFicha.natural]!.quantidade, 3);
      expect(c[GrupoFicha.natural]!.causa, isNull, reason: 'causa padrão');
      expect(c[GrupoFicha.refugo]!.quantidade, 2);
      expect(c[GrupoFicha.refugo]!.causaEfetiva, 'Caquetico');
      expect(c[GrupoFicha.locomotor]!.quantidade, 0);
    });

    test('causa e tipo padrão de cada contador', () {
      expect(GrupoFicha.causaPadrao(GrupoFicha.locomotor), 'Problemas Locomotores');
      expect(GrupoFicha.causaPadrao(GrupoFicha.outros), 'Eliminado Outros');
      expect(GrupoFicha.tipoBaixa(GrupoFicha.natural), 'natural');
      expect(GrupoFicha.tipoBaixa(GrupoFicha.refugo), 'eliminado');
    });
  });

  group('pesagem programada (D115)', () {
    test('perfil informado ou derivado do abate previsto', () {
      expect(perfilPesagemDoLote(informado: 'leve'), 'leve');
      expect(perfilPesagemDoLote(dataAlojamento: '2026-12-01', dataPrevistaAbate: '2027-01-02'), 'leve'); // 32 dias
      expect(perfilPesagemDoLote(dataAlojamento: '2026-12-01', dataPrevistaAbate: '2027-01-20'), 'pesado');
      expect(perfilPesagemDoLote(), 'pesado');
    });

    test('sugere a idade mais próxima, prefere as não pesadas e desempata pela menor', () {
      expect(sugerirIdadeProgramada('leve', 22), 21); // 21 e 23 empatam: a menor
      expect(sugerirIdadeProgramada('leve', 22, usadas: {21}), 23);
      expect(sugerirIdadeProgramada('pesado', 36), 35);
      expect(sugerirIdadeProgramada('pesado', 8, usadas: {7, 14, 21, 28, 35, 42, 49, 56}), 7);
      expect(sugerirIdadeProgramada('pesado', null), isNull);
    });
  });
}
