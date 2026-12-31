package service

import (
	"fmt"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
)

// Limiares dos alertas da especificacao §4.10.
const (
	LimiteMortalidadeDiaPct       = 0.5  // CRITICA
	LimiteMortalidadeAcumuladaPct = 3.0  // ALTA
	LimitePesoAbaixoPct           = 90.0 // ALTA (% do padrao)
	LimitePesoMuitoAbaixoPct      = 80.0 // CRITICA
	LimiteQuedaAguaPct            = 15.0 // CRITICA
	LimiteRelacaoAguaRacaoMin     = 1.6  // MEDIA
	LimiteRelacaoAguaRacaoMax     = 2.0
	LimiteEstoqueRacaoDias        = 2.0 // ALTA
	LimiteDiasSemPesagem          = 8   // MEDIA
	HoraLimiteChecklist           = 20  // MEDIA
	LimiteDiasProximoAbate        = 5   // MEDIA
	// LimiteDiasFichaIncompleta: a ficha com pendencias a ate 7 dias do abate
	// previsto gera alerta (D138, padrao a validar com a integradora).
	LimiteDiasFichaIncompleta = 7 // MEDIA
)

// Tipos de alerta.
const (
	AlertaMortalidadeDiaria    = "mortalidade_diaria"
	AlertaMortalidadeAcumulada = "mortalidade_acumulada"
	AlertaPesoAbaixo           = "peso_abaixo"
	AlertaPesoMuitoAbaixo      = "peso_muito_abaixo"
	AlertaQuedaAgua            = "queda_consumo_agua"
	AlertaRelacaoAguaRacao     = "relacao_agua_racao"
	AlertaRacaoAcabando        = "racao_acabando"
	AlertaPesagemAtrasada      = "pesagem_atrasada"
	AlertaChecklistPendente    = "checklist_pendente"
	AlertaChecklistIncompleto  = "checklist_incompleto"
	AlertaProximoAbate         = "proximo_abate"
	AlertaCarenciaAbate        = "carencia_abate"        // DOM-013
	AlertaMortalidadeSemanal   = "mortalidade_semanal"   // DOM-022 (tabela 5.6)
	AlertaNotificacaoSanitaria = "notificacao_sanitaria" // DOM-022 (> 10%)
	AlertaFichaIncompleta      = "ficha_incompleta"      // D138
)

// EstadoChecklist resume o checklist do dia.
type EstadoChecklist struct {
	Existe     bool
	Completado bool
	Pct        float64
}

// EntradaAlertas e tudo o que as regras precisam (sem banco).
type EntradaAlertas struct {
	Dados        DadosLote
	Indicadores  *dto.LoteIndicadoresResponse
	AgoraLocal   time.Time // instante atual no fuso da granja (D27)
	Checklist    EstadoChecklist
	Medicamentos []model.Medicamento // tratamentos do lote; regra de carencia do P2-E
	GalpaoNome   string
	// Ficha: completude da ficha da integradora (D138); nil = sem a regra.
	Ficha *CompletudeFicha
}

func br(v float64, casas int) string {
	return strings.Replace(fmt.Sprintf("%.*f", casas, v), ".", ",", 1)
}

