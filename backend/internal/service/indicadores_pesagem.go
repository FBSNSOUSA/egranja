package service

import (
	"fmt"
	"math"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
)

// Faixa plausivel do peso medio de um frango de corte (g). Fora dela, quase
// sempre e erro de unidade (kg digitado como g ou o contrario, DOM-018).
const (
	PesoAveMinG = 20
	PesoAveMaxG = 6000
)

// MontarPesagem converte o pedido da API numa pesagem com itens, metodo,
// peso medio, CV e uniformidade (D24). Pesos em gramas.
func MontarPesagem(loteID uuid.UUID, data time.Time, req dto.CreatePesagemRequest) (*model.Pesagem, error) {
	p := &model.Pesagem{LoteID: loteID, Data: data, IdadeProgramada: req.IdadeProgramada}
	invalida := func(msg string, det map[string]interface{}) error {
		return erroDominio(http.StatusUnprocessableEntity, CodePesagemInvalida, msg, det)
	}

	switch {
	case len(req.PesosG) > 0 && len(req.Items) > 0:
		return nil, invalida("Envie pesos_g (ave a ave) ou items (em grupo), nao os dois.", nil)
	case len(req.PesosG) > 0:
		if req.Metodo == model.PesagemGrupo {
			return nil, invalida("pesos_g e sempre pesagem ave a ave.", nil)
		}
		for i, g := range req.PesosG {
			if g < PesoAveMinG || g > PesoAveMaxG {
				return nil, invalida(fmt.Sprintf("Peso da ave %d fora da faixa (%d a %d g). Confira a unidade: o peso e em gramas.", i+1, PesoAveMinG, PesoAveMaxG),
					map[string]interface{}{"indice": i, "peso_g": g})
			}
			p.Items = append(p.Items, model.PesagemItem{Quantidade: 1, Peso: float64(g), PesoMedio: float64(g)})
		}
	case len(req.Items) > 0:
		for i, it := range req.Items {
			medio := float64(it.PesoG) / float64(it.Quantidade)
			if medio < PesoAveMinG || medio > PesoAveMaxG {
				return nil, invalida(fmt.Sprintf("Peso medio da amostra %d (%.0f g) fora da faixa (%d a %d g). Confira a unidade: o peso e em gramas.", i+1, medio, PesoAveMinG, PesoAveMaxG),
					map[string]interface{}{"indice": i, "peso_medio_g": medio})
			}
			p.Items = append(p.Items, model.PesagemItem{Quantidade: it.Quantidade, Peso: float64(it.PesoG), PesoMedio: medio})
		}
	default:
		return nil, invalida("Informe as aves pesadas: pesos_g (ave a ave) ou items (em grupo).", nil)
	}

	individuais := true
	for _, it := range p.Items {
		p.QuantidadeTotal += it.Quantidade
		p.PesoTotal += it.Peso
		if it.Quantidade != 1 {
			individuais = false
		}
	}
	if req.Metodo == model.PesagemAveAAve && !individuais {
		return nil, invalida("Na pesagem ave a ave cada item tem quantidade 1.", nil)
	}
	p.CalculaPesoMedio()
	p.PesoMedio = roundTo(p.PesoMedio, 2)

	p.Metodo = model.PesagemGrupo
	if individuais && req.Metodo != model.PesagemGrupo && len(p.Items) >= 2 {
		p.Metodo = model.PesagemAveAAve
		pesos := make([]float64, len(p.Items))
		for i, it := range p.Items {
			pesos[i] = it.Peso
		}
		_, p.CVPct, p.UniformidadePct = EstatisticaPesagem(pesos)
	}
	return p, nil
}

// DesvioPesagem devolve o padrao da linhagem na idade da pesagem e o desvio (%).
func DesvioPesagem(lote *model.Lote, data time.Time, pesoMedioG float64) (idade int, padrao, desvio *float64) {
	idade = model.DiasEntre(lote.DataAlojamento, data)
	if lote.Linhagem == nil {
		return idade, nil, nil
	}
	if v := benchmark.GetPesoPadrao(*lote.Linhagem, idade); v != nil && *v > 0 {
		padrao = ptr(math.Round(*v*10) / 10)
		desvio = ptr(roundTo((pesoMedioG-*v) / *v * 100, 1))
	}
	return idade, padrao, desvio
}
