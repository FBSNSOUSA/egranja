package operacional

import (
	"bytes"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// D134, D135: a ficha sem nenhum lancamento sai com as 4 paginas em branco
// (para preencher a mao) e o canonico e deterministico.
func TestRenderizarFichaPDF_EmBrancoEDeterministico(t *testing.T) {
	aloj := time.Date(2026, 12, 9, 0, 0, 0, 0, time.UTC)
	d := &FichaDados{Loc: time.UTC, Alojamento: aloj, AvesAlojadas: 18640, Agua: map[int]FichaAgua{}, DiasFicha: DiasFichaPadrao,
		Ident:       FichaIdent{Parceiro: "Maria de Lourdes", Lote: "2609"},
		Mortalidade: service.MontarGradeMortalidade(aloj, 18640, nil)}
	d.ModeloVisita, _ = ModeloVisitaDe("")
	d.Orientacoes = []OrientacaoTecnica{{Data: aloj, Texto: "Manter papel até 14 dias → retirar aos poucos; conferir a cama e a ventilação mínima"}}
	a, err := RenderizarFichaPDF(d, OpcoesFichaPDF{Canonico: true})
	require.NoError(t, err)
	b, err := RenderizarFichaPDF(d, OpcoesFichaPDF{Canonico: true})
	require.NoError(t, err)
	assert.True(t, bytes.HasPrefix(a, []byte("%PDF-")))
	assert.Equal(t, HashDocumento(a), HashDocumento(b))
	final, err := RenderizarFichaPDF(d, OpcoesFichaPDF{Hash: HashDocumento(a)})
	require.NoError(t, err)
	assert.NotEqual(t, a, final)
}
