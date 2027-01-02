// Package mock implementa um provedor de IA deterministico, sem rede, para
// desenvolvimento e testes E2E (D40). So e registrado com APP_ENV=development.
//
// Opcoes reconhecidas:
//   - "falha": simula erro em toda chamada ("timeout", "rate_limited",
//     "unavailable", "auth", "quota", "safety", "bad_request"), util para
//     exercitar fallback e circuit breaker nos testes E2E.
package mock

import (
	"bytes"
	"context"
	"fmt"
	"hash/fnv"
	"image"
	_ "image/jpeg" // largura da foto de anotacao simulada
	_ "image/png"
	"net/http"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
)

// Kind e o identificador do adaptador.
const Kind = "mock"

// Prefixo de toda resposta do mock (os testes E2E procuram por ele).
const Prefixo = "[Resposta simulada pelo provedor mock]"

// Spec descreve o adaptador para o registro.
func Spec() ai.AdapterSpec {
	return ai.AdapterSpec{
		Info: ai.AdapterInfo{
			Kind:              Kind,
			Nome:              "Mock (so desenvolvimento)",
			Capacidades:       []ai.Capability{ai.CapText, ai.CapVision, ai.CapAudio, ai.CapEmbeddings},
			SoDesenvolvimento: true,
			Presets:           []ai.Preset{{Nome: "Mock", Externo: false, ModelosSugeridos: []string{"mock-1"}}},
		},
		New: New,
	}
}

type adapter struct{ cfg ai.ProviderConfig }

// New cria o adaptador (ignora chave e cliente HTTP).
func New(cfg ai.ProviderConfig, _ string, _ *http.Client) (ai.Adapter, error) {
	return &adapter{cfg: cfg}, nil
}

func (a *adapter) Kind() string { return Kind }

func (a *adapter) falha() error {
	var kind error
	switch a.cfg.Opcao("falha") {
	case "":
		return nil
	case "timeout":
		kind = ai.ErrTimeout
	case "rate_limited":
		kind = ai.ErrRateLimited
	case "auth":
		kind = ai.ErrAuth
	case "quota":
		kind = ai.ErrQuota
	case "safety":
		kind = ai.ErrSafety
	case "bad_request":
		kind = ai.ErrBadRequest
	default:
		kind = ai.ErrUnavailable
	}
	return ai.NewProviderError(kind, 0, "falha simulada pelo mock")
}

func tokens(s string) int { return (len(s) + 3) / 4 }

func (a *adapter) Chat(_ context.Context, req ai.ChatRequest) (ai.ChatResponse, error) {
	if err := a.falha(); err != nil {
		return ai.ChatResponse{}, err
	}
	in := req.System
	ultima := ""
	imagens := 0
	for _, m := range req.Messages {
		for _, p := range m.Parts {
			in += p.Text
			if len(p.Data) > 0 {
				imagens++
			}
			if m.Role == ai.RoleUser && p.Text != "" {
				ultima = p.Text
			}
		}
	}
	if doc, ok := documentoSimulado(req); ok {
		return ai.ChatResponse{
			Text: doc, FinishReason: "stop", Model: a.cfg.Modelo,
			Usage: ai.Usage{InputTokens: tokens(in) + 258*imagens, OutputTokens: tokens(doc)},
		}, nil
	}
	resumo := strings.Join(strings.Fields(ultima), " ")
	if len(resumo) > 80 {
		resumo = resumo[:80] + "..."
	}
	texto := fmt.Sprintf("%s Recebi %d caractere(s) de contexto e %d imagem(ns). "+
		"Situacao geral: regular. Pontos de atencao: confira ventilacao, agua e a pesagem semanal. "+
		"Recomendacao: mantenha o registro diario e consulte o tecnico ou veterinario antes de medicar. "+
		"Trecho final do pedido: \"%s\"", Prefixo, len(in), imagens, resumo)
	if req.MaxTokens > 0 && req.MaxTokens < 10 {
		texto = "ok"
	}
	return ai.ChatResponse{
		Text:         texto,
		FinishReason: "stop",
		Usage:        ai.Usage{InputTokens: tokens(in), OutputTokens: tokens(texto)},
		Model:        a.cfg.Modelo,
	}, nil
}

