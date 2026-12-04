package operacional

import (
	"fmt"
	"math"
)

// Motor de remuneracao (L2, reutilizavel): dada uma regra e a producao do
// lote, devolve o valor a receber. Sem I/O, para ser reaproveitado pela
// previsao da Integradora (J1) e pelo simulador do lote.

// Tipos de regra de remuneracao.
const (
	RegraPorKg  = "por_kg"  // peso total entregue x valor por kg
	RegraPorAve = "por_ave" // aves entregues x valor por ave
	RegraPorIEP = "por_iep" // kg x (base + (IEP - IEPBase) x valor por ponto), minimo zero
	RegraFixa   = "fixa"    // valor fixo por lote
)

// Regra descreve como o lote e pago.
type Regra struct {
	Tipo             string  `json:"tipo" validate:"omitempty,oneof=por_kg por_ave por_iep fixa"`
	ValorPorKg       float64 `json:"valor_por_kg" validate:"gte=0"`
	ValorPorAve      float64 `json:"valor_por_ave" validate:"gte=0"`
	ValorFixo        float64 `json:"valor_fixo" validate:"gte=0"`
	IEPBase          float64 `json:"iep_base" validate:"gte=0"`
	ValorPorPontoIEP float64 `json:"valor_por_ponto_iep" validate:"gte=0"` // R$/kg por ponto de IEP
}

// EntradaRemuneracao e a producao entregue.
type EntradaRemuneracao struct {
	PesoKg float64
	Aves   int
	IEP    *float64
}

// Remunerar aplica a regra. O resultado e arredondado em centavos.
func Remunerar(r Regra, in EntradaRemuneracao) (float64, error) {
	var v float64
	switch r.Tipo {
	case RegraPorKg:
		v = in.PesoKg * r.ValorPorKg
	case RegraPorAve:
		v = float64(in.Aves) * r.ValorPorAve
	case RegraPorIEP:
		if in.IEP == nil {
			return 0, invalido("A regra por IEP precisa do IEP projetado, que depende de peso, CA e mortalidade validos.")
		}
		porKg := r.ValorPorKg + (*in.IEP-r.IEPBase)*r.ValorPorPontoIEP
		if porKg < 0 {
			porKg = 0
		}
		v = in.PesoKg * porKg
	case RegraFixa:
		v = r.ValorFixo
	default:
		return 0, invalido(fmt.Sprintf("Tipo de remuneracao desconhecido: %q.", r.Tipo))
	}
	return Centavos(v), nil
}

// Centavos arredonda para duas casas (numeric(14,2)).
func Centavos(v float64) float64 { return math.Round(v*100) / 100 }
