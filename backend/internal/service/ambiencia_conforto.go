package service

import "math"

// Faixa de conforto termico por idade (Onda B2, D123). Segue o grafico da
// ficha da integradora (PLAN_AGR_9014, pagina 3): de 30-32 °C no alojamento
// cai em linha reta ate 20-24 °C aos 30 dias e fica constante depois. Umidade
// relativa com linha de referencia em 55%. PADRAO A VALIDAR PELO VETERINARIO:
// ponto de partida, nunca recomendacao de manejo.
const (
	ConfortoVersao     = "2026-12-a-validar-pelo-veterinario"
	ConfortoDiaFinal   = 30
	ConfortoMinInicial = 30.0
	ConfortoMaxInicial = 32.0
	ConfortoMinFinal   = 20.0
	ConfortoMaxFinal   = 24.0
	URReferencia       = 55.0
	// Faixa de umidade usada so para sugerir acao (a validar).
	URMinAceitavel = 50.0
	URMaxAceitavel = 70.0
)

// Equipamentos da grade de acoes da ficha (D124), na ordem do papel.
var EquipamentosAmbiente = []string{"exaustor", "nebulizador", "ventilador", "cortina", "aquecedor"}

// FaixaConforto devolve a temperatura minima e maxima de conforto na idade.
func FaixaConforto(idade int) (min, max float64) {
	if idade < 0 {
		idade = 0
	}
	if idade >= ConfortoDiaFinal {
		return ConfortoMinFinal, ConfortoMaxFinal
	}
	f := float64(idade) / ConfortoDiaFinal
	r := func(v float64) float64 { return math.Round(v*10) / 10 }
	return r(ConfortoMinInicial + (ConfortoMinFinal-ConfortoMinInicial)*f),
		r(ConfortoMaxInicial + (ConfortoMaxFinal-ConfortoMaxInicial)*f)
}

// DesvioAmbiente classifica o dia: "acima", "abaixo" ou "" (dentro da
// faixa ou sem medicao). Acima ganha quando os dois acontecem.
func DesvioAmbiente(idade int, tmin, tmax *float64) string {
	fmin, fmax := FaixaConforto(idade)
	switch {
	case tmax != nil && *tmax > fmax:
		return "acima"
	case tmin != nil && *tmin < fmin:
		return "abaixo"
	}
	return ""
}

// DesvioUmidade: "alta", "baixa" ou "".
func DesvioUmidade(umin, umax *float64) string {
	switch {
	case umax != nil && *umax > URMaxAceitavel:
		return "alta"
	case umin != nil && *umin < URMinAceitavel:
		return "baixa"
	}
	return ""
}

// SugerirAcoes sugere os equipamentos para o desvio do dia (D124): calor ->
// exaustor, ventilador, nebulizador e cortina (abrir); frio -> aquecedor e
// cortina (fechar); umidade alta -> exaustor; umidade baixa -> nebulizador.
// So sugestao: quem decide e o produtor e o tecnico.
func SugerirAcoes(temp, umid string) []string {
	set := map[string]bool{}
	switch temp {
	case "acima":
		set["exaustor"], set["ventilador"], set["nebulizador"], set["cortina"] = true, true, true, true
	case "abaixo":
		set["aquecedor"], set["cortina"] = true, true
	}
	switch umid {
	case "alta":
		set["exaustor"] = true
	case "baixa":
		if temp != "abaixo" {
			set["nebulizador"] = true
		}
	}
	out := []string{}
	for _, e := range EquipamentosAmbiente {
		if set[e] {
			out = append(out, e)
		}
	}
	return out
}