// Leituras simuladas da foto de anotacao (D101), em JSON como o prompt pede.
// A escolha e deterministica pela LARGURA da imagem (o servidor reencoda a
// foto para tirar os metadados, entao bytes extras nao chegam aqui; a largura
// sobrevive): 11 px = mortalidade, 12 px = racao, 13 px = ilegivel; qualquer
// outra largura e uma folha de pesagem ave a ave.
const (
	LarguraMortalidadeSimulada = 11
	LarguraRacaoSimulada       = 12
	LarguraIlegivelSimulada    = 13
	// Onda C2 (D137): paginas da ficha e e-GTA.
	LarguraGTASimulada               = 14
	LarguraRecebimentoPintosSimulada = 15
	LarguraCloroSimulada             = 16
	LarguraHidrometroSimulada        = 17
	LarguraMedicamentoSimulada       = 18
	LarguraAvaliacaoSimulada         = 19
	LarguraGradeMortalidadeSimulada  = 20
	LarguraPesagemLoteSimulada       = 21
)
const (
	DocPesagemSimulada = `{"tipo":"pesagem","certeza_tipo":"alta","legivel":true,` +
		`"texto":"Pesagem semanal - 2450 2380 2510 2290 2620 2405 1850 2470",` +
		`"pesagem":{"data":"hoje","unidade":"g","pesos":[2450,2380,2510,2290,2620,2405,1850,2470],"pesos_duvidosos":[6],"grupos":[],"duvidosos":[]},` +
		`"mortalidades":[],"recebimentos":[]}`
	DocMortalidadeSimulada = `{"tipo":"mortalidade","certeza_tipo":"alta","legivel":true,` +
		`"texto":"Mortalidade: ontem 3 ascite; hoje 2 refugo",` +
		`"pesagem":null,` +
		`"mortalidades":[{"data":"ontem","quantidade":3,"causa":"ascite","duvidosos":[]},{"data":"hoje","quantidade":2,"causa":"refugo","duvidosos":["quantidade"]}],` +
		`"recebimentos":[]}`
	DocRacaoSimulada = `{"tipo":"recebimento_racao","certeza_tipo":"baixa","legivel":true,` +
		`"texto":"NF 4521 - Racoes Boa Safra - Racao inicial 5.000 kg - lote R-778",` +
		`"pesagem":null,"mortalidades":[],` +
		`"recebimentos":[{"data":"hoje","quantidade_kg":5000,"tipo_racao":"inicial","fornecedor":"Racoes Boa Safra","lote_racao":"R-778","numero_nota":"4521","duvidosos":["lote_racao"]}]}`
	DocIlegivelSimulado = `{"tipo":"desconhecido","certeza_tipo":"baixa","legivel":false,"texto":"",` +
		`"pesagem":null,"mortalidades":[],"recebimentos":[]}`
)

// documentoSimulado responde a leitura de documento de campo (pedido com
// imagem e o prompt da foto de anotacao).
func documentoSimulado(req ai.ChatRequest) (string, bool) {
	if !strings.Contains(req.System, "documento de campo") {
		return "", false
	}
	var img []byte
	for _, m := range req.Messages {
		for _, p := range m.Parts {
			if len(p.Data) > 0 && strings.HasPrefix(p.MIMEType, "image/") {
				img = p.Data
			}
		}
	}
	if img == nil {
		return "", false
	}
	largura := 0
	if cfg, _, err := image.DecodeConfig(bytes.NewReader(img)); err == nil {
		largura = cfg.Width
	}
	switch largura {
	case LarguraIlegivelSimulada:
		return DocIlegivelSimulado, true
	case LarguraMortalidadeSimulada:
		return DocMortalidadeSimulada, true
	case LarguraRacaoSimulada:
		return DocRacaoSimulada, true
	case LarguraGTASimulada:
		return DocGTASimulada, true
	case LarguraRecebimentoPintosSimulada:
		return DocRecebimentoPintosSimulado, true
	case LarguraCloroSimulada:
		return DocCloroSimulado, true
	case LarguraHidrometroSimulada:
		return DocHidrometroSimulado, true
	case LarguraMedicamentoSimulada:
		return DocMedicamentoSimulado, true
	case LarguraAvaliacaoSimulada:
		return DocAvaliacaoSimulada, true
	case LarguraPesagemLoteSimulada:
		return DocPesagemLoteSimulada, true
	case LarguraGradeMortalidadeSimulada:
		return DocGradeMortalidadeSimulada, true
	}
	return DocPesagemSimulada, true
}

