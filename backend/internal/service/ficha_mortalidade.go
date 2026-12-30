package service

import (
	"database/sql"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"gorm.io/gorm"
)

// Ficha do lote, pagina 2 (Onda B1): mortalidade por tipo de baixa e a grade
// semanal da Ficha de Acompanhamento do Lote (D110, D111).

// CodeTipoBaixaInvalido: a causa nao aceita o tipo de baixa informado.
const CodeTipoBaixaInvalido = "TIPO_BAIXA_INVALIDO"

// SQLRetiradasLote soma as aves vivas retiradas do lote (consumo proprio,
// D113). Um parametro: o id do lote.
const SQLRetiradasLote = `(SELECT COALESCE(SUM(quantidade), 0) FROM retiradas_aves WHERE lote_id = ? AND deleted_at IS NULL)`

// GrupoDaBaixa devolve a linha da ficha de um registro: baixa natural e
// sempre "natural"; eliminado vai para locomotor, refugo/caquetico ou outros
// conforme o grupo da causa.
func GrupoDaBaixa(tipo, grupoCausa string) string {
	if tipo != model.TipoBaixaElimin {
		return model.GrupoNatural
	}
	switch grupoCausa {
	case model.GrupoLocomotor, model.GrupoRefugo:
		return grupoCausa
	}
	return model.GrupoOutros
}

// ValidarBaixa confere a causa (lista unica, D25) e o tipo de baixa (D110).
// Causa vazia vira Indefinida (natural) ou "Eliminado Outros" (eliminado).
// Tipo vazio vem da causa: eliminado quando ela so aceita eliminado. Devolve
// a causa, o tipo e o grupo da ficha.
func ValidarBaixa(db *gorm.DB, causa, tipo string) (string, string, string, error) {
	causa = strings.TrimSpace(causa)
	tipo = strings.TrimSpace(tipo)
	if tipo != "" && tipo != model.TipoBaixaNatural && tipo != model.TipoBaixaElimin {
		return "", "", "", erroDominio(http.StatusUnprocessableEntity, CodeTipoBaixaInvalido,
			"Tipo de baixa inválido: use natural ou eliminado.", map[string]interface{}{"tipo_baixa": tipo})
	}
	if causa == "" {
		causa = model.CausaIndefinida
		if tipo == model.TipoBaixaElimin {
			causa = "Eliminado Outros"
		}
	}
	var c struct {
		Nome         string
		GrupoFicha   string
		TiposAceitos string
	}
	err := db.Raw(`SELECT nome, grupo_ficha, tipos_aceitos FROM causas_mortalidade WHERE codigo = ?`, causa).Row().
		Scan(&c.Nome, &c.GrupoFicha, &c.TiposAceitos)
	if errors.Is(err, sql.ErrNoRows) {
		return "", "", "", erroDominio(http.StatusUnprocessableEntity, CodeCausaInvalida,
			"Causa de mortalidade fora da lista. Consulte GET /causas-mortalidade.", map[string]interface{}{"causa": causa})
	}
	if err != nil {
		return "", "", "", err
	}
	if tipo == "" {
		tipo = model.TipoBaixaNatural
		if c.TiposAceitos == model.TipoBaixaElimin {
			tipo = model.TipoBaixaElimin
		}
	}
	if c.TiposAceitos != "ambos" && c.TiposAceitos != tipo {
		rotulo := map[string]string{model.TipoBaixaNatural: "morte natural", model.TipoBaixaElimin: "eliminação"}[tipo]
		return "", "", "", erroDominio(http.StatusUnprocessableEntity, CodeTipoBaixaInvalido,
			fmt.Sprintf("A causa %s não aceita %s.", c.Nome, rotulo),
			map[string]interface{}{"causa": causa, "tipo_baixa": tipo, "tipos_aceitos": c.TiposAceitos})
	}
	return causa, tipo, GrupoDaBaixa(tipo, c.GrupoFicha), nil
}

