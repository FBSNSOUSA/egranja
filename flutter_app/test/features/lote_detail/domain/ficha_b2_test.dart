import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/lote_detail/domain/ficha_pagina3.dart';
import 'package:egranja_flutter/features/operacional/domain/regras_operacionais.dart';
import 'package:egranja_flutter/features/sanidade/domain/entities/medicamento.dart';

/// Regras puras da ficha do lote, página 3 (Onda B2), espelho do servidor.
void main() {
  final aloj = DateTime.utc(2026, 12, 1);

  group('hidrômetro (D118)', () {
    test('consumo derivado: diferença × 1000; sem anterior, troca ou leitura menor não há consumo', () {
      expect(consumoDerivadoLitros(100.0, 102.5), 2500);
      expect(consumoDerivadoLitros(null, 102.5), isNull);
      expect(consumoDerivadoLitros(100.0, 3.0, troca: true), isNull);
      expect(consumoDerivadoLitros(100.0, 99.0), isNull);
      expect(consumoDerivadoLitros(100.0, 100.0), 0);
    });

    test('leitura anterior é a de lido_em mais recente antes do horário', () {
      final regs = [
        {'id': 'a', 'leitura_hidrometro_m3': 10.0, 'lido_em': '2026-12-02T10:00:00Z'},
        {'id': 'b', 'leitura_hidrometro_m3': 12.0, 'lido_em': '2026-12-03T10:00:00Z'},
        {'id': 'c', 'quantidade_litros': 900.0},
        {'id': 'd', 'leitura_hidrometro_m3': 15.0, 'lido_em': '2026-12-05T10:00:00Z'},
      ];
      expect(leituraAnterior(regs, DateTime.utc(2026, 12, 4, 10)), 12.0);
      expect(leituraAnterior(regs, DateTime.utc(2026, 12, 2, 9)), isNull);
      expect(leituraAnterior(regs, DateTime.utc(2026, 12, 4), ignorarId: 'b'), 10.0);
    });

    test('grade dia 1..56: última leitura do dia e consumo somado em m³', () {
      final grade = gradeAgua(aloj, [
        {'data': '2026-12-02', 'leitura_hidrometro_m3': 10.0, 'lido_em': '2026-12-02T10:00:00Z'},
        {'data': '2026-12-03T00:00:00Z', 'leitura_hidrometro_m3': 12.5, 'lido_em': '2026-12-03T10:00:00Z', 'quantidade_litros': 2500.0},
        {'data': '2026-12-04', 'quantidade_litros': 1800.0},
      ]);
      expect(grade, hasLength(56));
      expect(grade.first.dia, 1);
      expect(grade[0].leituraM3, 10.0);
      expect(grade[0].consumoM3, isNull);
      expect(grade[1].leituraM3, 12.5);
      expect(grade[1].consumoM3, 2.5);
      expect(grade[2].consumoM3, 1.8);
      expect(grade.last.dia, 56);
    });

    test('lembrete local (D119): pendente só depois do horário e sem leitura no dia', () {
      final agora = DateTime(2026, 12, 10, 8, 0);
      expect(leituraPendenteHoje('07:30:00', agora, const []), isTrue);
      expect(leituraPendenteHoje('09:00', agora, const []), isFalse);
      expect(leituraPendenteHoje(null, agora, const []), isFalse);
      expect(
          leituraPendenteHoje('07:30', agora, [
            {'data': '2026-12-10', 'leitura_hidrometro_m3': 20.0},
          ]),
          isFalse);
      expect(
          leituraPendenteHoje('07:30', agora, [
            {'data': '2026-12-10', 'quantidade_litros': 900.0},
          ]),
          isTrue,
          reason: 'consumo em litros não substitui a leitura');
    });
  });

  group('ambiência (D123, D124)', () {
    test('faixa de conforto: 30–32 °C no dia 0, 20–24 °C a partir do dia 30, linear entre', () {
      expect(faixaConforto(0), (min: 30.0, max: 32.0));
      expect(faixaConforto(15), (min: 25.0, max: 28.0));
      expect(faixaConforto(30), (min: 20.0, max: 24.0));
      expect(faixaConforto(45), (min: 20.0, max: 24.0));
      expect(faixaConforto(-2), (min: 30.0, max: 32.0));
    });

    test('desvios e sugestões de equipamento', () {
      expect(desvioTemperatura(0, 29, 33), 'acima');
      expect(desvioTemperatura(0, 29, 31), 'abaixo');
      expect(desvioTemperatura(30, 21, 23), isNull);
      expect(desvioUmidade(40, 60), 'baixa');
      expect(desvioUmidade(55, 80), 'alta');
      expect(sugerirAcoes('acima', null), ['exaustor', 'nebulizador', 'ventilador', 'cortina']);
      expect(sugerirAcoes('abaixo', 'baixa'), ['cortina', 'aquecedor']);
      expect(sugerirAcoes(null, 'alta'), ['exaustor']);
      expect(sugerirAcoes(null, 'baixa'), ['nebulizador']);
      expect(sugerirAcoes(null, null), isEmpty);
    });

    test('o registro manual do dia prevalece sobre o IoT; ações por dia', () {
      final dias = montarAmbiente(
        aloj,
        [
          {'data': '2026-12-03', 'temperatura_min': 27.0, 'temperatura_max': 34.0, 'umidade_min': 50.0, 'umidade_max': 65.0},
        ],
        [
          {'data': '2026-12-03', 'equipamento': 'exaustor'},
          {'data': '2026-12-03', 'equipamento': 'exaustor'},
        ],
        iot: {
          2: (tempMin: 26.0, tempMax: 35.0, umidMin: 40.0, umidMax: 70.0),
          3: (tempMin: 1.0, tempMax: 2.0, umidMin: null, umidMax: null),
        },
      );
      expect(dias, hasLength(57));
      expect(dias[2].fonte, 'manual');
      expect(dias[2].tempMax, 34.0);
      expect(dias[2].desvio, 'acima');
      expect(dias[2].acoes, {'exaustor'});
      expect(dias[3].fonte, 'iot');
      expect(dias[3].tempMin, 1.0);
      expect(dias[4].fonte, isNull);
      expect(dias[4].sugestoes, isEmpty);
    });
  });

  group('pH (D120)', () {
    test('semáforo do pH com a faixa padrão 6,0–7,5 e margem de 20%', () {
      expect(semaforoPh(7.0), 'verde');
      expect(semaforoPh(7.7), 'amarelo');
      expect(semaforoPh(8.5), 'vermelho');
      expect(semaforoPh(5.0, min: 5.0, max: 6.0), 'verde');
    });
  });

  group('medicamento (D121)', () {
    test('liberação = término + carência; em tratamento conta como carência', () {
      const m = Medicamento(id: '1', loteId: 'l', dataInicio: '2026-12-01', dataFim: '2026-12-05', medicamento: 'X', periodoCarenciaDias: 7);
      expect(m.liberacaoEm, DateTime.utc(2026, 12, 12));
      expect(m.emCarenciaEm(DateTime(2026, 12, 11)), isTrue);
      expect(m.emCarenciaEm(DateTime(2026, 12, 12)), isFalse);

      const andamento = Medicamento(id: '2', loteId: 'l', dataInicio: '2026-12-01', medicamento: 'Y', periodoCarenciaDias: 3);
      expect(andamento.liberacaoEm, isNull);
      expect(andamento.emCarenciaEm(DateTime(2027, 1, 1)), isTrue);

      const semCarencia = Medicamento(id: '3', loteId: 'l', dataInicio: '2026-12-01', medicamento: 'Z');
      expect(semCarencia.emCarenciaEm(DateTime(2026, 12, 1)), isFalse);
    });

    test('validade vencida antes do último dia de uso; texto de quantidade e veterinário', () {
      const m = Medicamento(
        id: '1',
        loteId: 'l',
        dataInicio: '2026-12-01',
        dataFim: '2026-12-05',
        medicamento: 'X',
        validade: '2026-12-03',
        quantidade: 1.5,
        unidade: 'L',
        veterinarioNome: 'Dra. Ana',
        veterinarioCrmv: 'GO 1234',
      );
      expect(m.validadeVencida, isTrue);
      expect(m.quantidadeTexto, '1,5 L');
      expect(m.veterinarioTexto, 'Dra. Ana (CRMV GO 1234)');
      const ok = Medicamento(id: '2', loteId: 'l', dataInicio: '2026-12-01', medicamento: 'X', validade: '2026-12-01');
      expect(ok.validadeVencida, isFalse);
    });

    test('fromJson lê o registro do servidor e toPayload manda só o preenchido', () {
      final m = Medicamento.fromJson({
        'id': 'm1',
        'lote_id': 'l1',
        'data_inicio': '2026-12-01T00:00:00Z',
        'data_fim': null,
        'medicamento': 'Amoxicilina',
        'periodo_carencia_dias': 5,
        'validade': '2027-03-01T00:00:00Z',
        'partida': 'P-77',
        'sync_status': 'pending',
      });
      expect(m.dataInicio, '2026-12-01');
      expect(m.validade, '2027-03-01');
      expect(m.emTratamento, isTrue);
      expect(m.syncStatus, 'pending');
      final p = m.toPayload();
      expect(p['partida'], 'P-77');
      expect(p.containsKey('data_fim'), isFalse);
      expect(p['lote_id'], 'l1');
    });
  });
}
