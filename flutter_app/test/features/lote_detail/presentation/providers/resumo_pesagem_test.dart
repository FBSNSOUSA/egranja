import 'package:flutter_test/flutter_test.dart';

import 'package:egranja_flutter/features/lote_detail/presentation/providers/pesagens_provider.dart';

/// Cálculo do painel ao vivo da pesagem com valores conhecidos.
void main() {
  group('ResumoPesagem.aveAAve', () {
    test('média, CV, uniformidade e diferença para o padrão', () {
      // Média 2.200; desvio amostral 200 → CV 9,09%; todas em ±10% → 100%.
      final r = ResumoPesagem.aveAAve([2000, 2200, 2400], padraoG: 2348);
      expect(r.aves, 3);
      expect(r.mediaG, 2200);
      expect(r.cvPct, 9.09);
      expect(r.uniformidadePct, 100);
      expect(r.diferencaG, closeTo(-148, 0.001));
      expect(r.diferencaPct, -6.3);
      expect(nivelDesvio(r.diferencaPct!), NivelPesagem.atencao);
    });

    test('lote desuniforme', () {
      // Média 2.000; só a ave de 2.000 em ±10% → 33,3%; CV 50%.
      final r = ResumoPesagem.aveAAve([1000, 2000, 3000]);
      expect(r.uniformidadePct, 33.3);
      expect(r.cvPct, 50);
      expect(nivelUniformidade(r.uniformidadePct!), NivelPesagem.critico);
      expect(nivelCv(r.cvPct!), NivelPesagem.critico);
      expect(r.diferencaG, isNull, reason: 'sem padrão');
    });

    test('uma ave: média sem CV e sem uniformidade; vazio sem dados', () {
      final r = ResumoPesagem.aveAAve([2350]);
      expect(r.mediaG, 2350);
      expect(r.cvPct, isNull);
      expect(r.uniformidadePct, isNull);
      expect(ResumoPesagem.aveAAve(const []).temDados, isFalse);
    });
  });

  test('por lote: média ponderada pelos grupos e grupos incompletos ignorados', () {
    final r = ResumoPesagem.grupos([(10, 23500), (20, 46000), (0, 1000), (5, 0)], padraoG: 2348);
    expect(r.aves, 30);
    expect(r.mediaG, closeTo(2316.67, 0.01));
    expect(r.cvPct, isNull);
    expect(r.diferencaPct, -1.3);
    expect(nivelDesvio(r.diferencaPct!), NivelPesagem.ok);
  });

  test('faixas de leitura', () {
    expect(nivelDesvio(0), NivelPesagem.ok);
    expect(nivelDesvio(-5), NivelPesagem.ok);
    expect(nivelDesvio(-7), NivelPesagem.atencao);
    expect(nivelDesvio(-10.5), NivelPesagem.critico);
    expect(nivelDesvio(16), NivelPesagem.atencao);
    expect(nivelUniformidade(80), NivelPesagem.ok);
    expect(nivelUniformidade(75), NivelPesagem.atencao);
    expect(nivelCv(9.5), NivelPesagem.ok);
    expect(nivelCv(11), NivelPesagem.atencao);
  });

  test('histograma em faixas redondas', () {
    final f = histogramaPesos([2010, 2040, 2060, 2140, 2190, 2390]);
    // Amplitude 380 / 8 = 47,5 → faixas de 50 g a partir de 2.000.
    expect(f.first.inicioG, 2000);
    expect(f.first.fimG - f.first.inicioG, 50);
    expect(f.fold<int>(0, (s, x) => s + x.aves), 6);
    expect(f.first.aves, 2); // 2010 e 2040
    expect(f.last.aves, 1); // 2390
    expect(histogramaPesos(const []), isEmpty);
    expect(histogramaPesos([2000, 2000]), hasLength(1));
  });
}
