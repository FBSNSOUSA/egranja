package service

import (
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// D110/D111: grade semanal da ficha com os numeros da pagina 2 do papel
// (semana 1: natural 70, 32, 36... e refugo/caqueticos 31, 30, 42).
func TestGradeMortalidade_FormatoDaFicha(t *testing.T) {
	aloj := time.Date(2026, 12, 10, 0, 0, 0, 0, time.UTC) // quinta: dia 1 = sexta
	d := func(n int) time.Time { return aloj.AddDate(0, 0, n) }
	natural := []int{70, 32, 36, 32, 28, 30, 23}
	var baixas []BaixaFicha
	for i, q := range natural {
		baixas = append(baixas, BaixaFicha{Data: d(i + 1), Quantidade: q, Grupo: model.GrupoNatural})
	}
	baixas = append(baixas,
		BaixaFicha{Data: d(3), Quantidade: 31, Grupo: model.GrupoRefugo},
		BaixaFicha{Data: d(4), Quantidade: 30, Grupo: model.GrupoRefugo},
		BaixaFicha{Data: d(6), Quantidade: 42, Grupo: model.GrupoRefugo},
		BaixaFicha{Data: d(9), Quantidade: 5, Grupo: model.GrupoLocomotor},
		BaixaFicha{Data: d(0), Quantidade: 2, Grupo: model.GrupoNatural}, // dia do alojamento entra no dia 1
		BaixaFicha{Data: d(10), Quantidade: 3, Grupo: "desconhecido"},    // vai para outros
	)
	g := MontarGradeMortalidade(aloj, 18640, baixas)

	require.Len(t, g.Semanas, SemanasFicha)
	assert.Equal(t, "aves_alojadas", g.Denominador)
	assert.Equal(t, [7]string{"Sex", "Sáb", "Dom", "Seg", "Ter", "Qua", "Qui"}, g.DiasSemana)
	s1 := g.Semanas[0]
	assert.Equal(t, "2026-12-11", s1.Datas[0])
	assert.Equal(t, [7]int{72, 32, 36, 32, 28, 30, 23}, s1.Linhas[0].Dias)
	assert.Equal(t, 253, s1.Linhas[0].Total)
	assert.Equal(t, [7]int{0, 0, 31, 30, 0, 42, 0}, s1.Linhas[2].Dias)
	assert.Equal(t, 103, s1.Linhas[2].Total)
	assert.Equal(t, 356, s1.TotalSemana)
	assert.Equal(t, 356, s1.Acumulado)
	assert.Equal(t, 1.91, s1.PctSemanal) // 356 / 18.640 alojadas
	s2 := g.Semanas[1]
	assert.Equal(t, 5, s2.Linhas[1].Dias[1])
	assert.Equal(t, 3, s2.Linhas[3].Dias[2])
	assert.Equal(t, 8, s2.TotalSemana)
	assert.Equal(t, 364, s2.Acumulado)
	assert.Equal(t, 364, g.Total)
	assert.Equal(t, 103, g.TotalPorGrupo[model.GrupoRefugo])

	// Lote longo abre a semana 10.
	g = MontarGradeMortalidade(aloj, 100, []BaixaFicha{{Data: d(64), Quantidade: 1, Grupo: model.GrupoNatural}})
	assert.Len(t, g.Semanas, 10)

	csv := GradeMortalidadeCSV(MontarGradeMortalidade(aloj, 18640, baixas))
	require.Len(t, csv, 1+SemanasFicha*4+1)
	assert.Equal(t, "Dia 1 (Sex)", csv[0][2])
	assert.Equal(t, []string{"01", "Natural", "72", "32", "36", "32", "28", "30", "23", "356", "356", "1,91"}, csv[1])
}

func TestGrupoDaBaixa(t *testing.T) {
	assert.Equal(t, model.GrupoNatural, GrupoDaBaixa(model.TipoBaixaNatural, model.GrupoLocomotor))
	assert.Equal(t, model.GrupoLocomotor, GrupoDaBaixa(model.TipoBaixaElimin, model.GrupoLocomotor))
	assert.Equal(t, model.GrupoRefugo, GrupoDaBaixa(model.TipoBaixaElimin, model.GrupoRefugo))
	assert.Equal(t, model.GrupoOutros, GrupoDaBaixa(model.TipoBaixaElimin, model.GrupoNatural))
}

// D113: retirada para consumo proprio reduz as aves vivas, mas nao entra na
// mortalidade nem na viabilidade.
func TestRetiradasReduzemAvesVivasSemMortalidade(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(20)
	d.Baixas = []BaixaDia{{Data: dia(3), Mortes: 100}, {Data: dia(10), Retiradas: 30}}
	d.Pesagens = []PesagemDado{pesagem(14, 500)}
	d.ConsumoRacao = []DiaValor{{Data: dia(14), Valor: 9000}}
	r := CalcularIndices(d)
	assert.Equal(t, 100, r.MortalidadeTotal)
	assert.Equal(t, 30, r.AvesRetiradas)
	assert.Equal(t, 19870, r.AvesVivas)
	assert.Equal(t, 99.5, r.Viabilidade, "retirada nao e perda de viabilidade")
	assert.Equal(t, 0.5, r.MortalidadePct)
	require.NotNil(t, r.AvesVivasNaPesagem)
	assert.Equal(t, 19870, *r.AvesVivasNaPesagem)
}

// D112: balanco no formato da ficha.
func TestBalancoRacao_Ficha(t *testing.T) {
	d := func(n int) time.Time { return time.Date(2026, 12, 10+n, 0, 0, 0, 0, time.UTC) }
	nome := func(s string) *string { return &s }
	movs := []MovimentoFicha{
		{Movimento: model.MovSobraLoteAnterior, PesoKg: 800, DataInterna: d(0)},
		{Movimento: model.MovRecebimentoFabrica, PesoKg: 10000, NFNumero: nome("123"), TipoRacao: nome("Inicial"), DataInterna: d(0)},
		{Movimento: model.MovRecebimentoFabrica, PesoKg: 20000, TipoRacao: nome("Finalizacao"), TipoFinal: true, DataInterna: d(15)},
		{Movimento: model.MovRecebidoCriador, PesoKg: 1500, Parceiro: nome("João"), DataInterna: d(12)},
		{Movimento: model.MovTransferidoCriador, PesoKg: 500, Parceiro: nome("Maria"), DataInterna: d(16)},
	}
	consumos := []ConsumoFicha{{Data: d(5), Kg: 3000}, {Data: d(13), Kg: 4000, TipoFinal: true}}
	b := CalcularBalancoRacao(movs, consumos, 12, nil)
	assert.Equal(t, 12, b.FrangosConsumoProprio)
	assert.Equal(t, 800.0, b.SobraLoteAnteriorKg)
	assert.Equal(t, 31500.0, b.TotalRecebidoKg)
	assert.Equal(t, 500.0, b.TransferidoCriadoresKg)
	assert.Equal(t, "registros_diarios", b.ConsumoFonte)
	assert.Equal(t, 7000.0, b.TotalConsumidoKg)
	assert.Equal(t, 24800.0, b.SaldoAtualKg) // 800 + 31.500 - 500 - 7.000
	assert.Nil(t, b.SobraDesteLoteKg)
	require.NotNil(t, b.DataInicioRacaoFinal)
	assert.Equal(t, "2026-12-23", *b.DataInicioRacaoFinal, "consumo de racao final antes do recebimento")
	assert.Equal(t, "derivada", b.DataInicioRacaoFinalFonte)
	assert.Len(t, b.Recebimentos, 2)
	assert.Len(t, b.RecebidosCriadores, 1)
	assert.Len(t, b.TransferidosCriadores, 1)

	// Com a sobra deste lote (fechamento): total consumido pelo estoque.
	movs = append(movs, MovimentoFicha{Movimento: model.MovSobraFinal, PesoKg: 1300, DataInterna: d(40)})
	inf := d(20)
	b = CalcularBalancoRacao(movs, consumos, 0, &inf)
	assert.Equal(t, "estoque", b.ConsumoFonte)
	assert.Equal(t, 30500.0, b.TotalConsumidoKg) // 800 + 31.500 - 500 - 1.300
	require.NotNil(t, b.SobraDesteLoteKg)
	assert.Equal(t, 1300.0, *b.SobraDesteLoteKg)
	assert.Equal(t, "2026-12-30", *b.DataInicioRacaoFinal)
	assert.Equal(t, "informada", b.DataInicioRacaoFinalFonte)
}

// D115: idades da ficha e sugestao da idade programada.
func TestPlanoPesagem_Sugestao(t *testing.T) {
	assert.Equal(t, []int{7, 14, 21, 23, 25, 27, 28, 29}, PlanosPesagem[PerfilLeve])
	assert.Equal(t, []int{7, 14, 21, 28, 35, 42, 49, 56}, PlanosPesagem[PerfilPesado])
	assert.Equal(t, 7, *SugerirIdadeProgramada(PerfilLeve, 8, nil))
	assert.Equal(t, 21, *SugerirIdadeProgramada(PerfilPesado, 24, nil))
	assert.Equal(t, 28, *SugerirIdadeProgramada(PerfilPesado, 25, map[int]bool{21: true}), "prefere a idade ainda nao pesada")
	assert.Equal(t, 21, *SugerirIdadeProgramada(PerfilLeve, 22, nil), "empate fica com a menor")
	assert.Nil(t, SugerirIdadeProgramada("outro", 10, nil))

	aloj := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	leve := "leve"
	l := &model.Lote{DataAlojamento: aloj, DataPrevistaAbate: aloj.AddDate(0, 0, 48)}
	p, f := PerfilPesagemLote(l)
	assert.Equal(t, PerfilPesado, p)
	assert.Equal(t, "derivado", f)
	l.PerfilPesagem = &leve
	p, f = PerfilPesagemLote(l)
	assert.Equal(t, PerfilLeve, p)
	assert.Equal(t, "informado", f)
}

// D116: planejado x realizado, com vinculo informado, sugerido e CA pelo
// estoque quando falta consumo diario.
func TestPlanoPesagem_PlanejadoRealizado(t *testing.T) {
	d := loteBase()
	d.Hoje = dia(22)
	d.Baixas = []BaixaDia{{Data: dia(2), Mortes: 200}}
	d.EntradasRacao = []DiaValor{{Data: dia(0), Valor: 5000}, {Data: dia(10), Valor: 8000}}
	d.ConsumoRacao = []DiaValor{{Data: dia(13), Valor: 4000}}
	i7, i14 := 7, 14
	pes := []PesagemPlano{
		{ID: uuid.New(), Data: dia(7), IdadeProgramada: &i7, Aves: 100, PesoMedioG: 180},   // sem consumo diario ate o dia 7: estoque
		{ID: uuid.New(), Data: dia(13), IdadeProgramada: &i14, Aves: 100, PesoMedioG: 450}, // informada (pesou um dia antes)
		{ID: uuid.New(), Data: dia(20), Aves: 80, PesoMedioG: 900},                         // sugerida para 21
		{ID: uuid.New(), Data: dia(10), Aves: 50, PesoMedioG: 300},                         // fora da janela: extra
	}
	rel := MontarPlanoPesagem(d, PerfilPesado, "derivado", pes)
	require.Len(t, rel.Linhas, 8)
	l7 := rel.Linhas[0]
	assert.Equal(t, "realizada", l7.Situacao)
	assert.Equal(t, "informada", l7.Vinculo)
	assert.Equal(t, "estoque", l7.CAFonte)
	require.NotNil(t, l7.CA)
	assert.InDelta(t, 5000/(0.180*19800), *l7.CA, 0.001)
	l14 := rel.Linhas[1]
	assert.Equal(t, "consumo_diario", l14.CAFonte)
	assert.Equal(t, 13, *l14.IdadeReal)
	l21 := rel.Linhas[2]
	assert.Equal(t, "sugerida", l21.Vinculo)
	assert.Equal(t, 20, *l21.IdadeReal)
	assert.Equal(t, "pendente", rel.Linhas[3].Situacao) // 28 dias: ainda nao chegou (hoje = 22)
	require.Len(t, rel.Extras, 1)
	assert.Equal(t, 10, *rel.Extras[0].IdadeReal)
}
