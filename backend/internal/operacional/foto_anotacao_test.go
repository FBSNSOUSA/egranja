package operacional

import (
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai/mock"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var refTeste = ReferenciaDocumento{
	Hoje:       time.Date(2026, 12, 8, 0, 0, 0, 0, time.UTC),
	Alojamento: time.Date(2026, 11, 20, 0, 0, 0, 0, time.UTC),
	AvesLote:   20000,
}

var causasFoto = append(causasTeste, CausaVoz{"Refugo", "Refugo"})

func TestLerData(t *testing.T) {
	hoje := refTeste.Hoje
	casos := map[string]string{
		"2026-12-01": "2026-12-01",
		"01/12/2026": "2026-12-01",
		"1/12/26":    "2026-12-01",
		"05/12":      "2026-12-05",
		"25/12":      "2025-12-25", // sem ano e no futuro: ano anterior
		"hoje":       "2026-12-08",
		"Ontem":      "2026-12-07",
	}
	for in, want := range casos {
		d, ok := lerData(in, hoje)
		assert.True(t, ok, in)
		assert.Equal(t, want, d.Format(layoutData), in)
	}
	for _, in := range []string{"", "31/02", "amanha cedo", "13/13"} {
		d, ok := lerData(in, hoje)
		assert.False(t, ok, in)
		assert.Equal(t, hoje, d, in)
	}
}

func TestInterpretarLeitura_PesagemDoMock(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocPesagemSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocPesagem, l.Tipo)
	assert.False(t, l.TipoConfira)
	assert.True(t, l.Legivel)
	assert.Equal(t, "2026-12-08", l.Pesagem.Data)
	assert.Len(t, l.Pesagem.PesosG, 8)
	assert.Equal(t, []int{6}, l.Pesagem.PesosConfira, "o peso duvidoso da IA vai para conferir")
	assert.Empty(t, l.Mortalidades)
	assert.Empty(t, l.Recebimentos)
}

func TestInterpretarLeitura_PesosEmKgEForaDeFaixa(t *testing.T) {
	txt := "Aqui esta:\n```json\n" + `{"tipo":"pesagem","certeza_tipo":"alta","legivel":true,
	 "pesagem":{"data":"03/12","unidade":"","pesos":[2450,"2,38",9000,0,"x",2510],"grupos":[{"quantidade":10,"peso_total":24000},{"quantidade":0,"peso_medio":2000}]}}` + "\n```"
	l, err := InterpretarLeituraIA(txt, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, "2026-12-03", l.Pesagem.Data)
	assert.Empty(t, l.Pesagem.Confira)
	// 0 e "x" sao descartados; "2,38" vira 2380 g (suspeito); 9000 g fora da faixa.
	assert.Equal(t, []float64{2450, 2380, 9000, 2510}, l.Pesagem.PesosG)
	assert.Equal(t, []int{1, 2}, l.Pesagem.PesosConfira)
	require.Len(t, l.Pesagem.Grupos, 1)
	assert.Equal(t, GrupoLido{Quantidade: 10, PesoMedioG: 2400}, l.Pesagem.Grupos[0])

	kg := `{"tipo":"pesagem","certeza_tipo":"alta","pesagem":{"unidade":"kg","pesos":[2.45,2.5]}}`
	l, err = InterpretarLeituraIA(kg, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, []float64{2450, 2500}, l.Pesagem.PesosG)
	assert.Empty(t, l.Pesagem.PesosConfira, "unidade kg declarada nao e suspeita")
	assert.Equal(t, []string{"data"}, l.Pesagem.Confira, "sem data: usa hoje e pede conferencia")
}

