package service

import (
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func f(v float64) *float64 { return &v }

func loteP(status string, alojadas, vivas int, ica, iep, gpd, desvio *float64) dto.PainelLoteDTO {
	return dto.PainelLoteDTO{LoteID: uuid.New(), Status: status, AvesAlojadas: alojadas, AvesVivas: vivas, ICA: ica, IEP: iep, GPD: gpd, DesvioPesoPct: desvio}
}

func TestAgregarGranja_PondaMortalidadePelasAvesAlojadas(t *testing.T) {
	lotes := []dto.PainelLoteDTO{
		loteP("ativo", 10000, 9900, f(1.5), f(400), f(60), f(2)),   // 100 baixas
		loteP("ativo", 30000, 29700, f(1.7), f(300), f(50), f(-4)), // 300 baixas
		loteP("finalizado", 5000, 5000, nil, nil, nil, nil),
	}
	g := AgregarGranja(uuid.New(), "G", nil, nil, 3, lotes)
	assert.Equal(t, 3, g.TotalLotes)
	assert.Equal(t, 2, g.TotalLotesAtivos)
	assert.Equal(t, 45000, g.TotalAves)
	assert.Equal(t, 44600, g.TotalAvesVivas)
	assert.InDelta(t, 0.89, g.MortalidadePct, 0.005) // 400/45000
	assert.InDelta(t, 1.6, *g.ICAMedio, 0.001)
	assert.InDelta(t, 350, *g.IEPMedio, 0.001)
	assert.InDelta(t, 55, *g.GPDMedio, 0.001)
	assert.InDelta(t, -1, *g.DesvioPesoMedioPct, 0.001)
}

func TestAgregarGranja_SemLotes(t *testing.T) {
	g := AgregarGranja(uuid.New(), "Vazia", nil, nil, 2, nil)
	assert.NotNil(t, g.Lotes)
	assert.Nil(t, g.IEPMedio)
	assert.Equal(t, 0.0, g.MortalidadePct)
}

func TestRankearGranjasELotes(t *testing.T) {
	a := AgregarGranja(uuid.New(), "A", nil, nil, 1, []dto.PainelLoteDTO{loteP("ativo", 100, 100, nil, f(250), nil, nil), loteP("ativo", 100, 100, nil, f(420), nil, nil)})
	b := AgregarGranja(uuid.New(), "B", nil, nil, 1, []dto.PainelLoteDTO{loteP("ativo", 100, 100, nil, f(380), nil, nil)})
	c := AgregarGranja(uuid.New(), "C", nil, nil, 1, nil) // sem IEP
	gs := []dto.GranjaPainelDTO{c, a, b}
	RankearGranjas(gs)
	require.Equal(t, "B", gs[0].Nome) // media 380 > media 335
	assert.Equal(t, 1, *gs[0].RankingIEP)
	assert.Equal(t, "A", gs[1].Nome)
	assert.Equal(t, 2, *gs[1].RankingIEP)
	assert.Equal(t, "C", gs[2].Nome)
	assert.Nil(t, gs[2].RankingIEP, "sem IEP fica sem posicao e por ultimo")
	assert.Equal(t, 420.0, *gs[1].Lotes[0].IEP, "lotes da granja tambem ordenados")

	var todos []dto.PainelLoteDTO
	for _, g := range gs {
		todos = append(todos, g.Lotes...)
	}
	RankearLotes(todos)
	assert.Equal(t, []float64{420, 380, 250}, []float64{*todos[0].IEP, *todos[1].IEP, *todos[2].IEP})
	assert.Equal(t, 3, *todos[2].RankingIEP)
}

func TestConsolidarDashboard(t *testing.T) {
	g1 := AgregarGranja(uuid.New(), "A", nil, nil, 2, []dto.PainelLoteDTO{loteP("ativo", 1000, 990, f(1.6), f(300), f(55), nil)})
	g2 := AgregarGranja(uuid.New(), "B", nil, nil, 1, []dto.PainelLoteDTO{loteP("ativo", 3000, 2970, f(1.8), f(200), f(45), nil)})
	r := ConsolidarDashboard([]dto.GranjaPainelDTO{g1, g2})
	assert.Equal(t, 2, r.TotalGranjas)
	assert.Equal(t, 3, r.TotalGalpaos)
	assert.Equal(t, 2, r.TotalLotesAtivos)
	assert.Equal(t, 4000, r.TotalAves)
	assert.InDelta(t, 1.0, r.MortalidadeMedia, 0.001) // 40/4000
	assert.InDelta(t, 250, *r.IEPMedio, 0.001)
	assert.InDelta(t, 1.7, *r.ICAMedio, 0.001)

	vazio := ConsolidarDashboard(nil)
	assert.NotNil(t, vazio.Granjas)
	assert.Nil(t, vazio.IEPMedio)
}
