package whatsapp

import (
	"crypto/hmac"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// VerificarAssinatura valida X-Hub-Signature-256 ("sha256=<hex>") com o App
// Secret, em tempo constante.
func VerificarAssinatura(appSecret string, body []byte, header string) bool {
	if appSecret == "" || !strings.HasPrefix(header, "sha256=") {
		return false
	}
	got, err := hex.DecodeString(strings.TrimPrefix(header, "sha256="))
	if err != nil {
		return false
	}
	mac := hmac.New(sha256.New, []byte(appSecret))
	mac.Write(body)
	return hmac.Equal(got, mac.Sum(nil))
}

// Assinar calcula o header X-Hub-Signature-256 (usado nos testes).
func Assinar(appSecret string, body []byte) string {
	mac := hmac.New(sha256.New, []byte(appSecret))
	mac.Write(body)
	return "sha256=" + hex.EncodeToString(mac.Sum(nil))
}

// VerificarToken compara o hub.verify_token em tempo constante.
func VerificarToken(esperado, recebido string) bool {
	return esperado != "" && subtle.ConstantTimeCompare([]byte(esperado), []byte(recebido)) == 1
}

// Payload do webhook (so os campos usados).
type Payload struct {
	Object string `json:"object"`
	Entry  []struct {
		ID      string `json:"id"`
		Changes []struct {
			Field string `json:"field"`
			Value Value  `json:"value"`
		} `json:"changes"`
	} `json:"entry"`
}

// Value e o conteudo de uma mudanca do webhook.
type Value struct {
	Contacts []struct {
		WaID string `json:"wa_id"`
	} `json:"contacts"`
	Messages []Inbound `json:"messages"`
	Statuses []Status  `json:"statuses"`
}

// Inbound e uma mensagem recebida.
type Inbound struct {
	ID        string `json:"id"`
	From      string `json:"from"`
	Timestamp string `json:"timestamp"`
	Type      string `json:"type"`
	Text      *struct {
		Body string `json:"body"`
	} `json:"text,omitempty"`
	Button *struct {
		Payload string `json:"payload"`
		Text    string `json:"text"`
	} `json:"button,omitempty"`
	Interactive *struct {
		ButtonReply *struct {
			ID    string `json:"id"`
			Title string `json:"title"`
		} `json:"button_reply,omitempty"`
	} `json:"interactive,omitempty"`
}

// Status e uma atualizacao de status de mensagem enviada.
type Status struct {
	ID          string `json:"id"`     // wamid
	Status      string `json:"status"` // sent | delivered | read | failed
	Timestamp   string `json:"timestamp"`
	RecipientID string `json:"recipient_id"`
	Errors      []struct {
		Code  int    `json:"code"`
		Title string `json:"title"`
	} `json:"errors"`
	Pricing *struct {
		Category string `json:"category"`
	} `json:"pricing,omitempty"`
}

// Parse decodifica o corpo do webhook.
func Parse(body []byte) (Payload, error) {
	var p Payload
	err := json.Unmarshal(body, &p)
	return p, err
}

// TextoResposta devolve o texto relevante da mensagem recebida (texto,
// botao de template ou botao interativo).
func (m Inbound) TextoResposta() string {
	switch {
	case m.Text != nil:
		return m.Text.Body
	case m.Button != nil:
		if m.Button.Text != "" {
			return m.Button.Text
		}
		return m.Button.Payload
	case m.Interactive != nil && m.Interactive.ButtonReply != nil:
		return m.Interactive.ButtonReply.Title
	}
	return ""
}

func normalizar(s string) string {
	t := norm.NFD.String(strings.ToUpper(strings.TrimSpace(s)))
	var b strings.Builder
	for _, r := range t {
		if unicode.Is(unicode.Mn, r) {
			continue
		}
		b.WriteRune(r)
	}
	return strings.Trim(b.String(), ".!? ")
}

var palavrasOptOut = map[string]bool{"SAIR": true, "PARAR": true, "STOP": true, "CANCELAR": true, "PARAR MENSAGENS": true, "NAO ACEITO": true}

// EhOptOut reconhece pedido de descadastro ("SAIR", "PARAR", "STOP",
// "CANCELAR", botao "Não aceito").
func EhOptOut(texto string) bool { return palavrasOptOut[normalizar(texto)] }

// EhOptIn reconhece o aceite do convite (botao "Aceitar" ou texto ACEITO).
func EhOptIn(texto string) bool {
	switch normalizar(texto) {
	case "ACEITAR", "ACEITO", "SIM":
		return true
	}
	return false
}

// RankStatus ordena os status para a maquina de estados monotonica.
func RankStatus(s string) int {
	switch s {
	case "sent_api", "sent":
		return 1
	case "delivered":
		return 2
	case "read":
		return 3
	}
	return 0
}
