package service

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

// D141: o assistente recebe os ultimos dias com registro, do mais antigo para
// o mais recente, com a idade do lote em cada dia.
func TestResumoDiasRecentes(t *testing.T) {
	dia := func(d int) time.Time { return time.Date(2027, 1, d, 0, 0, 0, 0, time.UTC) }
	d := DadosLote{
		DataAlojamento: dia(1),
		Baixas:         []BaixaDia{{Data: dia(2), Mortes: 5}, {Data: dia(9), Mortes: 12, Eliminacoes: 3}},
		ConsumoRacao:   []DiaValor{{Data: dia(9), Valor: 1850}, {Data: dia(8), Valor: 1720.56}},
		Agua:           []DiaValor{{Data: dia(9), Valor: 3600}},
		Pesagens:       []PesagemDado{{Data: dia(8), PesoMedioG: 231.6}},
	}
	got := ResumoDiasRecentes(d, 2)
	assert.Equal(t, []string{
		"08/01 (7 dias): ração 1720,6 kg; pesagem 232 g",
		"09/01 (8 dias): 12 mortes e 3 eliminações; ração 1850,0 kg; água 3600 L",
	}, got)
	assert.Len(t, ResumoDiasRecentes(d, 7), 3)
	assert.Empty(t, ResumoDiasRecentes(DadosLote{}, 7))
}
