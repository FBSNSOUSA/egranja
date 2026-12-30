package service

import (
	"sort"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
)

// Pesagem programada da ficha (D115, D116).

// Perfis de pesagem da ficha.
const (
	PerfilLeve   = "leve"
	PerfilPesado = "pesado"
)

// PlanosPesagem sao as idades programadas da ficha da integradora
// (PLAN_AGR_9014, "Pesagem do lote"). PADRAO A VALIDAR com a integradora e o
// veterinario, principalmente as idades do perfil pesado.
var PlanosPesagem = map[string][]int{
	PerfilLeve:   {7, 14, 21, 23, 25, 27, 28, 29},
	PerfilPesado: {7, 14, 21, 28, 35, 42, 49, 56},
}

// IdadeAbateLeveMax: lote com abate previsto ate esta idade e "leve" quando o
// perfil nao foi informado (a validar).
const IdadeAbateLeveMax = 35

// JanelaPesagemDias: uma pesagem sem idade programada vale para a idade do
// plano mais proxima ate esta distancia (dias).
const JanelaPesagemDias = 3

// PerfilPesagemLote devolve o perfil informado ou o derivado da idade prevista
// de abate, e a fonte (informado | derivado).
func PerfilPesagemLote(lote *model.Lote) (string, string) {
	if lote.PerfilPesagem != nil && (*lote.PerfilPesagem == PerfilLeve || *lote.PerfilPesagem == PerfilPesado) {
		return *lote.PerfilPesagem, "informado"
	}
	if model.DiasEntre(lote.DataAlojamento, lote.DataPrevistaAbate) <= IdadeAbateLeveMax {
		return PerfilLeve, "derivado"
	}
	return PerfilPesado, "derivado"
}

// SugerirIdadeProgramada devolve a idade do plano mais proxima da idade real
// (no empate, a menor), preferindo as ainda nao usadas. nil sem plano.
func SugerirIdadeProgramada(perfil string, idade int, usadas map[int]bool) *int {
	plano := PlanosPesagem[perfil]
	melhor, dist := -1, 1<<30
	for _, livre := range []bool{true, false} {
		for _, p := range plano {
			if livre && usadas[p] {
				continue
			}
			d := p - idade
			if d < 0 {
				d = -d
			}
			if d < dist || (d == dist && p < melhor) {
				melhor, dist = p, d
			}
		}
		if melhor >= 0 {
			break
		}
	}
	if melhor < 0 {
		return nil
	}
	return &melhor
}

// PesagemPlano e uma pesagem lida para o relatorio.
type PesagemPlano struct {
	ID              uuid.UUID
	Data            time.Time
	CriadaEm        time.Time
	IdadeProgramada *int
	Aves            int
	PesoMedioG      float64
}

// LinhaPlanoPesagem e uma linha da tabela "Pesagem do lote".
type LinhaPlanoPesagem struct {
	IdadeProgramada int        `json:"idade_programada"`
	DataPrevista    string     `json:"data_prevista"`
	Situacao        string     `json:"situacao"`          // realizada | hoje | pendente | atrasada
	Vinculo         string     `json:"vinculo,omitempty"` // informada | sugerida
	PesagemID       *uuid.UUID `json:"pesagem_id,omitempty"`
	DataReal        *string    `json:"data_real,omitempty"`
	IdadeReal       *int       `json:"idade_real,omitempty"`
	Aves            *int       `json:"aves,omitempty"`
	PesoMedioG      *float64   `json:"peso_medio_g,omitempty"`
	PesoPadraoG     *float64   `json:"peso_padrao_g,omitempty"`
	CA              *float64   `json:"ca,omitempty"`
	CAFonte         string     `json:"ca_fonte,omitempty"` // consumo_diario | estoque
	ConsumoKg       *float64   `json:"consumo_kg,omitempty"`
	AvesVivas       *int       `json:"aves_vivas,omitempty"`
}

// PlanoPesagemRelatorio e o planejado x realizado da pesagem.
type PlanoPesagemRelatorio struct {
	Perfil      string              `json:"perfil"`
	PerfilFonte string              `json:"perfil_fonte"`
	Planos      map[string][]int    `json:"planos"`
	Linhas      []LinhaPlanoPesagem `json:"linhas"`
	Extras      []LinhaPlanoPesagem `json:"extras"` // pesagens fora do plano
}

