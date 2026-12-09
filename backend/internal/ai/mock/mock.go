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
