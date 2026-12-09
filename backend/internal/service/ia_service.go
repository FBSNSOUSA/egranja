package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/prompts"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/google/uuid"
)

// Ressalva exibida junto de toda resposta da IA (INT-006).
const RessalvaIA = "Resposta gerada por IA a partir dos dados do lote. Confira com o técnico ou o médico-veterinário antes de medicar ou mudar o manejo."

// TTL do cache da analise proativa (§4.16): 24 h ou ate o proximo registro.
const cacheAnaliseTTL = 24 * time.Hour

// ErrIAInvalida sinaliza resposta vazia do provedor.
var ErrIAInvalida = errors.New("ia: resposta vazia")

// IndicadoresCalc e o que o assistente precisa do servico de indicadores
// (fonte unica dos indices, INT-007). Interface local para nao acoplar ao
// formato interno do P2-A.
type IndicadoresCalc interface {
	Calcular(lote *model.Lote) (*dto.LoteIndicadoresResponse, error)
}

// IARouter e a parte do registro de provedores usada pelo assistente.
type IARouter interface {
	Chat(ctx context.Context, c ai.Capability, req ai.ChatRequest, meta ai.CallMeta) (ai.ChatResponse, ai.CallInfo, error)
	ProvedoresExternos(ctx context.Context, granjaID *uuid.UUID) ([]string, error)
	Disponivel(ctx context.Context, granjaID *uuid.UUID, c ai.Capability) bool
	PrecisaConsentimento(ctx context.Context, granjaID *uuid.UUID, usuarioID uuid.UUID) bool
	LimiteDiario(ctx context.Context) int
}

// IAService e o assistente de avicultura sobre o Registro de Provedores de
// IA: monta o contexto minimo do lote (LGPD), renderiza o prompt versionado,
// chama o roteador e grava o historico.
type IAService struct {
	router      IARouter
	store       *ai.Store
	indicadores IndicadoresCalc
	iaRepo      *repository.IARepository
	campo       ResumoCampo // P3-B: medicoes estimadas da IA de campo (opcional)
	logger      *slog.Logger
	now         func() time.Time
}

// NewIAService cria o assistente.
func NewIAService(router IARouter, store *ai.Store, ind IndicadoresCalc, iaRepo *repository.IARepository, logger *slog.Logger) *IAService {
	return &IAService{router: router, store: store, indicadores: ind, iaRepo: iaRepo, logger: logger, now: time.Now}
}

// ResultadoIA e a resposta do assistente.
type ResultadoIA struct {
	Resposta string    `json:"resposta"`
	Tokens   int       `json:"tokens"`
	Modelo   string    `json:"modelo"`
	Provedor string    `json:"provedor"`
	Externo  bool      `json:"externo"`
	Cache    bool      `json:"cache"`
	Ressalva string    `json:"ressalva"`
	GeradaEm time.Time `json:"gerada_em"`
}

// StatusIA alimenta a tela do assistente (aviso LGPD e cota).
type StatusIA struct {
	Disponivel         bool     `json:"disponivel"`
	ProvedoresExternos []string `json:"provedores_externos"`
	// ConsentimentoNecessario: a consulta iria a um provedor externo sem o
	// consentimento do usuario; o app pergunta antes de enviar.
	ConsentimentoNecessario bool   `json:"consentimento_necessario"`
	LimiteDiario            int    `json:"limite_diario"`
	UsadasHoje              int    `json:"usadas_hoje"`
	Ressalva                string `json:"ressalva"`
}

func f64(v float64) *float64 { return &v }

// ContextoLote monta o minimo necessario para a IA: sem nomes, granja,
// endereco ou coordenadas (LGPD).
func (s *IAService) ContextoLote(lote *model.Lote) prompts.ContextoLote {
	c := prompts.ContextoLote{
		Status: lote.Status, Tipo: lote.Tipo, IdadeDias: lote.DiasDeVida(), AvesAlojadas: lote.Quantidade, AvesVivas: lote.Quantidade,
	}
	if lote.Linhagem != nil {
		c.Linhagem = *lote.Linhagem
	}
	c.IACampo = s.resumoCampo(lote.ID)
	if s.indicadores == nil {
		return c
	}
	ind, err := s.indicadores.Calcular(lote)
	if err != nil || ind == nil {
		if err != nil {
			s.logger.Warn("indicadores indisponiveis para o contexto da IA", slog.Any("error", err))
		}
		return c
	}
	c.IdadeDias, c.AvesAlojadas, c.AvesVivas = ind.DiasDeVida, ind.AvesAlojadas, ind.AvesVivas
	c.MortalidadePct, c.Viabilidade = ind.MortalidadePct, ind.Viabilidade
	c.PesoMedioG, c.PesoPadraoG, c.DesvioPesoPct = ind.UltimoPesoMedio, ind.PesoPadraoG, ind.DesvioPesoPct
	c.GPDG, c.CA, c.IEP = ind.GPD, ind.ICA, ind.IEP
	c.ConsumoRacaoKg, c.AguaDiaL, c.RelacaoAguaRac = ind.ConsumoTotalRacaoKg, ind.ConsumoAguaDiaL, ind.RelacaoAguaRacao
	return c
}