func (a *adapter) Transcribe(_ context.Context, audio ai.Part, _ string) (string, ai.Usage, error) {
	if err := a.falha(); err != nil {
		return "", ai.Usage{}, err
	}
	// Dev/E2E: um "audio" text/plain e devolvido como a propria transcricao
	// (permite testar o registro por voz sem gravar som).
	if audio.MIMEType == "text/plain" && len(audio.Data) > 0 {
		return string(audio.Data), ai.Usage{InputTokens: len(audio.Data) / 1000}, nil
	}
	return fmt.Sprintf("transcricao simulada de %d bytes", len(audio.Data)), ai.Usage{InputTokens: len(audio.Data) / 1000}, nil
}

func (a *adapter) Embed(_ context.Context, texts []string) ([][]float32, ai.Usage, error) {
	if err := a.falha(); err != nil {
		return nil, ai.Usage{}, err
	}
	out := make([][]float32, len(texts))
	total := 0
	for i, t := range texts {
		h := fnv.New64a()
		_, _ = h.Write([]byte(t))
		s := h.Sum64()
		v := make([]float32, 8)
		for j := range v {
			v[j] = float32((s>>(uint(j)*8))&0xff) / 255
		}
		out[i] = v
		total += tokens(t)
	}
	return out, ai.Usage{InputTokens: total}, nil
}

