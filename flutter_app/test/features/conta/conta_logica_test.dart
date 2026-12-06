import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/conta/domain/conta_models.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_shell.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/cobranca_ui.dart';
import 'package:egranja_flutter/features/conta/presentation/widgets/plano_widgets.dart';

import 'conta_fixtures.dart';

void main() {
  group('formatação pt-BR', () {
    test('centavos em reais', () {
      // O intl usa espaço não separável depois do "R$" (não quebra a linha).
      String r(int c) => formatarCentavos(c).replaceAll(' ', ' ');
      expect(r(123456), 'R\$ 1.234,56');
      expect(r(4990), 'R\$ 49,90');
      expect(r(0), 'R\$ 0,00');
    });

    test('datas dd/MM/aaaa e faixa de galpões', () {
      expect(formatarData(DateTime(2026, 3, 7)), '07/03/2026');
      expect(formatarData(null), '—');
      expect(faixaGalpoes(null), contains('ilimitado'));
      expect(faixaGalpoes(5), contains('5'));
    });

    test('CPF e CNPJ com dígitos verificadores', () {
      expect(documentoValido('529.982.247-25'), isTrue);
      expect(documentoValido('529.982.247-24'), isFalse);
      expect(documentoValido('111.111.111-11'), isFalse);
      expect(documentoValido('11.222.333/0001-81'), isTrue);
      expect(documentoValido('11.222.333/0001-80'), isFalse);
    });
  });

  group('Plano', () {
    test('comporta a quantidade de galpões; ilimitado comporta tudo', () {
      final p = planos;
      expect(p[0].comporta(2), isTrue);
      expect(p[0].comporta(3), isFalse);
      expect(p[3].comporta(999), isTrue);
    });
  });

  group('apresentarSituacao', () {
    final hoje = DateTime(2026, 12, 6);

    test('trial mostra os dias restantes', () {
      final ap = apresentarSituacao(estado(situacao: 'trial', trialAte: '2026-12-16'), hoje: hoje);
      expect(ap.titulo, 'Período de teste grátis');
      expect(ap.selo, '10 dias restantes');
      expect(ap.tom, GxTom.info);
    });

    test('bloqueada sempre lembra que os dados seguem disponíveis', () {
      final ap = apresentarSituacao(estado(situacao: 'bloqueada', escrita: false), hoje: hoje);
      expect(ap.tom, GxTom.erro);
      expect(ap.texto, contains('consulta e exportação'));
    });

    test('patrocinada cita o patrocinador', () {
      final ap = apresentarSituacao(
        estado(situacao: 'patrocinada', patrocinio: {
          'patrocinador_tipo': 'organizacao',
          'patrocinador_nome': 'Cooperativa Vale Verde',
          'desde': '2026-10-01',
        }),
        hoje: hoje,
      );
      expect(ap.texto, contains('Cooperativa Vale Verde'));
      expect(ap.texto, contains('01/10/2026'));
    });
  });

  group('PlanoBanner.conteudo', () {
    final hoje = DateTime(2026, 12, 6);

    test('sem banner com assinatura em dia ou trial longe do fim', () {
      expect(PlanoBanner.conteudo(estado(), hoje: hoje), isNull);
      expect(PlanoBanner.conteudo(estado(situacao: 'trial', trialAte: '2026-12-20'), hoje: hoje), isNull);
    });

    test('âmbar no aviso de pagamento, na carência e no fim do trial', () {
      expect(PlanoBanner.conteudo(estado(situacao: 'aviso_pagamento'), hoje: hoje)?.tom, GxTom.aviso);
      expect(PlanoBanner.conteudo(estado(situacao: 'carencia'), hoje: hoje)?.tom, GxTom.aviso);
      final t = PlanoBanner.conteudo(estado(situacao: 'trial', trialAte: '2026-12-08'), hoje: hoje);
      expect(t?.tom, GxTom.aviso);
      expect(t?.texto, contains('2 dias'));
    });

    test('vermelho quando a escrita está bloqueada, mantendo consulta e exportação', () {
      final b = PlanoBanner.conteudo(estado(situacao: 'bloqueada', escrita: false), hoje: hoje);
      expect(b?.tom, GxTom.erro);
      expect(b?.texto, contains('consulta e exportação'));
    });
  });

  group('Cooperado', () {
    test('status do convite', () {
      final c = cooperados;
      expect(c[0].convidado, isFalse);
      expect(c[1].convidado, isTrue);
      expect(c[1].conviteExpirado, isFalse);
      expect(c[2].conviteExpirado, isTrue);
      expect(c[0].patrocinio?.meu, isTrue);
    });
  });

  test('ResumoPatrocinio e Fatura lidos do JSON', () {
    final r = ResumoPatrocinio.fromJson(resumoPatrocinioJson());
    expect(r.galpoesPatrocinados, 3);
    expect(r.patrocinados.single.nome, 'Antônio Ferreira');
    expect(r.elegiveis.last.patrocinadoPorOutro, isTrue);
    final f = Fatura.fromJson(faturaJson(forma: 'boleto'));
    expect(f.linhaDigitavel, isNotNull);
    expect(f.pixCopiaCola, isNull);
    expect(f.emAberto, isTrue);
  });
}
