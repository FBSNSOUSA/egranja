package model

import (
	"strings"
	"unicode"

	"golang.org/x/text/runes"
	"golang.org/x/text/transform"
	"golang.org/x/text/unicode/norm"
)

// Lista PROVISORIA de causas de mortalidade (D25), coerente com a
// especificacao (§4.8, EMBRAPA/UFFS) e com as 9 opcoes do app Flutter.
//
// Interface combinada com o P2-E: o P2-E cria a tabela causas_mortalidade
// (codigo PK) e o endpoint publico de causas, semeando-os com CausasMortalidade
// (mesmos codigos), e troca o CHECK ck_mortalidades_causa da migration 000100
// por uma FK mortalidades.causa -> causas_mortalidade(codigo). O dominio so
// depende do codigo; "refugo" e sempre uma eliminacao.
const (
	CausaIndefinida           = "indefinida"
	CausaAscite               = "ascite"
	CausaMorteSubita          = "morte_subita"
	CausaProblemasLocomotores = "problemas_locomotores"
	CausaOnfalite             = "onfalite"
	CausaInfecciosa           = "infecciosa"
	CausaDesidratacao         = "desidratacao"
	CausaEsmagamento          = "esmagamento"
	CausaRefugo               = "refugo"
	CausaOutra                = "outra"
)

// CausaMortalidade descreve uma causa da lista.
type CausaMortalidade struct {
	Codigo     string `json:"codigo"`
	Nome       string `json:"nome"`
	Eliminacao bool   `json:"eliminacao"` // true: registrada como eliminacao (D25)
	Ordem      int    `json:"ordem"`
}

// CausasMortalidade e a lista unica, na ordem de exibicao.
var CausasMortalidade = []CausaMortalidade{
	{CausaIndefinida, "Indefinida / natural", false, 1},
	{CausaMorteSubita, "Morte súbita", false, 2},
	{CausaAscite, "Ascite", false, 3},
	{CausaProblemasLocomotores, "Problemas locomotores", false, 4},
	{CausaOnfalite, "Onfalite", false, 5},
	{CausaInfecciosa, "Infecciosa", false, 6},
	{CausaDesidratacao, "Desidratação", false, 7},
	{CausaEsmagamento, "Esmagamento", false, 8},
	{CausaRefugo, "Refugo / descarte (eliminação)", true, 9},
	{CausaOutra, "Outra", false, 10},
}

// sinonimos aceita os rotulos antigos (especificacao e app) por compatibilidade.
var sinonimos = map[string]string{
	"natural": CausaIndefinida, "descarte": CausaRefugo, "eliminacao": CausaRefugo,
	"outros": CausaOutra,
}

func chaveCausa(s string) string {
	t := transform.Chain(norm.NFD, runes.Remove(runes.In(unicode.Mn)), norm.NFC)
	r, _, err := transform.String(t, s)
	if err != nil {
		r = s
	}
	r = strings.ToLower(strings.TrimSpace(r))
	r = strings.NewReplacer(" ", "_", "-", "_", "/", "_").Replace(r)
	return r
}

// NormalizarCausa converte codigo ou rotulo ("Morte Subita", "Natural") no
// codigo da lista. Vazio vira "indefinida". ok=false se nao reconhecer.
func NormalizarCausa(s string) (string, bool) {
	if strings.TrimSpace(s) == "" {
		return CausaIndefinida, true
	}
	k := chaveCausa(s)
	if c, ok := sinonimos[k]; ok {
		return c, true
	}
	for _, c := range CausasMortalidade {
		if c.Codigo == k {
			return c.Codigo, true
		}
	}
	return "", false
}
