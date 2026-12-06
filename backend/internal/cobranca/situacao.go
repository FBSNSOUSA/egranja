// Package cobranca implementa planos por faixa de galpoes, assinaturas,
// patrocinio, faturas, gateway de pagamento (Asaas e fake) e o bloqueio de
// escrita por inadimplencia (D84..D89, D97..D100).
//
// A regra de ouro (D88): a cobranca bloqueia so a ESCRITA de dados. Leitura e
// exportacao nunca dependem de pagamento.
package cobranca

import (
	"fmt"
	"strings"
	"time"
)

// Situacoes calculadas da conta (EstadoConta.situacao).
const (
	SituacaoLivre          = "livre"           // cobranca desligada (nenhum plano ativo)
	SituacaoTrial          = "trial"           // periodo de teste
	SituacaoAtiva          = "ativa"           // em dia
	SituacaoPatrocinada    = "patrocinada"     // coberta por organizacao ou tecnico
	SituacaoAvisoPagamento = "aviso_pagamento" // vencida ou teste acabou, dentro da carencia
	SituacaoCarencia       = "carencia"        // patrocinio encerrado, dentro da carencia
	SituacaoBloqueada      = "bloqueada"       // escrita bloqueada
)

// Status persistidos da assinatura.
const (
	StatusTrial       = "trial"
	StatusAtiva       = "ativa"
	StatusPatrocinada = "patrocinada"
	StatusCarencia    = "carencia"
	StatusCancelada   = "cancelada"
)

// Entrada reune o que a avaliacao precisa (tudo ja lido do banco).
type Entrada struct {
	Hoje              time.Time
	CobrancaDesligada bool
	// Assinatura propria (para o produtor sem linha, o service monta um trial
	// virtual a partir da data de cadastro).
	Status       string
	TrialAte     *time.Time
	PeriodoFim   *time.Time
	CarenciaAte  *time.Time
	VencidaDesde *time.Time // fatura pendente mais antiga ja vencida
	// Patrocinio ativo (nil = nao patrocinado).
	Patrocinio *EntradaPatrocinio
	// CarenciaDias e a carencia de inadimplencia (parametro do admin).
	CarenciaDias int
}

// EntradaPatrocinio descreve o patrocinador.
type EntradaPatrocinio struct {
	Nome         string
	VencidaDesde *time.Time // fatura consolidada pendente mais antiga vencida
}

// Resultado e a situacao calculada.
type Resultado struct {
	Situacao        string
	EscritaLiberada bool
	Aviso           string
}

const msgDados = "Seus dados continuam disponíveis para consulta e exportação."

