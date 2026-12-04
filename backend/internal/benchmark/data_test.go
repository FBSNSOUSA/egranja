package benchmark

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Os valores esperados foram calculados a mao (calculadora/python) a partir
// das tabelas 5.2 e 5.3 da especificacao, nunca com o codigo de producao.

func TestPesoPadrao_DiasDaTabela(t *testing.T) {
	casos := []struct {
		linhagem string
		dia      int
		esperado float64
	}{
		{"Cobb 500", 0, 42}, {"Cobb 500", 7, 202}, {"Cobb 500", 14, 570}, {"Cobb 500", 21, 1116},
		{"Cobb 500", 28, 1656}, {"Cobb 500", 35, 2348}, {"Cobb 500", 42, 2857}, {"Cobb 500", 49, 3414},
		{"Ross 308", 0, 42}, {"Ross 308", 7, 197}, {"Ross 308", 42, 3203}, {"Ross 308", 49, 3900},
	}
	for _, c := range casos {
		p := GetPesoPadrao(c.linhagem, c.dia)
		require.NotNil(t, p, "%s d%d", c.linhagem, c.dia)
		assert.Equal(t, c.esperado, *p, "%s d%d", c.linhagem, c.dia)
	}
}

// Caso D do diagnostico: dia 3 da Cobb. A interpolacao linear dava 110,6 g;
// a geometrica (D23) da 42 x (202/42)^(3/7) = 82,33 g, perto da tabela diaria.
func TestPesoPadrao_CasoD_InterpolacaoGeometrica(t *testing.T) {
	p := GetPesoPadrao("Cobb 500", 3)
	require.NotNil(t, p)
	assert.InDelta(t, 82.334, *p, 0.001)
	assert.Less(t, *p, 110.6, "nao pode voltar a interpolacao linear")

	p = GetPesoPadrao("Ross 308", 3)
	require.NotNil(t, p)
	assert.InDelta(t, 81.454, *p, 0.001)
}

func TestPesoPadrao_OutrosDiasIntermediarios(t *testing.T) {
	casos := map[int]float64{
		10: 315.089,  // 202 x (570/202)^(3/7)
		38: 2553.981, // 2348 x (2857/2348)^(3/7)
		41: 2778.031, // 2348 x (2857/2348)^(6/7)
	}
	for dia, esp := range casos {
		p := GetPesoPadrao("Cobb 500", dia)
		require.NotNil(t, p)
		assert.InDelta(t, esp, *p, 0.001, "dia %d", dia)
	}
}

func TestPesoPadrao_ExtrapolacaoCurtaELimites(t *testing.T) {
	p := GetPesoPadrao("Cobb 500", 55) // 3414 + (3414-2857)/7 x 6
	require.NotNil(t, p)
	assert.InDelta(t, 3891.429, *p, 0.001)

	assert.Nil(t, GetPesoPadrao("Cobb 500", DiaMaximo+1))
	assert.Nil(t, GetPesoPadrao("Cobb 500", -1))
	assert.Nil(t, GetPesoPadrao("Hubbard", 10), "linhagem sem curva nao tem padrao")
}

func TestGetCurva_GrafiasEMisto(t *testing.T) {
	c := GetCurva("cobb500", "Femea")
	require.NotNil(t, c)
	assert.Equal(t, "Cobb 500", c.Linhagem)
	assert.Equal(t, "misto", c.Sexo, "D23: curva mista para todos os sexos")
	assert.Equal(t, StatusAValidar, c.Status)
	assert.Contains(t, c.Rotulo, "curva mista")
	assert.Nil(t, GetCurva("Inexistente", ""))
}

func TestConsumoECA(t *testing.T) {
	c := GetConsumoAcumPadrao("Cobb 500", 41) // 3448 x (4430/3448)^(6/7)
	require.NotNil(t, c)
	assert.InDelta(t, 4274.208, *c, 0.001)

	c = GetConsumoAcumPadrao("Cobb 500", 3) // 1a semana: linear a partir de zero
	require.NotNil(t, c)
	assert.InDelta(t, 77.143, *c, 0.001)

	ca := GetCAPadrao("Cobb 500", 10) // 0,891 + 3/7 x (1,029 - 0,891)
	require.NotNil(t, ca)
	assert.InDelta(t, 0.9501, *ca, 0.0001)
	assert.Nil(t, GetCAPadrao("Cobb 500", 3), "sem CA na primeira semana")
}

func TestCurvaDiaria(t *testing.T) {
	pts := CurvaDiaria("Cobb 500", 60)
	require.Len(t, pts, DiaMaximo+1)
	assert.Equal(t, 0, pts[0].Dia)
	assert.Equal(t, 42.0, pts[0].PesoG)
	assert.Equal(t, 82.3, pts[3].PesoG)
	assert.Equal(t, 2857.0, pts[42].PesoG)
	for i := 1; i < len(pts); i++ {
		assert.Greater(t, pts[i].PesoG, pts[i-1].PesoG, "curva crescente no dia %d", i)
	}
	assert.Nil(t, CurvaDiaria("Hubbard", 42))
}

func TestListLinhagens(t *testing.T) {
	assert.Equal(t, []string{"Cobb 500", "Ross 308"}, ListLinhagens())
}

func TestFaixaAmbientePorIdade(t *testing.T) {
	assert.Equal(t, 32.0, FaixaAmbientePorIdade(0).TempMinC)
	assert.Equal(t, 33.0, FaixaAmbientePorIdade(2).TempMaxC)
	assert.Equal(t, 30.0, FaixaAmbientePorIdade(7).TempMinC)
	assert.Equal(t, 25.0, FaixaAmbientePorIdade(15).TempMinC)
	assert.Equal(t, 21.0, FaixaAmbientePorIdade(40).TempMaxC)
	assert.Equal(t, 18.0, FaixaAmbientePorIdade(50).TempMinC)
}

func TestMortalidadeAceitavel(t *testing.T) {
	assert.Equal(t, 1, SemanaDeVida(0))
	assert.Equal(t, 1, SemanaDeVida(7))
	assert.Equal(t, 2, SemanaDeVida(8))
	assert.Equal(t, 6, SemanaDeVida(42))

	s, a := MortalidadeAceitavel(1)
	assert.Equal(t, 0.8, s)
	assert.Equal(t, 0.8, a)
	s, a = MortalidadeAceitavel(3)
	assert.Equal(t, 0.5, s)
	assert.Equal(t, 1.8, a)
	_, a = MortalidadeAceitavel(6)
	assert.Equal(t, 3.3, a)
	_, a = MortalidadeAceitavel(7)
	assert.Equal(t, 3.8, a)
}