func (s *IAService) perguntar(ctx context.Context, usuarioID uuid.UUID, lote *model.Lote, nomePrompt, finalidade, tipo, pergunta string, maxTokens int) (ResultadoIA, error) {
	granjaID, err := s.iaRepo.GranjaIDDoLote(lote.ID)
	if err != nil {
		return ResultadoIA{}, err
	}
	r, err := prompts.Render(nomePrompt, 0, prompts.Dados{Lote: s.ContextoLote(lote), Pergunta: pergunta})
	if err != nil {
		return ResultadoIA{}, err
	}
	temp := 0.3
	resp, info, err := s.router.Chat(ctx, ai.CapText, ai.ChatRequest{
		System: r.System, Messages: []ai.Message{ai.TextMessage(ai.RoleUser, r.User)}, MaxTokens: maxTokens, Temperature: &temp,
	}, ai.CallMeta{UsuarioID: &usuarioID, LoteID: &lote.ID, GranjaID: granjaID, Finalidade: finalidade, PromptNome: r.Nome, PromptVersao: r.Versao})
	if err != nil {
		return ResultadoIA{}, err
	}
	if resp.Text == "" {
		return ResultadoIA{}, ErrIAInvalida
	}
	tokens := info.Usage.Total()
	resumo := pergunta
	if resumo == "" {
		resumo = "Analise proativa de indicadores"
	}
	pid := info.ProviderID
	it := &model.IAInteracao{
		LoteID: &lote.ID, UsuarioID: usuarioID, ProviderID: &pid, Tipo: tipo, PromptResumo: &resumo,
		Resposta: resp.Text, Modelo: info.Modelo, TokensUsados: &tokens,
	}
	if err := s.iaRepo.Create(it); err != nil {
		s.logger.Error("falha ao gravar interacao de IA", slog.Any("error", err))
	}
	return ResultadoIA{
		Resposta: resp.Text, Tokens: tokens, Modelo: info.Modelo, Provedor: info.ProviderNome, Externo: info.Externo,
		Ressalva: RessalvaIA, GeradaEm: it.CreatedAt,
	}, nil
}

// Consultar responde a pergunta do produtor sobre o lote.
func (s *IAService) Consultar(ctx context.Context, usuarioID uuid.UUID, lote *model.Lote, pergunta string) (ResultadoIA, error) {
	return s.perguntar(ctx, usuarioID, lote, "assistente", "chat_assistente", "chat_assistente", pergunta, 800)
}

// Analisar faz a analise proativa. Usa cache de 24 h, invalidado por
// qualquer registro novo do lote; o cache nao consome cota (INT-003).
func (s *IAService) Analisar(ctx context.Context, usuarioID uuid.UUID, lote *model.Lote, forcar bool) (ResultadoIA, error) {
	if !forcar {
		if ult, err := s.iaRepo.UltimaDoTipo(lote.ID, "analise"); err == nil && ult != nil && s.now().Sub(ult.CreatedAt) < cacheAnaliseTTL {
			reg, err := s.iaRepo.UltimoRegistroEm(lote.ID)
			if err == nil && !reg.After(ult.CreatedAt) {
				tokens := 0
				if ult.TokensUsados != nil {
					tokens = *ult.TokensUsados
				}
				return ResultadoIA{Resposta: ult.Resposta, Tokens: tokens, Modelo: ult.Modelo, Cache: true, Ressalva: RessalvaIA, GeradaEm: ult.CreatedAt}, nil
			}
		}
	}
	return s.perguntar(ctx, usuarioID, lote, "analise", "analise", "analise", "", 1500)
}

// Status informa disponibilidade, provedores externos (aviso LGPD) e cota.
func (s *IAService) Status(ctx context.Context, usuarioID uuid.UUID, lote *model.Lote) (StatusIA, error) {
	granjaID, err := s.iaRepo.GranjaIDDoLote(lote.ID)
	if err != nil {
		return StatusIA{}, err
	}
	ext, err := s.router.ProvedoresExternos(ctx, granjaID)
	if err != nil {
		return StatusIA{}, err
	}
	if ext == nil {
		ext = []string{}
	}
	st := StatusIA{
		Disponivel: s.router.Disponivel(ctx, granjaID, ai.CapText), ProvedoresExternos: ext,
		LimiteDiario: s.router.LimiteDiario(ctx), Ressalva: RessalvaIA,
		ConsentimentoNecessario: s.router.PrecisaConsentimento(ctx, granjaID, usuarioID),
	}
	if s.store != nil {
		st.UsadasHoje, _ = s.store.UsoHoje(ctx, usuarioID, s.now())
	}
	return st, nil
}

// IsAvailable informa se ha provedor de texto no escopo global (usado pelo scheduler).
func (s *IAService) IsAvailable() bool {
	return s.router != nil && s.router.Disponivel(context.Background(), nil, ai.CapText)
}

// Close mantido pelo ciclo de vida do servidor (nada a liberar).
func (s *IAService) Close() {}