// ── Grade semanal da ficha (D111) ──────────────────────────────────────

// GruposFicha sao as linhas da ficha, na ordem do papel.
var GruposFicha = []struct{ Codigo, Rotulo string }{
	{model.GrupoNatural, "Natural"},
	{model.GrupoLocomotor, "Eliminado: problema locomotor"},
	{model.GrupoRefugo, "Eliminado: refugos/caquéticos"},
	{model.GrupoOutros, "Eliminado: outros"},
}

// SemanasFicha e o numero minimo de semanas da ficha (01 a 09).
const SemanasFicha = 9

// BaixaFicha e um registro de baixa ja classificado na linha da ficha.
type BaixaFicha struct {
	Data       time.Time
	Quantidade int
	Grupo      string
}

// LinhaGrade e uma linha (tipo de morte) de uma semana.
type LinhaGrade struct {
	Grupo  string `json:"grupo"`
	Rotulo string `json:"rotulo"`
	Dias   [7]int `json:"dias"`
	Total  int    `json:"total"`
}

// SemanaGrade e um bloco da ficha: 4 linhas x 7 dias, total, acumulado e %.
type SemanaGrade struct {
	Semana       int          `json:"semana"`
	Datas        [7]string    `json:"datas"`
	Linhas       []LinhaGrade `json:"linhas"`
	TotalSemana  int          `json:"total_semana"`
	Acumulado    int          `json:"acumulado"`
	PctSemanal   float64      `json:"percentual_semanal"`
	PctAcumulado float64      `json:"percentual_acumulado"`
}

// GradeMortalidade e a pagina de mortalidade da ficha.
type GradeMortalidade struct {
	DataAlojamento string         `json:"data_alojamento"`
	AvesAlojadas   int            `json:"aves_alojadas"`
	Denominador    string         `json:"denominador"` // aves_alojadas (D111, a validar)
	DiasSemana     [7]string      `json:"dias_semana"` // rotulo do dia da semana de cada coluna
	Semanas        []SemanaGrade  `json:"semanas"`
	TotalPorGrupo  map[string]int `json:"total_por_grupo"`
	Total          int            `json:"total"`
	PctTotal       float64        `json:"percentual_total"`
}

var diasSemanaCurtos = [7]string{"Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"}

// MontarGradeMortalidade distribui as baixas na grade da ficha (funcao pura).
// Dia de vida d (d >= 1) cai na semana (d-1)/7+1, coluna (d-1)%7+1; a baixa
// do proprio dia do alojamento (idade 0) entra no dia 1. A % semanal e o
// total da semana sobre as aves ALOJADAS (D111, a validar com a integradora),
// e a acumulada, o acumulado sobre as alojadas.
func MontarGradeMortalidade(alojamento time.Time, alojadas int, baixas []BaixaFicha) GradeMortalidade {
	g := GradeMortalidade{
		DataAlojamento: alojamento.Format("2006-01-02"), AvesAlojadas: alojadas,
		Denominador: "aves_alojadas", TotalPorGrupo: map[string]int{},
	}
	for i := 0; i < 7; i++ {
		g.DiasSemana[i] = diasSemanaCurtos[int(alojamento.AddDate(0, 0, i+1).Weekday())]
	}
	semanas := SemanasFicha
	for _, b := range baixas {
		idade := model.DiasEntre(alojamento, b.Data)
		if idade < 1 {
			idade = 1
		}
		if s := (idade-1)/7 + 1; s > semanas {
			semanas = s
		}
	}
	idx := map[string]int{}
	for i, gr := range GruposFicha {
		idx[gr.Codigo] = i
	}
	g.Semanas = make([]SemanaGrade, semanas)
	for s := range g.Semanas {
		sg := &g.Semanas[s]
		sg.Semana = s + 1
		for d := 0; d < 7; d++ {
			sg.Datas[d] = alojamento.AddDate(0, 0, s*7+d+1).Format("2006-01-02")
		}
		sg.Linhas = make([]LinhaGrade, len(GruposFicha))
		for i, gr := range GruposFicha {
			sg.Linhas[i] = LinhaGrade{Grupo: gr.Codigo, Rotulo: gr.Rotulo}
		}
	}
	for _, b := range baixas {
		idade := model.DiasEntre(alojamento, b.Data)
		if idade < 1 {
			idade = 1
		}
		i, ok := idx[b.Grupo]
		if !ok {
			i = idx[model.GrupoOutros]
		}
		s, d := (idade-1)/7, (idade-1)%7
		g.Semanas[s].Linhas[i].Dias[d] += b.Quantidade
		g.Semanas[s].Linhas[i].Total += b.Quantidade
		g.TotalPorGrupo[GruposFicha[i].Codigo] += b.Quantidade
	}
	acum := 0
	for s := range g.Semanas {
		sg := &g.Semanas[s]
		for _, l := range sg.Linhas {
			sg.TotalSemana += l.Total
		}
		acum += sg.TotalSemana
		sg.Acumulado = acum
		if alojadas > 0 {
			sg.PctSemanal = roundTo(float64(sg.TotalSemana)/float64(alojadas)*100, 2)
			sg.PctAcumulado = roundTo(float64(acum)/float64(alojadas)*100, 2)
		}
	}
	g.Total = acum
	if alojadas > 0 {
		g.PctTotal = roundTo(float64(acum)/float64(alojadas)*100, 2)
	}
	return g
}

