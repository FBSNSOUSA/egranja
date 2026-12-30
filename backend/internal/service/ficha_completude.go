package service

import (
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"gorm.io/gorm"
)

// Completude da Ficha de Acompanhamento do Lote (Onda C2, D136): o que ja foi
// lancado e o que falta em cada uma das 4 paginas. A regra fica no pacote
// operacional (que conhece todas as tabelas da ficha); aqui ficam os tipos e
// o gancho usado pela regra de alerta "ficha incompleta".

// Situacoes de um item da ficha.
const (
	ItemFichaOK       = "ok"       // lancado
	ItemFichaParcial  = "parcial"  // lancado em parte (ex.: 3 de 5 pesagens ja devidas)
	ItemFichaFalta    = "falta"    // devido e sem lancamento
	ItemFichaOpcional = "opcional" // so se houver (medicamento, recebida de criador...)
	ItemFichaDepois   = "depois"   // ainda nao devido (fechamento, ciencias, pesagens futuras)
)

// ItemCompletude e um bloco da ficha.
type ItemCompletude struct {
	Chave     string `json:"chave"`
	Rotulo    string `json:"rotulo"`
	Situacao  string `json:"situacao"`
	Detalhe   string `json:"detalhe,omitempty"`
	Feitos    *int   `json:"feitos,omitempty"`
	Esperados *int   `json:"esperados,omitempty"`
}

// Pendente informa se o item conta como falta (falta ou parcial).
func (i ItemCompletude) Pendente() bool {
	return i.Situacao == ItemFichaFalta || i.Situacao == ItemFichaParcial
}

// PaginaCompletude e uma pagina da ficha.
type PaginaCompletude struct {
	Pagina    int              `json:"pagina"`
	Titulo    string           `json:"titulo"`
	Itens     []ItemCompletude `json:"itens"`
	Lancados  int              `json:"lancados"`  // itens ok
	Devidos   int              `json:"devidos"`   // itens ok + parcial + falta
	Pendentes int              `json:"pendentes"` // parcial + falta
}

// CompletudeFicha e a resposta de GET /lotes/:id/ficha/completude.
type CompletudeFicha struct {
	Paginas   []PaginaCompletude `json:"paginas"`
	Lancados  int                `json:"lancados"`
	Devidos   int                `json:"devidos"`
	Pendentes int                `json:"pendentes"`
	Pct       float64            `json:"percentual"`
	Completa  bool               `json:"completa"`
	// DiasParaAbate: dias ate a data prevista de abate (negativo = passou).
	DiasParaAbate int `json:"dias_para_abate"`
}

// Totalizar preenche os contadores das paginas e do total.
func (c *CompletudeFicha) Totalizar() {
	c.Lancados, c.Devidos, c.Pendentes = 0, 0, 0
	for i := range c.Paginas {
		p := &c.Paginas[i]
		p.Lancados, p.Devidos, p.Pendentes = 0, 0, 0
		for _, it := range p.Itens {
			switch it.Situacao {
			case ItemFichaOK:
				p.Lancados++
				p.Devidos++
			case ItemFichaParcial, ItemFichaFalta:
				p.Pendentes++
				p.Devidos++
			}
		}
		c.Lancados += p.Lancados
		c.Devidos += p.Devidos
		c.Pendentes += p.Pendentes
	}
	c.Pct = 100
	if c.Devidos > 0 {
		c.Pct = roundTo(float64(c.Lancados)/float64(c.Devidos)*100, 1)
	}
	c.Completa = c.Pendentes == 0
}

// ItensPendentes lista os rotulos pendentes, na ordem da ficha.
func (c *CompletudeFicha) ItensPendentes() []string {
	var out []string
	for _, p := range c.Paginas {
		for _, it := range p.Itens {
			if it.Pendente() {
				out = append(out, it.Rotulo)
			}
		}
	}
	return out
}

// CompletudeFichaFn calcula a completude da ficha (ligada pelo pacote
// operacional no registro das rotas; nil = alerta "ficha incompleta" desligado).
var CompletudeFichaFn func(db *gorm.DB, lote *model.Lote, hoje time.Time) (*CompletudeFicha, error)
