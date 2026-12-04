package sanidade

import (
	"strings"
	"time"
	"unicode"
)

// JanelaVazioSanitario e o intervalo minimo, em horas, entre o ultimo contato
// do visitante com outras aves e a entrada na granja (REQ-006).
const JanelaVazioSanitario = 48

// mascarar troca por '*' todo caractere alfanumerico, exceto os ultimos
// "visiveis"; pontuacao e mantida.
func mascarar(s string, visiveis int) string {
	runes := []rune(strings.TrimSpace(s))
	total := 0
	for _, r := range runes {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			total++
		}
	}
	if total == 0 {
		return string(runes)
	}
	// Entrada ja mascarada (tem '*') nao encolhe de novo: a funcao e idempotente.
	if !strings.ContainsRune(string(runes), '*') && visiveis > total/2 {
		visiveis = total / 2 // identificadores curtos nao ficam quase inteiros a mostra
	}
	restantes := visiveis
	for i := len(runes) - 1; i >= 0; i-- {
		r := runes[i]
		if !(unicode.IsLetter(r) || unicode.IsDigit(r)) {
			continue
		}
		if restantes > 0 {
			restantes--
			continue
		}
		runes[i] = '*'
	}
	return string(runes)
}

// MascararDocumento guarda so os ultimos 4 caracteres do documento (D62).
// Entrada ja mascarada permanece igual (idempotente).
func MascararDocumento(doc string) string { return mascarar(doc, 4) }

// MascararPlaca mostra so os ultimos 3 caracteres da placa. Usada nas
// respostas para tecnico e visualizador (D62).
func MascararPlaca(placa string) string { return mascarar(placa, 3) }

// Avaliacao48h e o resultado da regra do vazio sanitario para um visitante.
type Avaliacao48h struct {
	Alerta bool
	// Horas entre o ultimo contato com aves e a entrada. Nulo se nao informado.
	Horas *float64
}

// AvaliarVisitante aplica a regra de 48 h: ha alerta quando o visitante teve
// contato com aves menos de 48 h antes de entrar. O contato e uma data (sem
// hora): conta-se do fim do dia informado, que e o caso mais favoravel ao
// visitante; se mesmo assim a janela nao fechou, o alerta e certo.
func AvaliarVisitante(entrada time.Time, ultimoContato *time.Time) Avaliacao48h {
	if ultimoContato == nil {
		return Avaliacao48h{}
	}
	y, m, d := ultimoContato.Date()
	fimDoDia := time.Date(y, m, d, 23, 59, 59, 0, time.UTC)
	h := entrada.UTC().Sub(fimDoDia).Hours()
	if h < 0 {
		h = 0
	}
	return Avaliacao48h{Alerta: h < JanelaVazioSanitario, Horas: &h}
}
