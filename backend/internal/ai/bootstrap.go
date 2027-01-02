package ai

import (
	"context"
	"log/slog"
	"time"

	"github.com/google/uuid"
)

// BootstrapOptions controla o primeiro boot do registro.
type BootstrapOptions struct {
	// Dev cria o provedor mock ativo como 1o em todas as capacidades.
	Dev bool
	// GeminiAPIKey/GeminiModel: se a chave existir, cria um provedor Gemini (D40).
	GeminiAPIKey string
	GeminiModel  string
}

// Nomes dos provedores criados no bootstrap.
const (
	NomeMockDev       = "Mock (desenvolvimento)"
	NomeGeminiMigrado = "Google Gemini"
)

// Bootstrap roda uma unica vez por banco (marca bootstrap_em em ai_config):
// remover depois um provedor criado aqui nao o recria no proximo boot.
func Bootstrap(ctx context.Context, r *Router, o BootstrapOptions, logger *slog.Logger) error {
	feito, err := r.store.GetConfig(ctx, ConfigBootstrap)
	if err != nil || feito != "" {
		return err
	}
	admin := NewAdmin(r, NewNetGuard(nil))
	caps := map[Capability][]uuid.UUID{}

	if o.Dev {
		if _, ok := r.reg.Get("mock"); ok {
			v, err := admin.Create(ctx, uuid.Nil, ProviderInput{
				Nome: NomeMockDev, TipoAdaptador: "mock", Modelo: "mock-1",
				Capacidades: []string{"text", "vision", "audio", "embeddings"}, Externo: ptr(false),
				PrecoEntradaPorMTok: ptr(0.0), PrecoSaidaPorMTok: ptr(0.0),
			})
			if err != nil {
				return err
			}
			for _, c := range AllCapabilities {
				caps[c] = append(caps[c], v.ID)
			}
		}
	}
	if o.GeminiAPIKey != "" {
		model := o.GeminiModel
		if model == "" {
			model = "gemini-3-flash-preview"
		}
		key := o.GeminiAPIKey
		v, err := admin.Create(ctx, uuid.Nil, ProviderInput{
			Nome: NomeGeminiMigrado, TipoAdaptador: "gemini", Modelo: model, APIKey: &key,
			Capacidades: []string{"text", "vision", "audio", "embeddings"}, Externo: ptr(true),
			// D141: a foto de anotacao pede 6000 tokens de saida; 20 s nao bastam
			// para ler uma folha inteira. Embeddings exigem modelo proprio.
			TimeoutMs: ptr(45000), MaxTokens: ptr(8192),
			Opcoes: map[string]interface{}{"embeddings_modelo": "gemini-embedding-001"},
		})
		if err != nil {
			return err
		}
		for _, c := range AllCapabilities {
			caps[c] = append(caps[c], v.ID)
		}
		logger.Warn("provedor Gemini criado a partir de GEMINI_API_KEY; a partir de agora administre-o pela tela de provedores e remova a variavel do ambiente")
	}
	for _, c := range AllCapabilities {
		if len(caps[c]) > 0 {
			if err := r.store.SetOrdem(ctx, EscopoGlobal, nil, c, caps[c]); err != nil {
				return err
			}
		}
	}
	return r.store.SetConfig(ctx, ConfigBootstrap, time.Now().UTC().Format(time.RFC3339))
}

func ptr[T any](v T) *T { return &v }
