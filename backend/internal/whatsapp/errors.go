package whatsapp

import (
	"errors"
	"math/rand"
	"time"
)

// Acao decide o que o outbox faz com um erro da Graph API (diag §4.5).
type Acao int

// Acoes possiveis.
const (
	AcaoRetry           Acao = iota // transitorio: backoff exponencial com jitter (max 5 tentativas)
	AcaoRetryPar                    // 131056: mesmo destinatario em sequencia, espera >= 6 s
	AcaoRetryMidia                  // 131053: 1 retry de midia
	AcaoFalhar                      // falha definitiva sem efeito colateral
	AcaoJanela24h                   // 131047: fora da janela; reenviar como template
	AcaoNaoEntregavel               // 131026/133010: marcar destinatario
	AcaoOptOut                      // 131050: usuario parou mensagens de marketing
	AcaoPausarFila                  // 131048: qualidade/spam; pausa e alerta
	AcaoAlertarTemplate             // 132xxx: template quebrado; alerta o ops
	AcaoAlertarBug                  // 100/131008/131009: parametro invalido; alerta
	AcaoPararWorker                 // 190, 131031, 368, 131042: token/conta; para tudo
)

// MaxTentativas e o teto de envios de uma mensagem do outbox.
const MaxTentativas = 5

// Classificar mapeia o erro para a acao.
func Classificar(err error) Acao {
	var ge *GraphError
	if !errors.As(err, &ge) {
		return AcaoRetry
	}
	if ge.Transporte {
		return AcaoRetry
	}
	switch ge.Code {
	case 131047:
		return AcaoJanela24h
	case 131026, 133010:
		return AcaoNaoEntregavel
	case 130429:
		return AcaoRetry
	case 131056:
		return AcaoRetryPar
	case 131048:
		return AcaoPausarFila
	case 131049:
		return AcaoFalhar
	case 131050:
		return AcaoOptOut
	case 132000, 132001, 132005, 132007, 132012, 132015:
		return AcaoAlertarTemplate
	case 131008, 131009, 100:
		return AcaoAlertarBug
	case 131053:
		return AcaoRetryMidia
	case 190, 131031, 368, 131042:
		return AcaoPararWorker
	case 131000, 1, 2:
		return AcaoRetry
	}
	if ge.HTTPStatus >= 500 || ge.HTTPStatus == 429 {
		return AcaoRetry
	}
	return AcaoFalhar
}

// Backoff calcula a espera da tentativa n (1, 2, 4 s ... teto de 5 min) com
// jitter de ate 20 %.
func Backoff(tentativa int, rnd *rand.Rand) time.Duration {
	if tentativa < 1 {
		tentativa = 1
	}
	d := time.Second << uint(tentativa-1)
	if d > 5*time.Minute || d <= 0 {
		d = 5 * time.Minute
	}
	if rnd != nil {
		d += time.Duration(rnd.Int63n(int64(d)/5 + 1))
	}
	return d
}
