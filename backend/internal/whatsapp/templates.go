package whatsapp

import (
	"fmt"
	"regexp"
	"sort"
	"strings"
)

// Categorias de template da Meta.
const (
	CategoriaUtility        = "UTILITY"
	CategoriaAuthentication = "AUTHENTICATION"
)

// Rodape padrao de todo template (opt-out, §4.6).
const Rodape = "Granjex · Responda SAIR para não receber mais."

// HeaderDocumento indica cabecalho com o PDF (media ID).
const HeaderDocumento = "DOCUMENT"

// Botao de template.
type Botao struct {
	Tipo  string `json:"tipo"` // QUICK_REPLY | URL
	Texto string `json:"texto"`
	// URL base do botao; o sufixo dinamico vai no parametro {{1}} da Meta.
	URL string `json:"url,omitempty"`
}

// Template e um template aprovado na Meta (texto identico ao submetido).
type Template struct {
	Nome      string  `json:"nome"`
	Categoria string  `json:"categoria"`
	Idioma    string  `json:"idioma"`
	Header    string  `json:"header,omitempty"` // texto (pode ter {{param}}) ou DOCUMENT
	Corpo     string  `json:"corpo"`
	Rodape    string  `json:"rodape"`
	Botoes    []Botao `json:"botoes,omitempty"`
}

// Nomes dos templates usados pelo codigo.
const (
	TplOptin        = "egranja_optin_convite"
	TplPesagem      = "egranja_pesagem_semanal"
	TplMortalidade  = "egranja_mortalidade_diaria"
	TplResumoDiario = "egranja_resumo_diario"
	TplFechamento   = "egranja_fechamento_lote"
	TplAlertaLote   = "egranja_alerta_lote"
	TplAlertaSensor = "egranja_alerta_sensor"
	TplSensorOff    = "egranja_sensor_offline"
	TplAlertaClima  = "egranja_alerta_clima"
	TplSolicitacao  = "egranja_solicitacao_tecnico"
	TplVacinacao    = "egranja_lembrete_vacinacao"
	TplCarencia     = "egranja_carencia_medicamento"
)

var verApp = []Botao{{Tipo: "URL", Texto: "Ver no app", URL: "{{app}}"}}

// Templates e o catalogo (diag §5). Todos UTILITY, pt_BR, parametros nomeados.
var Templates = map[string]Template{
	TplOptin: {Nome: TplOptin, Categoria: CategoriaUtility, Idioma: "pt_BR",
		Corpo:  "Olá! {{produtor}} cadastrou este número para receber relatórios do {{aviario}} pelo Granjex (pesagens, mortalidade e fechamento de lote). Você aceita receber essas mensagens?",
		Botoes: []Botao{{Tipo: "QUICK_REPLY", Texto: "Aceitar"}, {Tipo: "QUICK_REPLY", Texto: "Não aceito"}}},
	TplPesagem: {Nome: TplPesagem, Categoria: CategoriaUtility, Idioma: "pt_BR", Header: "Pesagem semanal",
		Corpo: "Galpão: {{aviario}} – lote alojado em {{lote}}\nData: {{data}} | Idade: {{idade}} dias\nAves vivas: {{aves_vivas}}\nPeso médio: {{peso_medio}} g\n" +
			"Padrão {{linhagem}}: {{peso_padrao}} g (diferença {{diferenca}})\nUniformidade: {{uniformidade}}\nGPD: {{gpd}} g/dia | CA parcial: {{ca}}\nDetalhes no app Granjex.",
		Botoes: verApp},
	TplMortalidade: {Nome: TplMortalidade, Categoria: CategoriaUtility, Idioma: "pt_BR", Header: "Mortalidade diária",
		Corpo: "Galpão: {{aviario}} – lote alojado em {{lote}}\nData: {{data}} | Idade: {{idade}} dias\nMortos hoje: {{mortos_dia}} ({{pct_dia}})\n" +
			"Acumulado: {{mortos_acum}} ({{pct_acum}})\nAves vivas: {{aves_vivas}}\nCausa principal: {{causa}}. Detalhes no app Granjex.",
		Botoes: verApp},
	TplResumoDiario: {Nome: TplResumoDiario, Categoria: CategoriaUtility, Idioma: "pt_BR", Header: "Resumo do dia",
		Corpo: "Galpão: {{aviario}} – lote alojado em {{lote}}, {{idade}} dias, em {{data}}.\nMortalidade: {{mortos_dia}} aves ({{pct_dia}}). Ração: {{racao_kg}} kg. Água: {{agua_l}} L.\n" +
			"Temperatura mín./máx.: {{temp_min}} / {{temp_max}} °C.\nChecklist: {{checklist}} itens concluídos.",
		Botoes: verApp},
	TplFechamento: {Nome: TplFechamento, Categoria: CategoriaUtility, Idioma: "pt_BR", Header: HeaderDocumento,
		Corpo: "O lote alojado em {{lote}} no {{aviario}} foi finalizado em {{data}}.\nPeso médio: {{peso_medio}} g | CA: {{ca}} | Viabilidade: {{viabilidade}} | IEP: {{iep}}.\nO relatório completo está em anexo."},
	TplAlertaLote: {Nome: TplAlertaLote, Categoria: CategoriaUtility, Idioma: "pt_BR", Header: "Alerta {{prioridade}}",
		Corpo:  "Atenção: o lote alojado em {{lote}} no {{aviario}} gerou um alerta em {{data_hora}}.\n{{descricao}}\nRecomendação: {{acao}}. Veja os detalhes no app Granjex.",
		Botoes: []Botao{{Tipo: "URL", Texto: "Abrir alerta", URL: "{{app}}"}}},
	TplAlertaSensor: {Nome: TplAlertaSensor, Categoria: CategoriaUtility, Idioma: "pt_BR", Header: "Alerta de ambiência",
		Corpo:  "O sensor de {{sensor}} do {{aviario}} registrou {{valor}} às {{hora}} (limite: {{limite}}). Verifique ventilação, nebulização e água.",
		Botoes: []Botao{{Tipo: "URL", Texto: "Ver sensores", URL: "{{app}}"}}},
	TplSensorOff: {Nome: TplSensorOff, Categoria: CategoriaUtility, Idioma: "pt_BR",
		Corpo: "O sensor de {{sensor}} do {{aviario}} está sem enviar dados desde {{desde}}. Verifique a energia e a conexão do gateway."},
	TplAlertaClima: {Nome: TplAlertaClima, Categoria: CategoriaUtility, Idioma: "pt_BR", Header: "Previsão do tempo",
		Corpo: "Previsão para a granja {{granja}} em {{data}}: {{evento}} ({{valor}}). Ação sugerida: {{acao}}. Acompanhe pelo app Granjex."},
	TplSolicitacao: {Nome: TplSolicitacao, Categoria: CategoriaUtility, Idioma: "pt_BR",
		Corpo:  "O técnico {{tecnico}} fez uma solicitação sobre o lote alojado em {{lote}} no {{aviario}}: \"{{resumo}}\". Prazo: {{prazo}}. Responda pelo app Granjex.",
		Botoes: []Botao{{Tipo: "URL", Texto: "Responder", URL: "{{app}}"}}},
	TplVacinacao: {Nome: TplVacinacao, Categoria: CategoriaUtility, Idioma: "pt_BR",
		Corpo: "Lembrete: a vacinação {{vacina}} do lote alojado em {{lote}} ({{aviario}}) está prevista para {{data}}, aos {{idade}} dias."},
	TplCarencia: {Nome: TplCarencia, Categoria: CategoriaUtility, Idioma: "pt_BR",
		Corpo: "O medicamento {{medicamento}} aplicado no lote {{lote}} tem carência até {{data_fim}}. O abate não deve ocorrer antes dessa data."},
}