// Avaliar calcula a situacao da conta (funcao pura, testada em tabela).
func Avaliar(e Entrada) Resultado {
	hoje := dia(e.Hoje)
	if e.CobrancaDesligada {
		return Resultado{Situacao: SituacaoLivre, EscritaLiberada: true}
	}
	limite := func(v time.Time) time.Time { return dia(v).AddDate(0, 0, e.CarenciaDias) }

	if p := e.Patrocinio; p != nil {
		if p.VencidaDesde != nil && dia(*p.VencidaDesde).Before(hoje) {
			fim := limite(*p.VencidaDesde)
			if hoje.After(fim) {
				return Resultado{SituacaoBloqueada, false, fmt.Sprintf(
					"O plano patrocinado por %s está com pagamento pendente e os novos registros estão pausados. %s Fale com o patrocinador ou assine por conta própria em Meu plano.",
					p.Nome, msgDados)}
			}
			return Resultado{SituacaoAvisoPagamento, true, fmt.Sprintf(
				"O plano patrocinado por %s está com pagamento pendente. Os registros continuam liberados até %s.",
				p.Nome, DataBR(fim))}
		}
		return Resultado{Situacao: SituacaoPatrocinada, EscritaLiberada: true}
	}

	// Fatura propria vencida vale para qualquer status com cobranca.
	if e.VencidaDesde != nil && dia(*e.VencidaDesde).Before(hoje) &&
		(e.Status == StatusAtiva || e.Status == StatusCancelada) {
		fim := limite(*e.VencidaDesde)
		if hoje.After(fim) {
			return Resultado{SituacaoBloqueada, false,
				"Há uma fatura vencida e os novos registros estão pausados. " + msgDados + " Pague a fatura em Meu plano para voltar a registrar."}
		}
		return Resultado{SituacaoAvisoPagamento, true, fmt.Sprintf(
			"Há uma fatura vencida. Pague até %s para não pausar os novos registros.", DataBR(fim))}
	}

	switch e.Status {
	case StatusTrial:
		if e.TrialAte == nil || !hoje.After(dia(*e.TrialAte)) {
			r := Resultado{Situacao: SituacaoTrial, EscritaLiberada: true}
			if e.TrialAte != nil {
				if n := int(dia(*e.TrialAte).Sub(hoje).Hours()/24) + 1; n <= 5 {
					r.Aviso = fmt.Sprintf("Seu período de teste termina em %s. Escolha um plano para continuar registrando sem interrupção.", plural(n, "dia", "dias"))
				}
			}
			return r
		}
		fim := limite(*e.TrialAte)
		if hoje.After(fim) {
			return Resultado{SituacaoBloqueada, false,
				"Seu período de teste terminou e os novos registros estão pausados. " + msgDados + " Escolha um plano em Meu plano para continuar."}
		}
		return Resultado{SituacaoAvisoPagamento, true, fmt.Sprintf(
			"Seu período de teste terminou. Assine um plano até %s para continuar registrando.", DataBR(fim))}
	case StatusCarencia, StatusPatrocinada:
		// Patrocinada sem patrocinio ativo e um estado transitorio: trata como carencia.
		if e.CarenciaAte != nil && !hoje.After(dia(*e.CarenciaAte)) {
			return Resultado{SituacaoCarencia, true, fmt.Sprintf(
				"O patrocínio do seu plano terminou. Assine um plano até %s para continuar registrando.", DataBR(*e.CarenciaAte))}
		}
		return Resultado{SituacaoBloqueada, false,
			"O patrocínio do seu plano terminou e os novos registros estão pausados. " + msgDados + " Escolha um plano em Meu plano para continuar."}
	case StatusCancelada:
		fim := e.PeriodoFim
		if fim == nil {
			fim = e.TrialAte
		}
		if fim != nil && hoje.Before(dia(*fim)) {
			return Resultado{SituacaoAtiva, true, fmt.Sprintf(
				"Assinatura cancelada. Os registros ficam liberados até %s.", DataBR(dia(*fim).AddDate(0, 0, -1)))}
		}
		return Resultado{SituacaoBloqueada, false,
			"Sua assinatura foi cancelada e os novos registros estão pausados. " + msgDados + " Assine um plano em Meu plano para voltar a registrar."}
	default: // ativa
		return Resultado{Situacao: SituacaoAtiva, EscritaLiberada: true}
	}
}

// PlanoFaixa e o minimo que a escolha de faixa precisa saber de um plano.
type PlanoFaixa struct {
	ID         string
	MaxGalpoes *int
	Preco      int64
	Ordem      int
}

// EscolherFaixa devolve o indice do menor plano (por faixa, depois preco) que
// comporta n galpoes; -1 se nenhum comporta. Usado no patrocinio (a faixa sai
// do total de galpoes patrocinados, D86) e na sugestao de upgrade.
func EscolherFaixa(planos []PlanoFaixa, n int) int {
	best := -1
	for i, p := range planos {
		if p.MaxGalpoes != nil && *p.MaxGalpoes < n {
			continue
		}
		if best < 0 || menorFaixa(p, planos[best]) {
			best = i
		}
	}
	return best
}

func menorFaixa(a, b PlanoFaixa) bool {
	switch {
	case a.MaxGalpoes == nil && b.MaxGalpoes != nil:
		return false
	case a.MaxGalpoes != nil && b.MaxGalpoes == nil:
		return true
	case a.MaxGalpoes != nil && b.MaxGalpoes != nil && *a.MaxGalpoes != *b.MaxGalpoes:
		return *a.MaxGalpoes < *b.MaxGalpoes
	}
	return a.Preco < b.Preco
}

// dia trunca para a meia-noite UTC do dia civil (as colunas DATE vem assim).
func dia(t time.Time) time.Time {
	return time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, time.UTC)
}

// DataBR formata dd/mm/aaaa.
func DataBR(t time.Time) string { return t.Format("02/01/2006") }

// Reais formata centavos em pt-BR: R$ 1.234,56.
func Reais(centavos int64) string {
	neg := centavos < 0
	if neg {
		centavos = -centavos
	}
	inteiro, frac := centavos/100, centavos%100
	s := fmt.Sprintf("%d", inteiro)
	var b strings.Builder
	for i, r := range s {
		if i > 0 && (len(s)-i)%3 == 0 {
			b.WriteByte('.')
		}
		b.WriteRune(r)
	}
	out := fmt.Sprintf("R$ %s,%02d", b.String(), frac)
	if neg {
		out = "-" + out
	}
	return out
}

func plural(n int, um, varios string) string {
	if n == 1 {
		return "1 " + um
	}
	return fmt.Sprintf("%d %s", n, varios)
}