// Leituras simuladas das paginas da ficha da integradora e da e-GTA (Onda
// C2, D137), com os valores das fotos de referencia. O tipo informado as vezes
// discorda do cabecalho de proposito (o servidor decide pela pagina).
const (
	DocGTASimulada = `{"tipo":"gta","certeza_tipo":"alta","legivel":true,"cabecalho":"GUIA DE TRANSITO ANIMAL (e-GTA)",` +
		`"texto":"e-GTA PR 167292 AF - Engorda - SEARA ALIMENTOS LTDA - INCUBATORIO - total femeas 4000",` +
		`"gta":{"numero":"PR 167292 AF","status":"Em transito","emitido_por":"JANAINA GOMES ASSOLARI DABUL","finalidade":"Engorda",` +
		`"meio_transporte":"Rodoviario","lacre":"1501527","municipio_emissao":"Jacarezinho","emissao":"ontem","validade":"15/12/2099","placa":"AY 63679",` +
		`"descricao":"GALINHA, AVES DE 1 DIA","procedencia_documento":"02.914.460/0045-71","procedencia_nome":"SEARA ALIMENTOS LTDA",` +
		`"procedencia_estabelecimento":"INCUBATORIO","procedencia_propriedade":"41118030556","procedencia_codigo_estabelecimento":"41000559003",` +
		`"procedencia_nucleo_mapa":"41000559003000101","procedencia_uf":"PARANA (4111803-Jacarezinho)","destino_documento":"648.482.566-15",` +
		`"destino_nome":"MARIA DE LOURDES DO NASCIMENTO SOUSA","destino_estabelecimento":"SIT SITIO BICUDO, 00 - JACUI","destino_uf":"MINAS GERAIS (3134806-Jacui)",` +
		`"machos":0,"femeas":4000,"total":4000,"vacinacoes":[{"vacina":"Marek","data":"ontem"}],"observacoes":"Pintos de 1 dia",` +
		`"codigo_autenticidade":"4132167292221012202606000400020005590033 48061","duvidosos":["placa"]}}`
	DocRecebimentoPintosSimulado = `{"tipo":"desconhecido","certeza_tipo":"baixa","legivel":true,"cabecalho":"FRANGOS DE CORTE - FICHA DE ACOMPANHAMENTO DO LOTE PLAN_AGR_9014 1/4",` +
		`"texto":"Recebimento dos pintos 15:00 28 02:30 25 3 0,047 32 15",` +
		`"recebimento_pintos":{"data":"","hora_carregamento":"15.00","temp_pinteira_carregamento":28,"hora_chegada":"02:30","temp_pinteira_chegada":25,` +
		`"pessoas_descarregamento":3,"peso_medio_pinto":"0,047","temp_aviario":"32 C","pintos_mortos":15,"uniformidade":"RG6","aspecto":"bom",` +
		`"racao_comedouro":true,"campanulas_ligadas":true,"agua_bebedouro":true,"duvidosos":["uniformidade"]}}`
	DocCloroSimulado = `{"tipo":"cloro_ph","certeza_tipo":"alta","legivel":true,"cabecalho":"PLAN_AGR_9014-12 2/4",` +
		`"texto":"Controle semanal de cloro e pH","cloro_ph":[{"data":"hoje","ppm":"3","ph":"7,2","acao_corretiva":""},` +
		`{"data":"ontem","ppm":0.5,"ph":8.4,"acao_corretiva":"Ajustado o dosador"}]}`
	DocHidrometroSimulado = `{"tipo":"hidrometro","certeza_tipo":"alta","legivel":true,"cabecalho":"PLAN_AGR_9014-12 3/4",` +
		`"texto":"Avaliacao do consumo de agua","hidrometro":[{"dia":1,"leitura":"1.250,5"},{"dia":2,"leitura":1251.9},{"dia":3,"consumo_m3":"1,6"}]}`
	DocMedicamentoSimulado = `{"tipo":"medicamento","certeza_tipo":"alta","legivel":true,"cabecalho":"PLAN_AGR_9014-12 3/4",` +
		`"texto":"Medicamentos terapeuticos","medicamentos":[{"data":"ontem","produto":"Enrofloxacina 10%","quantidade":"2","unidade":"litros",` +
		`"partida":"L-778","dose":"1 mL/L","validade":"31/12/2099","data_inicio":"ontem","data_termino":"hoje","carencia_dias":7,"veterinario":"Dra. Ana","crmv":"sc-1234"}]}`
	DocAvaliacaoSimulada = `{"tipo":"avaliacao_tecnica","certeza_tipo":"alta","legivel":true,"cabecalho":"PLAN_AGR_9014-12 4/4",` +
		`"texto":"Avaliacao tecnica","avaliacao_tecnica":{"visitas":[{"data":"hoje","hora":"10:00","itens":[` +
		`{"item":"Condicao na pinteira no alojamento","marca":"✓"},{"item":"Uso de papel no recebimento","marca":"✓"},` +
		`{"item":"Conforto termico","marca":"OK"},{"item":"Sistema de aquecimento","marca":"30 C"},{"item":"Nebulizacao","marca":"-"},` +
		`{"item":"Gas amonia","marca":"X"},{"item":"Item que nao existe","marca":"✓"}],"visto":true}],` +
		`"orientacoes":[{"data":"hoje","texto":"Manter papel ate 14 dias"},{"data":"hoje","texto":"Aplicar Refugo"}]}}`
	DocGradeMortalidadeSimulada = `{"tipo":"mortalidade","certeza_tipo":"alta","legivel":true,"cabecalho":"PLAN_AGR_9014-12 2/4",` +
		`"texto":"Mortalidade diaria semana 01","mortalidades":[{"semana":1,"dia":1,"tipo":"natural","quantidade":70},` +
		`{"semana":1,"dia":3,"tipo":"refugo_caquetico","quantidade":31},{"semana":1,"dia":4,"tipo":"locomotor","quantidade":2,"causa":"ascite"},` +
		`{"semana":1,"dia":5,"tipo":"outros","quantidade":1}]}`
)

// DocPesagemLoteSimulada e uma folha de pesagem em caixa (D144): doze caixas
// de 10 aves com a tara de 1,2 kg escrita no topo; a setima esta borrada.
const DocPesagemLoteSimulada = `{"tipo":"pesagem","certeza_tipo":"alta","legivel":true,` +
	`"texto":"Pesagem caixa - tara 1200 - 10 aves: 25400 25100 24800 25900 26200 24500 2?800 25600 25000 24900 25300 25700",` +
	`"pesagem":{"data":"hoje","unidade":"g","tara":1200,"aves_por_grupo":10,"pesos":[],"grupos":[` +
	`{"peso_total":25400},{"peso_total":25100},{"peso_total":24800},{"peso_total":25900},{"peso_total":26200},{"peso_total":24500},` +
	`{"peso_total":25800,"duvidoso":true},{"peso_total":25600},{"peso_total":25000},{"peso_total":24900},{"peso_total":25300},{"peso_total":25700}],"duvidosos":[]},` +
	`"mortalidades":[],"recebimentos":[]}`