func init() {
	for k, t := range Templates {
		t.Rodape = Rodape
		Templates[k] = t
	}
}

var paramRe = regexp.MustCompile(`\{\{([a-z_]+)\}\}`)

// ParamsCorpo lista os parametros do corpo na ordem em que aparecem.
func (t Template) ParamsCorpo() []string { return params(t.Corpo) }

// ParamsHeader lista os parametros do cabecalho de texto.
func (t Template) ParamsHeader() []string {
	if t.Header == HeaderDocumento {
		return nil
	}
	return params(t.Header)
}

func params(s string) []string {
	var out []string
	seen := map[string]bool{}
	for _, m := range paramRe.FindAllStringSubmatch(s, -1) {
		if !seen[m[1]] {
			seen[m[1]] = true
			out = append(out, m[1])
		}
	}
	return out
}

func substituir(s string, p map[string]string) string {
	return paramRe.ReplaceAllStringFunc(s, func(m string) string {
		k := m[2 : len(m)-2]
		if v, ok := p[k]; ok && v != "" {
			return v
		}
		return "—"
	})
}

// Texto renderiza a previa (o mesmo texto serve ao deep link, WA-006).
func (t Template) Texto(p map[string]string) string {
	var b strings.Builder
	if t.Header != "" && t.Header != HeaderDocumento {
		b.WriteString("*" + substituir(t.Header, p) + "*\n")
	}
	b.WriteString(substituir(t.Corpo, p))
	return b.String()
}

// Faltando lista os parametros obrigatorios sem valor.
func (t Template) Faltando(p map[string]string) []string {
	var out []string
	for _, k := range append(t.ParamsHeader(), t.ParamsCorpo()...) {
		if strings.TrimSpace(p[k]) == "" {
			out = append(out, k)
		}
	}
	sort.Strings(out)
	return out
}

// Componentes monta os components do envio de template na Cloud API
// (parametros nomeados). mediaID/filename so para header DOCUMENT; appSuffix
// e o sufixo dinamico do botao URL (ex.: ID do lote).
func (t Template) Componentes(p map[string]string, mediaID, filename, appSuffix string) []map[string]interface{} {
	var comps []map[string]interface{}
	named := func(keys []string) []map[string]interface{} {
		out := make([]map[string]interface{}, 0, len(keys))
		for _, k := range keys {
			v := strings.TrimSpace(p[k])
			if v == "" {
				v = "—"
			}
			out = append(out, map[string]interface{}{"type": "text", "parameter_name": k, "text": v})
		}
		return out
	}
	switch {
	case t.Header == HeaderDocumento && mediaID != "":
		comps = append(comps, map[string]interface{}{"type": "header", "parameters": []map[string]interface{}{
			{"type": "document", "document": map[string]interface{}{"id": mediaID, "filename": filename}},
		}})
	case len(t.ParamsHeader()) > 0:
		comps = append(comps, map[string]interface{}{"type": "header", "parameters": named(t.ParamsHeader())})
	}
	if ps := t.ParamsCorpo(); len(ps) > 0 {
		comps = append(comps, map[string]interface{}{"type": "body", "parameters": named(ps)})
	}
	for i, bt := range t.Botoes {
		if bt.Tipo == "URL" && appSuffix != "" {
			comps = append(comps, map[string]interface{}{
				"type": "button", "sub_type": "url", "index": fmt.Sprint(i),
				"parameters": []map[string]interface{}{{"type": "text", "text": appSuffix}},
			})
		}
	}
	return comps
}
