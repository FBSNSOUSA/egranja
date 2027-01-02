package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sort"
	"strconv"
	"strings"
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
	c.Recentes = s.diasRecentes(lote)
	return c
}

// diasRecentesN e quantos dias com registro entram no contexto da IA.
const diasRecentesN = 7

// diasRecentes resume os ultimos dias com registro (mortes, racao, agua e
// pesagem), do mais antigo para o mais recente. So numeros do lote (LGPD).
func (s *IAService) diasRecentes(lote *model.Lote) []string {
	loader, ok := s.indicadores.(DadosLoteLoader)
	if !ok {
		return nil
	}
	d, _, err := loader.CarregarDados(lote)
	if err != nil {
		s.logger.Warn("dias recentes indisponiveis para o contexto da IA", slog.Any("error", err))
		return nil
	}
	return ResumoDiasRecentes(d, diasRecentesN)
}

// ResumoDiasRecentes monta as linhas dos ultimos n dias com algum registro.
func ResumoDiasRecentes(d DadosLote, n int) []string {
	type dia struct {
		mortes, elim       int
		temBaixa           bool
		racao, agua, pesoG float64
		temRacao, temAgua  bool
		temPeso            bool
	}
	dias := map[time.Time]*dia{}
	pega := func(t time.Time) *dia {
		k := time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, time.UTC)
		if dias[k] == nil {
			dias[k] = &dia{}
		}
		return dias[k]
	}
	for _, b := range d.Baixas {
		x := pega(b.Data)
		x.mortes += b.Mortes
		x.elim += b.Eliminacoes
		x.temBaixa = true
	}
	for _, v := range d.ConsumoRacao {
		x := pega(v.Data)
		x.racao += v.Valor
		x.temRacao = true
	}
	for _, v := range d.Agua {
		x := pega(v.Data)
		x.agua += v.Valor
		x.temAgua = true
	}
	for _, p := range d.Pesagens {
		x := pega(p.Data)
		x.pesoG = p.PesoMedioG
		x.temPeso = true
	}
	chaves := make([]time.Time, 0, len(dias))
	for k := range dias {
		chaves = append(chaves, k)
	}
	sort.Slice(chaves, func(i, j int) bool { return chaves[i].Before(chaves[j]) })
	if len(chaves) > n {
		chaves = chaves[len(chaves)-n:]
	}
	aloj := time.Date(d.DataAlojamento.Year(), d.DataAlojamento.Month(), d.DataAlojamento.Day(), 0, 0, 0, 0, time.UTC)
	out := make([]string, 0, len(chaves))
	for _, k := range chaves {
		x := dias[k]
		partes := []string{}
		if x.temBaixa {
			p := fmt.Sprintf("%d mortes", x.mortes)
			if x.elim > 0 {
				p += fmt.Sprintf(" e %d eliminações", x.elim)
			}
			partes = append(partes, p)
		}
		if x.temRacao {
			partes = append(partes, fmt.Sprintf("ração %s kg", numBR(x.racao, 1)))
		}
		if x.temAgua {
			partes = append(partes, fmt.Sprintf("água %s L", numBR(x.agua, 0)))
		}
		if x.temPeso {
			partes = append(partes, fmt.Sprintf("pesagem %s g", numBR(x.pesoG, 0)))
		}
		rotulo := k.Format("02/01")
		if !aloj.IsZero() && !k.Before(aloj) {
			rotulo += fmt.Sprintf(" (%d dias)", int(k.Sub(aloj).Hours()/24))
		}
		out = append(out, rotulo+": "+strings.Join(partes, "; "))
	}
	return out
}

// numBR formata com virgula decimal (o prompt inteiro e pt-BR).
func numBR(v float64, casas int) string {
	return strings.Replace(strconv.FormatFloat(v, 'f', casas, 64), ".", ",", 1)
}

// memoriaTurnos e quantas perguntas anteriores do usuario o assistente lembra.
const memoriaTurnos = 6

// historicoConversa devolve as trocas anteriores do usuario no lote como
// mensagens (pergunta do usuario, resposta do assistente).
func (s *IAService) historicoConversa(loteID, usuarioID uuid.UUID) []ai.Message {
	if s.iaRepo == nil {
		return nil
	}
	ant, err := s.iaRepo.UltimasDoUsuario(loteID, usuarioID, "chat_assistente", memoriaTurnos)
	if err != nil {
		s.logger.Warn("historico do assistente indisponivel", slog.Any("error", err))
		return nil
	}
	out := make([]ai.Message, 0, 2*len(ant))
	for _, it := range ant {
		if it.PromptResumo == nil || strings.TrimSpace(*it.PromptResumo) == "" || strings.TrimSpace(it.Resposta) == "" {
			continue
		}
		resp := it.Resposta
		if r := []rune(resp); len(r) > 1500 {
			resp = string(r[:1500]) + "…"
		}
		out = append(out, ai.TextMessage(ai.RoleUser, prompts.LimparTexto(*it.PromptResumo)), ai.TextMessage(ai.RoleAssistant, resp))
	}
	return out
}

func (s *IAService) perguntar(ctx context.Context, usuarioID uuid.UUID, lote *model.Lote, nomePrompt, finalidade, tipo, pergunta string, maxTokens int, anteriores []ai.Message) (ResultadoIA, error) {
	granjaID, err := s.iaRepo.GranjaIDDoLote(lote.ID)
	if err != nil {
		return ResultadoIA{}, err
	}
	r, err := prompts.Render(nomePrompt, 0, prompts.Dados{Lote: s.ContextoLote(lote), Pergunta: pergunta})
	if err != nil {
		return ResultadoIA{}, err
	}
	temp := 0.3
	msgs := append(append([]ai.Message{}, anteriores...), ai.TextMessage(ai.RoleUser, r.User))
	resp, info, err := s.router.Chat(ctx, ai.CapText, ai.ChatRequest{
		System: r.System, Messages: msgs, MaxTokens: maxTokens, Temperature: &temp,
	}, ai.CallMeta{UsuarioID: &usuarioID, LoteID: &lote.ID, GranjaID: granjaID, Finalidade: finalidade, PromptNome: r.Nome, PromptVersao: r.Versao})
	if err != nil {
		return ResultadoIA{}, err
	}
	resp.Text = strings.TrimSpace(resp.Text)
	if resp.Text == "" {
		return ResultadoIA{}, ErrIAInvalida
	}
	if resp.FinishReason == "max_tokens" || resp.FinishReason == "length" {
		// Resposta cortada pelo teto de tokens: avisa em vez de parar no meio.
		s.logger.Warn("resposta da IA cortada pelo limite de tokens", slog.String("finalidade", finalidade), slog.Int("max_tokens", maxTokens))
		resp.Text += "…\n\n(A resposta ficou longa e foi interrompida. Peça para continuar ou faça uma pergunta mais específica.)"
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
	return s.perguntar(ctx, usuarioID, lote, "assistente", "chat_assistente", "chat_assistente", pergunta, 1500, s.historicoConversa(lote.ID, usuarioID))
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
	return s.perguntar(ctx, usuarioID, lote, "analise", "analise", "analise", "", 2000, nil)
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
