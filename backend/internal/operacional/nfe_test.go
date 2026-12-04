package operacional

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

const prefixoChave = "4311121234567800019555001000001234112345678" // 43 digitos

func TestValidarChaveNFe(t *testing.T) {
	chave := ChaveComDV(prefixoChave)
	assert.NoError(t, ValidarChaveNFe(chave))
	errada := chave[:43] + string(rune('0'+(int(chave[43]-'0')+1)%10))
	assert.Error(t, ValidarChaveNFe(errada), "DV errado")
	assert.Error(t, ValidarChaveNFe(chave[:40]), "tamanho")
	assert.Error(t, ValidarChaveNFe(strings.Repeat("a", 44)), "nao numerica")
}

func TestParseNFe(t *testing.T) {
	chave := ChaveComDV(prefixoChave)
	for _, env := range []bool{false, true} {
		nf, err := ParseNFe([]byte(XMLNFeTeste(chave, env)))
		require.NoError(t, err)
		assert.Equal(t, chave, nf.Chave)
		assert.Equal(t, "1234", nf.Numero)
		assert.Equal(t, "Racoes Boa Safra Ltda", nf.EmitenteNome)
		assert.Equal(t, "12345678000195", nf.EmitenteCNPJ)
		assert.Equal(t, 12010.0, nf.ValorTotal)
		assert.Equal(t, 2026, nf.EmitidoEm.Year())
		require.Len(t, nf.Itens, 3)
		assert.Equal(t, 5000.0, *nf.Itens[0].PesoKg)
		assert.Equal(t, 1500.0, *nf.Itens[1].PesoKg, "TON vira kg")
		assert.Nil(t, nf.Itens[2].PesoKg)
		assert.Equal(t, 6500.0, *nf.PesoLiqKg)
		assert.Equal(t, 6600.0, *nf.PesoBrutoKg)
	}
	_, err := ParseNFe([]byte("<html/>"))
	assert.Error(t, err)
	_, err = ParseNFe([]byte("nao e xml"))
	assert.Error(t, err)
	_, err = ParseNFe(nil)
	assert.Error(t, err)
	// XXE nao e resolvido pelo encoding/xml: a entidade externa nao entra nos dados.
	xxe := `<?xml version="1.0"?><!DOCTYPE x [<!ENTITY e SYSTEM "file:///etc/passwd">]>` + XMLNFeTeste(chave, false)
	nf, err := ParseNFe([]byte(xxe))
	if err == nil {
		assert.NotContains(t, nf.EmitenteNome, "root:")
	}
}
