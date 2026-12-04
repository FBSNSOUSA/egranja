package operacional

import (
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var causasTeste = []CausaVoz{
	{"Indefinida", "Indefinida"}, {"Ascite", "Ascite"}, {"Morte Subita", "Morte súbita"}, {"Outra", "Outra"},
}

func TestNumerosPorExtenso(t *testing.T) {
	casos := map[string]string{
		"vinte e cinco aves":           "25 aves",
		"cento e vinte kg":             "120 kg",
		"dois mil e quinhentos litros": "2500 litros",
		"mil litros":                   "1000 litros",
		"1.200 litros":                 "1200 litros",
		"1,5 kg":                       "1.5 kg",
		"tres mortas":                  "3 mortas",
		"Três Mortas":                  "3 mortas",
	}
	for in, want := range casos {
		assert.Equal(t, want, NumerosPorExtenso(in), in)
	}
}

func TestExtrairPorRegras(t *testing.T) {
	p := ExtrairPorRegras("Hoje morreram tres aves por ascite, consumo de racao 120 kg e agua mil e duzentos litros.", "2026-12-03", causasTeste)
	require.Len(t, p, 3)
	assert.Equal(t, PropostaMortalidade, p[0].Tipo)
	assert.Equal(t, 3, p[0].Payload["quantidade"])
	assert.Equal(t, "Ascite", p[0].Payload["causa"])
	assert.Equal(t, "2026-12-03", p[0].Payload["data"])
	assert.Equal(t, 120.0, p[1].Payload["quantidade_kg"])
	assert.Equal(t, "consumo_racao", p[1].Entidade)
	assert.Equal(t, 1200.0, p[2].Payload["quantidade_litros"])

	p = ExtrairPorRegras("1.500 kg de racao e 800 litros de agua", "2026-12-03", causasTeste)
	require.Len(t, p, 2)
	assert.Equal(t, 1500.0, p[0].Payload["quantidade_kg"])
	assert.Equal(t, 800.0, p[1].Payload["quantidade_litros"])

	p = ExtrairPorRegras("12 aves mortas", "2026-12-03", causasTeste)
	require.Len(t, p, 1)
	assert.Equal(t, "Indefinida", p[0].Payload["causa"])

	assert.Empty(t, ExtrairPorRegras("o galpao esta tranquilo, sem novidades", "2026-12-03", causasTeste))
	assert.Empty(t, ExtrairPorRegras("0 aves mortas", "2026-12-03", causasTeste), "zero nao vira registro")
}

func TestInterpretarRespostaIA(t *testing.T) {
	resp := "Claro!\n```json\n{\"mortalidade\": {\"quantidade\": 4, \"causa\": \"morte subita\"}, \"racao_kg\": 90.5, \"agua_litros\": null}\n```"
	p, err := InterpretarRespostaIA(resp, "2026-12-03", causasTeste)
	require.NoError(t, err)
	require.Len(t, p, 2)
	assert.Equal(t, "Morte Subita", p[0].Payload["causa"], "causa por nome sem acento")
	assert.Equal(t, "ia", p[0].Confianca)
	assert.Equal(t, 90.5, p[1].Payload["quantidade_kg"])

	// Valores invalidos sao descartados; texto sem JSON e erro (cai nas regras).
	p, err = InterpretarRespostaIA(`{"mortalidade": {"quantidade": -2}, "racao_kg": 0, "agua_litros": -1}`, "2026-12-03", causasTeste)
	require.NoError(t, err)
	assert.Empty(t, p)
	_, err = InterpretarRespostaIA("[Resposta simulada pelo provedor mock]", "2026-12-03", causasTeste)
	assert.Error(t, err)
}
