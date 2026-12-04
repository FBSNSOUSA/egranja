package ai

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/http"
	"regexp"
)

// Erros normalizados: o roteador decide o fallback so por eles.
var (
	ErrTimeout     = errors.New("ai: tempo esgotado")
	ErrRateLimited = errors.New("ai: limite de requisicoes do provedor")
	ErrUnavailable = errors.New("ai: provedor indisponivel")
	ErrQuota       = errors.New("ai: cota ou orcamento esgotado")
	ErrAuth        = errors.New("ai: chave invalida ou sem permissao")
	ErrBadRequest  = errors.New("ai: requisicao invalida")
	ErrNotFound    = errors.New("ai: modelo ou recurso nao encontrado")
	ErrUnsupported = errors.New("ai: capacidade nao suportada")
	ErrSafety      = errors.New("ai: bloqueado pelo filtro de seguranca do provedor")

	// Erros do roteador.
	ErrLimiteDiario            = errors.New("ai: limite diario de chamadas do usuario atingido")
	ErrSemProvedor             = errors.New("ai: nenhum provedor configurado para a capacidade")
	ErrConsentimentoNecessario = errors.New("ai: consentimento para provedores externos necessario")
)

// ProviderError carrega o erro normalizado e o detalhe (sanitizado).
type ProviderError struct {
	Kind   error
	Status int
	Detail string
}

func (e *ProviderError) Error() string {
	if e.Status > 0 {
		return fmt.Sprintf("%v (HTTP %d): %s", e.Kind, e.Status, e.Detail)
	}
	return fmt.Sprintf("%v: %s", e.Kind, e.Detail)
}

// Unwrap permite errors.Is(err, ErrX).
func (e *ProviderError) Unwrap() error { return e.Kind }

// NewProviderError cria um erro normalizado com detalhe sanitizado.
func NewProviderError(kind error, status int, detail string) error {
	return &ProviderError{Kind: kind, Status: status, Detail: Sanitize(truncate(detail, 300))}
}

// ClassifyStatus traduz um status HTTP para o erro normalizado.
func ClassifyStatus(status int) error {
	switch {
	case status == http.StatusUnauthorized || status == http.StatusForbidden:
		return ErrAuth
	case status == http.StatusTooManyRequests:
		return ErrRateLimited
	case status == http.StatusPaymentRequired:
		return ErrQuota
	case status == http.StatusNotFound:
		return ErrNotFound
	case status == http.StatusRequestTimeout || status == http.StatusGatewayTimeout:
		return ErrTimeout
	case status >= 500:
		return ErrUnavailable
	case status >= 400:
		return ErrBadRequest
	}
	return nil
}

// ClassifyTransport traduz erros de rede/contexto.
func ClassifyTransport(err error) error {
	if err == nil {
		return nil
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return NewProviderError(ErrTimeout, 0, "tempo limite atingido")
	}
	var ne net.Error
	if errors.As(err, &ne) && ne.Timeout() {
		return NewProviderError(ErrTimeout, 0, "tempo limite atingido")
	}
	if errors.Is(err, context.Canceled) {
		return NewProviderError(ErrUnavailable, 0, "requisicao cancelada")
	}
	return NewProviderError(ErrUnavailable, 0, err.Error())
}

// Retryable indica se vale tentar o proximo provedor da fila.
// Auth tambem passa adiante (problema e do provedor, nao do pedido) e gera
// alerta ao admin; BadRequest e Safety param a fila (desvio documentado do
// diagnostico, que parava em Auth).
func Retryable(err error) bool {
	switch {
	case errors.Is(err, ErrTimeout), errors.Is(err, ErrRateLimited), errors.Is(err, ErrUnavailable),
		errors.Is(err, ErrQuota), errors.Is(err, ErrAuth), errors.Is(err, ErrNotFound), errors.Is(err, ErrUnsupported):
		return true
	}
	return false
}

// ErrorType devolve o nome curto gravado no log de chamadas.
func ErrorType(err error) string {
	switch {
	case err == nil:
		return ""
	case errors.Is(err, ErrTimeout):
		return "timeout"
	case errors.Is(err, ErrRateLimited):
		return "rate_limited"
	case errors.Is(err, ErrUnavailable):
		return "unavailable"
	case errors.Is(err, ErrQuota):
		return "quota"
	case errors.Is(err, ErrAuth):
		return "auth"
	case errors.Is(err, ErrBadRequest):
		return "bad_request"
	case errors.Is(err, ErrNotFound):
		return "not_found"
	case errors.Is(err, ErrUnsupported):
		return "unsupported"
	case errors.Is(err, ErrSafety):
		return "safety"
	}
	return "desconhecido"
}

// MensagemErro traduz o erro para o admin (botao "testar conexao").
func MensagemErro(err error) string {
	switch {
	case err == nil:
		return ""
	case errors.Is(err, ErrTimeout):
		return "Tempo esgotado."
	case errors.Is(err, ErrRateLimited):
		return "O provedor recusou por limite de requisicoes."
	case errors.Is(err, ErrUnavailable):
		return "Provedor indisponivel ou inacessivel."
	case errors.Is(err, ErrQuota):
		return "Cota ou credito esgotado no provedor."
	case errors.Is(err, ErrAuth):
		return "Chave invalida ou sem permissao."
	case errors.Is(err, ErrNotFound):
		return "Modelo ou endpoint nao encontrado."
	case errors.Is(err, ErrBadRequest):
		return "O provedor rejeitou a requisicao (verifique modelo e opcoes)."
	case errors.Is(err, ErrUnsupported):
		return "Capacidade nao suportada por este adaptador."
	case errors.Is(err, ErrSafety):
		return "Bloqueado pelo filtro de seguranca do provedor."
	}
	return "Erro desconhecido."
}

var secretPatterns = []*regexp.Regexp{
	regexp.MustCompile(`sk-[A-Za-z0-9_\-]{8,}`),
	regexp.MustCompile(`AIza[0-9A-Za-z_\-]{10,}`),
	regexp.MustCompile(`(?i)(bearer|x-api-key|api-key|x-goog-api-key|key=)[:= ]*[A-Za-z0-9_\-\.]{8,}`),
}

// Sanitize remove trechos com cara de chave de API de mensagens e logs.
func Sanitize(s string) string {
	for _, re := range secretPatterns {
		s = re.ReplaceAllString(s, "[redacted]")
	}
	return s
}

func truncate(s string, n int) string {
	if len(s) <= n {
		return s
	}
	return s[:n] + "..."
}