// MontarPlanoPesagem cruza o plano do perfil com as pesagens (funcao pura).
// Vinculo: a pesagem com a idade programada informada (a mais recente) ou,
// sem nenhuma, a pesagem sem idade programada mais proxima, ate
// JanelaPesagemDias. CA = consumo ate a data / (peso medio x aves vivas);
// sem consumo diario ate a data, usa o estoque (entradas liquidas ate a data,
// menos a sobra final se a data for a do fechamento ou depois) e marca a fonte.
func MontarPlanoPesagem(d DadosLote, perfil, fonte string, pes []PesagemPlano) PlanoPesagemRelatorio {
	rel := PlanoPesagemRelatorio{Perfil: perfil, PerfilFonte: fonte, Planos: PlanosPesagem,
		Linhas: []LinhaPlanoPesagem{}, Extras: []LinhaPlanoPesagem{}}
	sort.SliceStable(pes, func(i, j int) bool {
		if !pes[i].Data.Equal(pes[j].Data) {
			return pes[i].Data.Before(pes[j].Data)
		}
		return pes[i].CriadaEm.Before(pes[j].CriadaEm)
	})
	plano := PlanosPesagem[perfil]
	noPlano := map[int]bool{}
	for _, p := range plano {
		noPlano[p] = true
	}
	vinculo := map[int]int{} // idade programada -> indice da pesagem
	tipoVinc := map[int]string{}
	usada := map[int]bool{}
	for i, p := range pes {
		if p.IdadeProgramada != nil && noPlano[*p.IdadeProgramada] {
			vinculo[*p.IdadeProgramada] = i // a mais recente vence
			tipoVinc[*p.IdadeProgramada] = "informada"
		}
	}
	for _, i := range vinculo {
		usada[i] = true
	}
	for _, idadeP := range plano {
		if _, ok := vinculo[idadeP]; ok {
			continue
		}
		melhor, dist := -1, JanelaPesagemDias+1
		for i, p := range pes {
			if usada[i] || p.IdadeProgramada != nil {
				continue
			}
			dd := model.DiasEntre(d.DataAlojamento, p.Data) - idadeP
			if dd < 0 {
				dd = -dd
			}
			if dd < dist {
				melhor, dist = i, dd
			}
		}
		if melhor >= 0 {
			vinculo[idadeP] = melhor
			tipoVinc[idadeP] = "sugerida"
			usada[melhor] = true
		}
	}
	racao := agregarDias(d.ConsumoRacao)
	entradas := agregarDias(d.EntradasRacao)
	curva := benchmark.GetCurva(d.Linhagem, d.Sexo)
	preencher := func(l *LinhaPlanoPesagem, p PesagemPlano) {
		idade := model.DiasEntre(d.DataAlojamento, p.Data)
		l.PesagemID = ptr(p.ID)
		l.DataReal = ptr(diaChave(p.Data))
		l.IdadeReal = ptr(idade)
		l.Aves = ptr(p.Aves)
		l.PesoMedioG = ptr(roundTo(p.PesoMedioG, 1))
		if curva != nil {
			if padrao := benchmark.GetPesoPadrao(curva.Linhagem, idade); padrao != nil {
				l.PesoPadraoG = ptr(roundTo(*padrao, 1))
			}
		}
		vivas := vivasAte(d, p.Data)
		l.AvesVivas = ptr(vivas)
		consumo, fonteCA := somaAte(racao, p.Data), "consumo_diario"
		if consumo <= 0 {
			consumo, fonteCA = somaAte(entradas, p.Data), "estoque"
			if d.DataFinalizacao != nil && !p.Data.Before(*d.DataFinalizacao) {
				consumo -= d.SobraRacaoKg
			}
		}
		if consumo > 0 {
			l.ConsumoKg = ptr(roundTo(consumo, 3))
			if ca := CalcularCA(consumo, p.PesoMedioG, vivas); ca != nil {
				l.CA = ptr(roundTo(*ca, 3))
				l.CAFonte = fonteCA
			}
		}
	}
	for _, idadeP := range plano {
		prevista := d.DataAlojamento.AddDate(0, 0, idadeP)
		l := LinhaPlanoPesagem{IdadeProgramada: idadeP, DataPrevista: diaChave(prevista)}
		if i, ok := vinculo[idadeP]; ok {
			l.Situacao = "realizada"
			l.Vinculo = tipoVinc[idadeP]
			preencher(&l, pes[i])
		} else {
			switch {
			case prevista.Equal(d.Hoje):
				l.Situacao = "hoje"
			case prevista.Before(d.Hoje):
				l.Situacao = "atrasada"
			default:
				l.Situacao = "pendente"
			}
		}
		rel.Linhas = append(rel.Linhas, l)
	}
	ligadas := map[int]bool{}
	for _, i := range vinculo {
		ligadas[i] = true
	}
	for i, p := range pes {
		if ligadas[i] {
			continue
		}
		l := LinhaPlanoPesagem{Situacao: "realizada"}
		if p.IdadeProgramada != nil {
			l.IdadeProgramada = *p.IdadeProgramada
		}
		preencher(&l, p)
		rel.Extras = append(rel.Extras, l)
	}
	return rel
}