// AvaliarAlertas aplica as 10 regras da §4.10 e as regras extras de carencia
// (DOM-013) e mortalidade semanal/notificacao sanitaria (DOM-022). Lote
// finalizado nao gera alerta.
func AvaliarAlertas(e EntradaAlertas) []Alerta {
	d, ind := e.Dados, e.Indicadores
	if d.DataFinalizacao != nil || ind == nil {
		return nil
	}
	var out []Alerta
	add := func(tipo string, pr AlertaPrioridade, cond, msg string, valor, limite *float64) {
		out = append(out, Alerta{
			Tipo: tipo, Prioridade: pr, Condicao: cond, Mensagem: msg,
			GalpaoNome: e.GalpaoNome, Valor: valor, Limite: limite, DiasDeVida: ind.DiasDeVida,
		})
	}
	hoje := d.Hoje
	ontem := hoje.AddDate(0, 0, -1)

	// 1. Mortalidade do dia > 0,5% das aves vivas no inicio do dia.
	mortesHoje := baixasEntre(d.Baixas, hoje, hoje)
	if mortesHoje > 0 {
		vivasInicio := vivasAte(d, ontem)
		if vivasInicio > 0 {
			pct := float64(mortesHoje) / float64(vivasInicio) * 100
			if pct > LimiteMortalidadeDiaPct {
				add(AlertaMortalidadeDiaria, PrioridadeCritica,
					fmt.Sprintf("Mortalidade do dia: %s%% (> %s%%)", br(pct, 2), br(LimiteMortalidadeDiaPct, 1)),
					fmt.Sprintf("Mortalidade alta hoje: %d aves (%s%% das vivas). Verificar urgentemente.", mortesHoje, br(pct, 2)),
					ptr(roundTo(pct, 3)), ptr(LimiteMortalidadeDiaPct))
			}
		}
	}

	// 2. Mortalidade acumulada > 3% do lote.
	if d.Quantidade > 0 {
		pct := float64(ind.MortalidadeTotal) / float64(d.Quantidade) * 100
		if pct > LimiteMortalidadeAcumuladaPct {
			add(AlertaMortalidadeAcumulada, PrioridadeAlta,
				fmt.Sprintf("Mortalidade acumulada: %s%% (> %s%%)", br(pct, 2), br(LimiteMortalidadeAcumuladaPct, 1)),
				fmt.Sprintf("Mortalidade acumulada acima de 3%%: %d aves (%s%%).", ind.MortalidadeTotal, br(pct, 2)),
				ptr(roundTo(pct, 3)), ptr(LimiteMortalidadeAcumuladaPct))
		}
		// DOM-022: > 10% exige notificacao a autoridade sanitaria se sem causa definida.
		if pct > benchmark.LimiteNotificacaoSanitariaPct {
			add(AlertaNotificacaoSanitaria, PrioridadeCritica,
				fmt.Sprintf("Mortalidade acumulada %s%% (> 10%%)", br(pct, 2)),
				"Mortalidade acima de 10%: sem causa definida, a notificacao a autoridade sanitaria e obrigatoria (PNSA/MAPA).",
				ptr(roundTo(pct, 3)), ptr(benchmark.LimiteNotificacaoSanitariaPct))
		}
	}

	// 3 e 4. Peso (na idade da pesagem, D21) < 90% / < 80% do padrao.
	if ind.DesvioPesoPct != nil && ind.IdadePesagem != nil {
		pctPadrao := 100 + *ind.DesvioPesoPct
		if pctPadrao < LimitePesoMuitoAbaixoPct {
			add(AlertaPesoMuitoAbaixo, PrioridadeCritica,
				fmt.Sprintf("Peso a %s%% do padrao no dia %d (< 80%%)", br(pctPadrao, 1), *ind.IdadePesagem),
				fmt.Sprintf("Peso muito abaixo do padrao da linhagem (%s%% aos %d dias). Verificar nutricao e sanidade.", br(pctPadrao, 1), *ind.IdadePesagem),
				ptr(pctPadrao), ptr(LimitePesoMuitoAbaixoPct))
		} else if pctPadrao < LimitePesoAbaixoPct {
			add(AlertaPesoAbaixo, PrioridadeAlta,
				fmt.Sprintf("Peso a %s%% do padrao no dia %d (< 90%%)", br(pctPadrao, 1), *ind.IdadePesagem),
				fmt.Sprintf("Peso abaixo do padrao da linhagem (%s%% aos %d dias). Avaliar manejo nutricional.", br(pctPadrao, 1), *ind.IdadePesagem),
				ptr(pctPadrao), ptr(LimitePesoAbaixoPct))
		}
	}

	// 5. Queda de agua > 15% vs dia anterior: totais por dia (DOM-011), o dia
	// mais recente tem que ser hoje ou ontem e o anterior, o dia imediatamente antes.
	agua := agregarDias(d.Agua)
	if n := len(agua); n >= 2 {
		atual, anterior := agua[n-1], agua[n-2]
		recente := atual.Data.Equal(hoje) || atual.Data.Equal(ontem)
		consecutivo := model.DiasEntre(anterior.Data, atual.Data) == 1
		if recente && consecutivo && anterior.Valor > 0 {
			queda := (anterior.Valor - atual.Valor) / anterior.Valor * 100
			if queda > LimiteQuedaAguaPct {
				add(AlertaQuedaAgua, PrioridadeCritica,
					fmt.Sprintf("Queda de %s%% no consumo de agua (> 15%%)", br(queda, 1)),
					fmt.Sprintf("Consumo de agua caiu %s%% de %s para %s (%s L -> %s L). Verificar bebedouros e saude das aves.",
						br(queda, 1), anterior.Data.Format("02/01"), atual.Data.Format("02/01"), br(anterior.Valor, 0), br(atual.Valor, 0)),
					ptr(roundTo(queda, 2)), ptr(LimiteQuedaAguaPct))
			}
		}
	}

	// 6. Relacao agua/racao do dia fora de 1,6-2,0 (DOM-010), so com dado recente.
	if ind.RelacaoAguaRacao != nil && ind.DataAgua != nil && !ind.DataAgua.Before(ontem) {
		rel := *ind.RelacaoAguaRacao
		if rel < LimiteRelacaoAguaRacaoMin || rel > LimiteRelacaoAguaRacaoMax {
			add(AlertaRelacaoAguaRacao, PrioridadeMedia,
				fmt.Sprintf("Relacao agua/racao de %s: %s (fora de 1,6-2,0)", ind.DataAgua.Format("02/01"), br(rel, 2)),
				fmt.Sprintf("Relacao agua/racao anormal: %s (esperado entre 1,6 e 2,0). Pode indicar problema sanitario ou de manejo.", br(rel, 2)),
				ptr(rel), nil)
		}
	}

	// 7. Racao acabando: estoque < 2 dias pelo consumo dos ultimos 3 dias (D28).
	if ind.DiasEstoqueRacao != nil && *ind.DiasEstoqueRacao < LimiteEstoqueRacaoDias {
		saldo := 0.0
		if ind.SaldoRacaoKg != nil {
			saldo = *ind.SaldoRacaoKg
		}
		add(AlertaRacaoAcabando, PrioridadeAlta,
			fmt.Sprintf("Estoque para %s dias (< 2 dias)", br(*ind.DiasEstoqueRacao, 1)),
			fmt.Sprintf("Estoque de racao para %s dias (%s kg) no consumo atual. Solicitar novo recebimento.", br(*ind.DiasEstoqueRacao, 1), br(saldo, 0)),
			ind.DiasEstoqueRacao, ptr(LimiteEstoqueRacaoDias))
	}

	// 8. Pesagem nao registrada ha mais de 8 dias.
	if ind.DiasDesdePesagem == nil {
		if ind.DiasDeVida > LimiteDiasSemPesagem {
			add(AlertaPesagemAtrasada, PrioridadeMedia,
				fmt.Sprintf("Nenhuma pesagem em %d dias de vida (> 8)", ind.DiasDeVida),
				fmt.Sprintf("Nenhuma pesagem registrada em %d dias de lote. Faca uma pesagem para acompanhar o desenvolvimento.", ind.DiasDeVida),
				ptr(float64(ind.DiasDeVida)), ptr(float64(LimiteDiasSemPesagem)))
		}
	} else if *ind.DiasDesdePesagem > LimiteDiasSemPesagem {
		add(AlertaPesagemAtrasada, PrioridadeMedia,
			fmt.Sprintf("Ultima pesagem ha %d dias (> 8)", *ind.DiasDesdePesagem),
			fmt.Sprintf("Ultima pesagem ha %d dias. Faca uma nova pesagem para acompanhar o lote.", *ind.DiasDesdePesagem),
			ptr(float64(*ind.DiasDesdePesagem)), ptr(float64(LimiteDiasSemPesagem)))
	}

	// 9. Checklist nao completado ate as 20h (hora local da granja).
	if e.AgoraLocal.Hour() >= HoraLimiteChecklist {
		if !e.Checklist.Existe {
			add(AlertaChecklistPendente, PrioridadeMedia, "Checklist diario nao preenchido ate as 20h",
				"O checklist diário de manejo não foi preenchido hoje.", nil, nil)
		} else if !e.Checklist.Completado {
			add(AlertaChecklistIncompleto, PrioridadeMedia,
				fmt.Sprintf("Checklist %s%% completo apos as 20h", br(e.Checklist.Pct, 0)),
				fmt.Sprintf("O checklist diário está %s%% completo. Finalize os itens pendentes.", br(e.Checklist.Pct, 0)),
				ptr(e.Checklist.Pct), nil)
		}
	}

	// 10. Faltam menos de 5 dias para a data prevista de abate.
	faltam := model.DiasEntre(hoje, d.DataPrevistaAbate)
	if faltam >= 0 && faltam < LimiteDiasProximoAbate {
		add(AlertaProximoAbate, PrioridadeMedia,
			fmt.Sprintf("Faltam %d dias para o abate previsto (< 5)", faltam),
			fmt.Sprintf("Lote a %d dias da data prevista de abate (%s). Preparar a apanha e o jejum alimentar.", faltam, d.DataPrevistaAbate.Format("02/01/2006")),
			ptr(float64(faltam)), ptr(float64(LimiteDiasProximoAbate)))
	}

	// D138: ficha da integradora com pendencias a ate 7 dias do abate previsto
	// (ou depois dele, com o lote ainda ativo).
	if f := e.Ficha; f != nil && f.Pendentes > 0 && faltam <= LimiteDiasFichaIncompleta {
		itens := f.ItensPendentes()
		lista := itens
		if len(lista) > 4 {
			lista = append(append([]string{}, lista[:4]...), fmt.Sprintf("mais %d", len(itens)-4))
		}
		quando := fmt.Sprintf("a %d dias do abate previsto", faltam)
		switch {
		case faltam == 0:
			quando = "no dia do abate previsto"
		case faltam < 0:
			quando = "depois do abate previsto"
		}
		add(AlertaFichaIncompleta, PrioridadeMedia,
			fmt.Sprintf("Ficha do lote com %s %s", Plural(f.Pendentes, "pendência", "pendências"), quando),
			fmt.Sprintf("Ficha incompleta: falta lançar %s. A ficha volta para a integradora no 1º caminhão.", strings.Join(lista, ", ")),
			ptr(float64(f.Pendentes)), nil)
	}

	// DOM-013 / D26: medicamento cuja carencia passa da data prevista de abate.
	if _, em := sanidade.CalcularCarencia(e.Medicamentos, d.DataPrevistaAbate); len(em) > 0 {
		nomes := make([]string, 0, len(em))
		for _, m := range em {
			if m.LiberacaoEm != nil {
				nomes = append(nomes, fmt.Sprintf("%s (liberacao %s)", m.Nome, m.LiberacaoEm.Format("02/01/2006")))
			} else {
				nomes = append(nomes, m.Nome+" (em tratamento)")
			}
		}
		add(AlertaCarenciaAbate, PrioridadeAlta, "Carencia de medicamento ultrapassa a data prevista de abate",
			fmt.Sprintf("Carencia ativa na data prevista de abate (%s): %s. O abate antes da liberacao exige justificativa.",
				d.DataPrevistaAbate.Format("02/01/2006"), strings.Join(nomes, "; ")),
			ptr(float64(len(em))), nil)
	}

	// DOM-022: mortalidade da semana atual acima da tabela 5.6.
	semana := benchmark.SemanaDeVida(ind.DiasDeVida)
	limSemana, _ := benchmark.MortalidadeAceitavel(semana)
	inicio := d.DataAlojamento.AddDate(0, 0, 7*(semana-1)+1)
	if semana == 1 {
		inicio = d.DataAlojamento
	}
	if d.Quantidade > 0 {
		pct := float64(baixasEntre(d.Baixas, inicio, hoje)) / float64(d.Quantidade) * 100
		if pct > limSemana {
			add(AlertaMortalidadeSemanal, PrioridadeMedia,
				fmt.Sprintf("Mortalidade da semana %d: %s%% (referencia ate %s%%)", semana, br(pct, 2), br(limSemana, 1)),
				fmt.Sprintf("A mortalidade da %da semana (%s%%) passou da referencia de %s%%.", semana, br(pct, 2), br(limSemana, 1)),
				ptr(roundTo(pct, 3)), ptr(limSemana))
		}
	}
	return out
}