// BaixasFicha le as baixas do lote ja classificadas na linha da ficha.
func BaixasFicha(db *gorm.DB, loteID interface{}) ([]BaixaFicha, error) {
	var rows []struct {
		Data       time.Time
		Quantidade int
		TipoBaixa  string
		GrupoFicha string
	}
	if err := db.Raw(`SELECT m.data, m.quantidade, m.tipo_baixa, COALESCE(c.grupo_ficha, 'outros') AS grupo_ficha
		FROM mortalidades m LEFT JOIN causas_mortalidade c ON c.codigo = m.causa
		WHERE m.lote_id = ? AND m.deleted_at IS NULL ORDER BY m.data, m.created_at`, loteID).Scan(&rows).Error; err != nil {
		return nil, err
	}
	out := make([]BaixaFicha, 0, len(rows))
	for _, r := range rows {
		out = append(out, BaixaFicha{Data: r.Data, Quantidade: r.Quantidade, Grupo: GrupoDaBaixa(r.TipoBaixa, r.GrupoFicha)})
	}
	return out, nil
}

// GradeMortalidadeCSV escreve a grade no formato do papel (uma linha por
// semana e tipo de morte), separador ";" e decimal com virgula (pt-BR).
func GradeMortalidadeCSV(g GradeMortalidade) [][]string {
	cab := []string{"Semana", "Tipo de morte"}
	for i := 0; i < 7; i++ {
		cab = append(cab, fmt.Sprintf("Dia %d (%s)", i+1, g.DiasSemana[i]))
	}
	cab = append(cab, "Total semana", "Acumulado", "% mortalidade semanal")
	out := [][]string{cab}
	pct := func(v float64) string { return strings.Replace(fmt.Sprintf("%.2f", v), ".", ",", 1) }
	for _, s := range g.Semanas {
		for i, l := range s.Linhas {
			row := []string{fmt.Sprintf("%02d", s.Semana), l.Rotulo}
			for _, v := range l.Dias {
				if v == 0 {
					row = append(row, "")
				} else {
					row = append(row, fmt.Sprint(v))
				}
			}
			if i == 0 {
				row = append(row, fmt.Sprint(s.TotalSemana), fmt.Sprint(s.Acumulado), pct(s.PctSemanal))
			} else {
				row = append(row, "", "", "")
			}
			out = append(out, row)
		}
	}
	out = append(out, []string{"Total", "", "", "", "", "", "", "", "", fmt.Sprint(g.Total), fmt.Sprint(g.Total), pct(g.PctTotal)})
	return out
}