func TestInterpretarLeitura_Mortalidade(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocMortalidadeSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	require.Len(t, l.Mortalidades, 2)
	assert.Equal(t, MortalidadeLida{Data: "2026-12-07", Quantidade: 3, Causa: "Ascite", Confira: []string{}}, l.Mortalidades[0])
	assert.Equal(t, "Refugo", l.Mortalidades[1].Causa)
	assert.Equal(t, []string{"quantidade"}, l.Mortalidades[1].Confira)

	txt := `{"tipo":"mortalidade","certeza_tipo":"alta","mortalidades":[
	  {"data":"10/11","quantidade":4,"causa":"calor forte"},
	  {"data":"2026-12-20","quantidade":30000},
	  {"data":"05/12","quantidade":-1},
	  {"data":"05/12","quantidade":2.5}]}`
	l, err = InterpretarLeituraIA(txt, refTeste, causasFoto)
	require.NoError(t, err)
	require.Len(t, l.Mortalidades, 3, "quantidade negativa e descartada")
	m := l.Mortalidades[0]
	assert.Equal(t, "Indefinida", m.Causa)
	assert.Equal(t, "calor forte", m.CausaLida)
	assert.ElementsMatch(t, []string{"data", "causa"}, m.Confira, "antes do alojamento e causa fora da lista")
	assert.ElementsMatch(t, []string{"data", "quantidade"}, l.Mortalidades[1].Confira, "data futura e mais aves que o lote")
	assert.Equal(t, 3, l.Mortalidades[2].Quantidade)
	assert.Equal(t, []string{"quantidade"}, l.Mortalidades[2].Confira, "quantidade fracionada")
}

func TestInterpretarLeitura_RecebimentoRacao(t *testing.T) {
	l, err := InterpretarLeituraIA(mock.DocRacaoSimulada, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocRecebimento, l.Tipo)
	assert.True(t, l.TipoConfira, "certeza baixa")
	require.Len(t, l.Recebimentos, 1)
	r := l.Recebimentos[0]
	assert.Equal(t, 5000.0, r.QuantidadeKg)
	assert.Equal(t, "Inicial", r.TipoRacaoNome)
	assert.Equal(t, "Racoes Boa Safra", r.Fornecedor)
	assert.Equal(t, "4521", r.NumeroNota)
	assert.Equal(t, []string{"lote_racao"}, r.Confira)

	txt := `{"tipo":"nota fiscal","certeza_tipo":"alta","recebimentos":[{"data":"01/12/2026","quantidade_kg":"12.000 kg","tipo_racao":"engorda"}]}`
	l, err = InterpretarLeituraIA(txt, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocRecebimento, l.Tipo)
	assert.Equal(t, 12000.0, l.Recebimentos[0].QuantidadeKg, "milhar pt-BR")
	assert.Equal(t, "", l.Recebimentos[0].TipoRacaoNome)
	assert.Equal(t, []string{"tipo_racao_nome"}, l.Recebimentos[0].Confira)
}

func TestInterpretarLeitura_TipoEIlegivel(t *testing.T) {
	// Tipo desconhecido, mas so um bloco tem dados: e ele, com conferencia.
	l, err := InterpretarLeituraIA(`{"tipo":"desconhecido","certeza_tipo":"alta","mortalidades":[{"data":"hoje","quantidade":5}]}`, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocMortalidade, l.Tipo)
	assert.True(t, l.TipoConfira)

	l, err = InterpretarLeituraIA(mock.DocIlegivelSimulado, refTeste, causasFoto)
	require.NoError(t, err)
	assert.Equal(t, DocDesconhecido, l.Tipo)
	assert.False(t, l.Legivel)
	assert.NotNil(t, l.Mortalidades)
	assert.NotNil(t, l.Pesagem.PesosG, "blocos vazios, nunca null, para trocar o tipo na tela")

	_, err = InterpretarLeituraIA("Não consegui ler a imagem.", refTeste, causasFoto)
	assert.Error(t, err)
	_, err = InterpretarLeituraIA(`{"tipo": [}`, refTeste, causasFoto)
	assert.Error(t, err)
}

func TestTipoImagemDocumento(t *testing.T) {
	png := append([]byte("\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"), make([]byte, 20)...)
	m, err := tipoImagemDocumento(png)
	require.NoError(t, err)
	assert.Equal(t, "image/png", m)
	_, err = tipoImagemDocumento([]byte("isto nao e imagem"))
	assert.Error(t, err)
	_, err = tipoImagemDocumento([]byte("ID3\x03\x00\x00\x00\x00\x00\x00 audio"))
	assert.Error(t, err, "audio nao passa como foto")
	_, err = tipoImagemDocumento(nil)
	assert.Error(t, err)
}
