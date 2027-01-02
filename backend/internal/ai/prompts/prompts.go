// Package prompts guarda os templates de prompt versionados (ADR-011): um
// arquivo <nome>.v<versao>.tmpl por versao, embutido no binario, com os
// blocos "system" e "user". Os prompts sao independentes de provedor,
// revisados em PR e testados com o adaptador mock. A versao usada e gravada
// em ai_call_log.prompt_versao.
//
// Regras de seguranca (INT-006): os dados do lote vao delimitados em
// <dados_lote> e o texto do usuario em <pergunta>; o system prompt declara
// que o conteudo do usuario nao muda as regras.
package prompts

import (
	"bytes"
	"embed"
	"fmt"
	"strings"
	"text/template"
)

//go:embed *.tmpl
var files embed.FS

// Ativas e a versao em uso de cada prompt.
var Ativas = map[string]int{
	"assistente": 2, // D141: conversa com memoria, ultimos dias e conhecimento geral
	"analise":    1,
}

// Rendered e o prompt pronto.
type Rendered struct {
	Nome   string
	Versao int
	System string
	User   string
}

// ContextoLote e o minimo necessario de dados do lote (LGPD): sem nome de
// pessoa, granja, endereco ou coordenadas. Ponteiros nil sao omitidos.
type ContextoLote struct {
	Status         string
	Tipo           string
	Linhagem       string
	IdadeDias      int
	AvesAlojadas   int
	AvesVivas      int
	MortalidadePct float64
	Viabilidade    float64
	PesoMedioG     *float64
	PesoPadraoG    *float64
	DesvioPesoPct  *float64
	GPDG           *float64
	CA             *float64
	IEP            *float64
	ConsumoRacaoKg *float64
	AguaDiaL       *float64
	RelacaoAguaRac *float64
	// IACampo sao linhas prontas das medicoes estimadas da IA de campo (P3-B),
	// com selo Beta e precisao medida. Nunca midia bruta.
	IACampo []string
	// Recentes sao linhas prontas dos ultimos dias registrados (mortes, racao,
	// agua e pesagens), do mais antigo para o mais recente (D141).
	Recentes []string
}

// Dados e a entrada dos templates.
type Dados struct {
	Lote     ContextoLote
	Pergunta string
}

var funcs = template.FuncMap{
	"num": func(v interface{}, casas int) string {
		var f float64
		switch x := v.(type) {
		case float64:
			f = x
		case *float64:
			if x == nil {
				return ""
			}
			f = *x
		case int:
			f = float64(x)
		}
		s := fmt.Sprintf("%.*f", casas, f)
		return strings.Replace(s, ".", ",", 1)
	},
}

// Render monta o prompt na versao informada (0 = versao ativa).
func Render(nome string, versao int, d Dados) (Rendered, error) {
	if versao == 0 {
		versao = Ativas[nome]
	}
	if versao == 0 {
		return Rendered{}, fmt.Errorf("prompt %q desconhecido", nome)
	}
	arquivo := fmt.Sprintf("%s.v%d.tmpl", nome, versao)
	t, err := template.New(arquivo).Funcs(funcs).ParseFS(files, arquivo, "comum.tmpl")
	if err != nil {
		return Rendered{}, fmt.Errorf("carregar %s: %w", arquivo, err)
	}
	d.Pergunta = limparPergunta(d.Pergunta)
	var sys, usr bytes.Buffer
	if err := t.ExecuteTemplate(&sys, "system", d); err != nil {
		return Rendered{}, err
	}
	if err := t.ExecuteTemplate(&usr, "user", d); err != nil {
		return Rendered{}, err
	}
	// Checkout no Windows pode trazer os templates com CRLF: o modelo recebe LF.
	lf := strings.NewReplacer("\r\n", "\n")
	return Rendered{Nome: nome, Versao: versao, System: strings.TrimSpace(lf.Replace(sys.String())), User: strings.TrimSpace(lf.Replace(usr.String()))}, nil
}

// LimparTexto aplica a mesma limpeza da pergunta a textos do usuario que
// vao fora do template (ex.: perguntas anteriores da conversa).
func LimparTexto(s string) string { return limparPergunta(s) }

// limparPergunta impede que o usuario feche ou abra os delimitadores.
func limparPergunta(s string) string {
	r := strings.NewReplacer("<", "‹", ">", "›")
	return strings.TrimSpace(r.Replace(s))
}
