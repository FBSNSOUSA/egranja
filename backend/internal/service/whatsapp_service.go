package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"math/rand"
	"strings"
	"sync"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/whatsapp"
	"github.com/google/uuid"
	"golang.org/x/time/rate"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

// Tipos de envio (mensagens do relatorio).
const (
	WATipoPesagem      = "pesagem"
	WATipoMortalidade  = "mortalidade"
	WATipoResumoDiario = "resumo_diario"
	WATipoFechamento   = "fechamento"
	waTipoOptin        = "optin_convite"
	waTipoConfirmacao  = "confirmacao"
)

var waTemplatePorTipo = map[string]string{
	WATipoPesagem:      whatsapp.TplPesagem,
	WATipoMortalidade:  whatsapp.TplMortalidade,
	WATipoResumoDiario: whatsapp.TplResumoDiario,
	WATipoFechamento:   whatsapp.TplFechamento,
}

// Erros de regra do WhatsApp (o handler traduz para o codigo da API).
var (
	ErrWADesabilitado         = errors.New("whatsapp: cloud api desabilitada")
	ErrWATipoInvalido         = errors.New("whatsapp: tipo de envio invalido")
	ErrWASemDados             = errors.New("whatsapp: nao ha registro para montar a mensagem")
	ErrWASemConsentimento     = errors.New("whatsapp: destinatario sem consentimento")
	ErrWAOptOut               = errors.New("whatsapp: destinatario pediu para nao receber")
	ErrWANaoEntregavel        = errors.New("whatsapp: numero nao entregavel")
	ErrWATitularNaoConfere    = errors.New("whatsapp: o numero nao e o do seu perfil")
	ErrWAPDFIndisponivel      = errors.New("whatsapp: pdf do fechamento indisponivel")
	ErrWAConsentimentoUsuario = errors.New("whatsapp: usuario sem consentimento para o whatsapp")
)

// WhatsAppSender e a Cloud API (implementada por *whatsapp.Client).
type WhatsAppSender interface {
	SendTemplate(ctx context.Context, to, nome, idioma string, componentes []map[string]interface{}) (whatsapp.SendResult, error)
	SendText(ctx context.Context, to, texto string) (whatsapp.SendResult, error)
	UploadMedia(ctx context.Context, mime, filename string, data []byte) (string, error)
}

// RelatorioPDF gera o PDF do fechamento. TODO(P2-A): ligar ao PDF real do
// relatorio (REQ-004); sem ele, o fechamento pela Cloud API fica indisponivel
// e o app compartilha o PDF pelo share sheet.
type RelatorioPDF interface {
	PDFFechamento(ctx context.Context, loteID uuid.UUID) ([]byte, error)
}

// AdminNotifier alerta o time de operacao (mesma assinatura de ai.Notifier).
// ConsultaConsentimento e o consentimento.Service do P2-E (D60; falha fechado).
type ConsultaConsentimento interface {
	Tem(ctx context.Context, usuarioID uuid.UUID, tipo string) bool
}

type AdminNotifier interface {
	NotificarAdmins(ctx context.Context, titulo, mensagem string)
}

// WhatsAppConfig parametriza o servico.
type WhatsAppConfig struct {
	Enabled     bool
	Lang        string
	MaxMPS      int
	AppDeepLink string // base do botao "Ver no app"
	AppSecret   string
	VerifyToken string
}

// WhatsappService concentra o WhatsApp (D43): destinatarios com opt-in,
// previa montada no backend (WA-006), registro do compartilhamento pelo
// deep link (WA-001) e, com a Cloud API ligada, outbox com retry, templates,
// webhook idempotente e opt-out.
type WhatsappService struct {
	repo        *repository.WhatsappRepository
	usuarios    *repository.UsuarioRepository
	indicadores IndicadoresCalc
	sender      WhatsAppSender
	pdf         RelatorioPDF
	notifier    AdminNotifier
	avisos      LoteAvisador // central de notificacoes (P2-C), opcional
	consent     ConsultaConsentimento
	cfg         WhatsAppConfig
	logger      *slog.Logger
	limiter     *rate.Limiter
	now         func() time.Time
	rnd         *rand.Rand

	mu         sync.Mutex
	pausadoAte time.Time
	parado     bool

	wake chan struct{}
	stop chan struct{}
	wg   sync.WaitGroup
}

// NewWhatsappService cria o servico. sender nil = Cloud API desligada.
func NewWhatsappService(repo *repository.WhatsappRepository, usuarios *repository.UsuarioRepository, ind IndicadoresCalc,
	sender WhatsAppSender, pdf RelatorioPDF, notifier AdminNotifier, cfg WhatsAppConfig, logger *slog.Logger) *WhatsappService {
	if cfg.Lang == "" {
		cfg.Lang = "pt_BR"
	}
	if cfg.MaxMPS <= 0 {
		cfg.MaxMPS = 20
	}
	if sender == nil {
		cfg.Enabled = false
	}
	return &WhatsappService{
		repo: repo, usuarios: usuarios, indicadores: ind, sender: sender, pdf: pdf, notifier: notifier, cfg: cfg, logger: logger,
		limiter: rate.NewLimiter(rate.Limit(cfg.MaxMPS), cfg.MaxMPS), now: time.Now, rnd: rand.New(rand.NewSource(time.Now().UnixNano())),
		wake: make(chan struct{}, 1), stop: make(chan struct{}),
	}
}

// LoteAvisador avisa no app quem acompanha a granja do lote (notificacao.Service).
type LoteAvisador interface {
	EnviarParaLote(ctx context.Context, loteID uuid.UUID, exceto uuid.UUID, m notificacao.Mensagem) error
}

// WithAvisos liga os avisos ao produtor no app (D42), como o numero que o
// WhatsApp marcou como nao entregavel.
func (s *WhatsappService) WithAvisos(a LoteAvisador) *WhatsappService {
	s.avisos = a
	return s
}

// WithConsentimento liga a consulta de consentimentos (D60). Sem ela, a
// Cloud API recusa (falha fechada).
func (s *WhatsappService) WithConsentimento(c ConsultaConsentimento) *WhatsappService {
	s.consent = c
	return s
}

// consentiu: o usuario que dispara o envio pela Cloud API aceitou o uso do
// WhatsApp (dados do lote vao a Meta pelo nosso servidor).
func (s *WhatsappService) consentiu(ctx context.Context, usuarioID uuid.UUID) bool {
	return s.consent != nil && s.consent.Tem(ctx, usuarioID, consentimento.WhatsApp)
}

// Habilitado informa se a Cloud API esta ligada.
func (s *WhatsappService) Habilitado() bool { return s.cfg.Enabled }

// Config expoe a configuracao (webhook).
func (s *WhatsappService) Config() WhatsAppConfig { return s.cfg }

// ─── Destinatarios ─────────────────────────────────────────────────────

// RecipientView e o destinatario com a situacao do opt-in.
type RecipientView struct {
	model.WhatsappRecipient
	NumeroExibicao string `json:"numero_exibicao"`
	Situacao       string `json:"situacao"` // aguardando_consentimento | ativo | opt_out | nao_entregavel
}

func waSituacao(r *model.WhatsappRecipient) string {
	switch {
	case r.NaoEntregavelEm != nil:
		return "nao_entregavel"
	case r.OptOutEm != nil:
		return "opt_out"
	case r.ConsentimentoEm != nil:
		return "ativo"
	}
	return "aguardando_consentimento"
}

// View monta a visao do destinatario.
func (s *WhatsappService) View(r model.WhatsappRecipient) RecipientView {
	return RecipientView{WhatsappRecipient: r, NumeroExibicao: whatsapp.FormatarExibicao(r.Numero), Situacao: waSituacao(&r)}
}

// Listar lista os destinatarios do lote.
func (s *WhatsappService) Listar(loteID uuid.UUID) ([]RecipientView, error) {
	rs, err := s.repo.FindRecipientsByLote(loteID)
	if err != nil {
		return nil, err
	}
	out := make([]RecipientView, 0, len(rs))
	for _, r := range rs {
		out = append(out, s.View(r))
	}
	return out, nil
}

// NovoDestinatario e o pedido de cadastro.
type NovoDestinatario struct {
	Numero string  `json:"numero"`
	Nome   *string `json:"nome"`
	// Titular: o proprio usuario logado e o dono do numero e consente (o
	// numero precisa ser o telefone do perfil dele).
	Titular bool `json:"titular"`
}

// CriarDestinatario normaliza o numero (E.164), grava e, com a Cloud API
// ligada e sem consentimento, enfileira o convite de opt-in.
func (s *WhatsappService) CriarDestinatario(ctx context.Context, lote *model.Lote, usuarioID uuid.UUID, in NovoDestinatario) (RecipientView, error) {
	numero, err := whatsapp.NormalizarE164(in.Numero)
	if err != nil {
		return RecipientView{}, err
	}
	if in.Nome != nil {
		n := strings.TrimSpace(*in.Nome)
		if len(n) > 200 {
			n = n[:200]
		}
		in.Nome = &n
	}
	r := model.WhatsappRecipient{LoteID: lote.ID, Numero: numero, Nome: in.Nome, CriadoPor: &usuarioID}
	if in.Titular {
		u, err := s.usuarios.FindByID(usuarioID)
		if err != nil {
			return RecipientView{}, err
		}
		tel, _ := whatsapp.NormalizarE164(u.Telefone)
		if tel == "" || tel != numero {
			return RecipientView{}, ErrWATitularNaoConfere
		}
		agora, origem := s.now(), "app_titular"
		r.UsuarioID, r.ConsentimentoEm, r.ConsentimentoOrigem = &usuarioID, &agora, &origem
	}
	if err := s.repo.CreateRecipient(&r); err != nil {
		return RecipientView{}, err
	}
	if s.Habilitado() && r.ConsentimentoEm == nil {
		if err := s.Convidar(ctx, lote, usuarioID, &r); err != nil {
			s.logger.Warn("falha ao enfileirar convite de opt-in", slog.Any("error", err))
		}
	}
	return s.View(r), nil
}

// Convidar enfileira o template de opt-in (o titular aceita pelo botao).
func (s *WhatsappService) Convidar(ctx context.Context, lote *model.Lote, usuarioID uuid.UUID, r *model.WhatsappRecipient) error {
	if !s.Habilitado() {
		return ErrWADesabilitado
	}
	if !s.consentiu(ctx, usuarioID) {
		return ErrWAConsentimentoUsuario
	}
	if r.OptOutEm != nil {
		return ErrWAOptOut
	}
	if r.NaoEntregavelEm != nil {
		return ErrWANaoEntregavel
	}
	c, err := s.repo.ContextoLote(lote.ID)
	if err != nil {
		return err
	}
	nome := waNomeCurto(c.Produtor)
	tpl, lang := whatsapp.TplOptin, s.cfg.Lang
	o := &model.WhatsappOutbox{
		IdempotencyKey: "optin:" + r.ID.String() + ":" + s.now().Format("20060102"),
		RecipientID:    r.ID, LoteID: &lote.ID, UsuarioID: &usuarioID, Numero: r.Numero, Tipo: "template", TipoEnvio: waTipoOptin,
		TemplateName: &tpl, TemplateLang: &lang, Params: model.StringMap{"produtor": nome, "aviario": c.Galpao},
	}
	if _, err := s.repo.Enfileirar(ctx, o); err != nil {
		return err
	}
	s.acordar()
	return nil
}

func waNomeCurto(nome string) string {
	f := strings.Fields(nome)
	if len(f) == 0 {
		return "O produtor"
	}
	return f[0]
}

// ─── Mensagens (WA-006) ───────────────────────────────────────────────

// PedidoMensagem identifica a mensagem: tipo e registro de referencia.
type PedidoMensagem struct {
	TipoEnvio     string     `json:"tipo_envio"`
	PesagemID     *uuid.UUID `json:"pesagem_id,omitempty"`
	MortalidadeID *uuid.UUID `json:"mortalidade_id,omitempty"`
	Data          string     `json:"data,omitempty"` // AAAA-MM-DD (resumo diario; padrao hoje)
}

// Mensagem e a previa: o texto (deep link) e os parametros do template.
type Mensagem struct {
	TipoEnvio string            `json:"tipo_envio"`
	Template  string            `json:"template"`
	Texto     string            `json:"texto"`
	Params    map[string]string `json:"params"`
	Faltando  []string          `json:"faltando"`
	RefID     *uuid.UUID        `json:"ref_id,omitempty"`
}

// Previa monta a mensagem no backend, com indicadores do servidor e
// formatacao pt-BR. O mesmo texto vai no deep link e vira os parametros do
// template da Cloud API.
func (s *WhatsappService) Previa(lote *model.Lote, p PedidoMensagem) (Mensagem, error) {
	tplName, ok := waTemplatePorTipo[p.TipoEnvio]
	if !ok {
		return Mensagem{}, ErrWATipoInvalido
	}
	c, err := s.repo.ContextoLote(lote.ID)
	if err != nil {
		return Mensagem{}, err
	}
	var ind *indicadoresLite
	if s.indicadores != nil {
		if r, err := s.indicadores.Calcular(lote); err == nil && r != nil {
			ind = &indicadoresLite{AvesVivas: r.AvesVivas, GPD: r.GPD, CA: r.ICA, IEP: r.IEP, Viab: r.Viabilidade, Peso: r.UltimoPesoMedio}
		}
	}
	params := map[string]string{"aviario": c.Galpao, "lote": waData(lote.DataAlojamento)}
	m := Mensagem{TipoEnvio: p.TipoEnvio, Template: tplName}

	switch p.TipoEnvio {
	case WATipoPesagem:
		pes, err := s.repo.Pesagem(lote.ID, p.PesagemID)
		if err != nil {
			return Mensagem{}, err
		}
		if pes == nil {
			return Mensagem{}, ErrWASemDados
		}
		m.RefID = &pes.ID
		params["data"] = waData(pes.Data)
		params["idade"] = fmt.Sprint(waIdade(lote.DataAlojamento, pes.Data))
		params["peso_medio"] = waNum(pes.PesoMedio, 0)
		params["linhagem"] = "da linhagem"
		if lote.Linhagem != nil && *lote.Linhagem != "" {
			params["linhagem"] = *lote.Linhagem
		}
		// D24: uniformidade oficial gravada na pesagem ave a ave (vazia em grupo).
		if pes.UniformidadePct != nil {
			params["uniformidade"] = waNum(*pes.UniformidadePct, 1) + " %"
		}
		// Padrao da linhagem na idade DESTA pesagem e desvio, pelo P2-A.
		if _, padrao, desvio := DesvioPesagem(lote, pes.Data, pes.PesoMedio); padrao != nil && desvio != nil {
			params["peso_padrao"] = waNum(*padrao, 0)
			params["diferenca"] = waPctSinal(*desvio)
		}
		if ind != nil {
			params["aves_vivas"] = waNum(float64(ind.AvesVivas), 0)
			if ind.GPD != nil {
				params["gpd"] = waNum(*ind.GPD, 1)
			}
			if ind.CA != nil {
				params["ca"] = waNum(*ind.CA, 2)
			}
		}
	case WATipoMortalidade:
		mort, err := s.repo.Mortalidade(lote.ID, p.MortalidadeID)
		if err != nil {
			return Mensagem{}, err
		}
		if mort == nil {
			return Mensagem{}, ErrWASemDados
		}
		m.RefID = &mort.ID
		res, err := s.repo.Resumo(lote.ID, mort.Data)
		if err != nil {
			return Mensagem{}, err
		}
		s.paramsMortalidade(params, lote, mort.Data, res)
	case WATipoResumoDiario:
		dia := s.now().UTC()
		if p.Data != "" {
			d, err := time.Parse("2006-01-02", p.Data)
			if err != nil {
				return Mensagem{}, ErrWATipoInvalido
			}
			dia = d
		}
		res, err := s.repo.Resumo(lote.ID, dia)
		if err != nil {
			return Mensagem{}, err
		}
		s.paramsMortalidade(params, lote, dia, res)
		params["racao_kg"] = waNum(res.RacaoKg, 1)
		params["agua_l"] = waNum(res.AguaL, 0)
		if res.TempMin != nil {
			params["temp_min"] = waNum(*res.TempMin, 1)
		}
		if res.TempMax != nil {
			params["temp_max"] = waNum(*res.TempMax, 1)
		}
		if res.ChecklistTotal > 0 {
			params["checklist"] = fmt.Sprintf("%d de %d", res.ChecklistFeito, res.ChecklistTotal)
		}
	case WATipoFechamento:
		if lote.Status != "finalizado" || lote.DataFinalizacao == nil {
			return Mensagem{}, ErrWASemDados
		}
		params["data"] = waData(*lote.DataFinalizacao)
		if ind != nil {
			if ind.Peso != nil {
				params["peso_medio"] = waNum(*ind.Peso, 0)
			}
			if ind.CA != nil {
				params["ca"] = waNum(*ind.CA, 2)
			}
			params["viabilidade"] = waNum(ind.Viab, 1) + " %"
			if ind.IEP != nil {
				params["iep"] = waNum(*ind.IEP, 0)
			}
		}
	}
	tpl := whatsapp.Templates[tplName]
	m.Params = params
	m.Texto = tpl.Texto(params)
	m.Faltando = tpl.Faltando(params)
	if m.Faltando == nil {
		m.Faltando = []string{}
	}
	return m, nil
}

type indicadoresLite struct {
	AvesVivas int
	GPD, CA   *float64
	IEP, Peso *float64
	Viab      float64
}

func (s *WhatsappService) paramsMortalidade(params map[string]string, lote *model.Lote, dia time.Time, r repository.ResumoDia) {
	params["data"] = waData(dia)
	params["idade"] = fmt.Sprint(waIdade(lote.DataAlojamento, dia))
	vivasInicio := lote.Quantidade - (r.MortosAteODia - r.MortosDia)
	params["mortos_dia"] = waNum(float64(r.MortosDia), 0)
	if vivasInicio > 0 {
		params["pct_dia"] = waNum(float64(r.MortosDia)*100/float64(vivasInicio), 2) + " %"
	}
	params["mortos_acum"] = waNum(float64(r.MortosAteODia), 0)
	if lote.Quantidade > 0 {
		params["pct_acum"] = waNum(float64(r.MortosAteODia)*100/float64(lote.Quantidade), 2) + " %"
	}
	params["aves_vivas"] = waNum(float64(lote.Quantidade-r.MortosAteODia), 0)
	params["causa"] = r.CausaPrincipal
	if r.MortosDia == 0 {
		params["causa"] = "sem mortalidade"
	}
}

func waData(t time.Time) string { return t.Format("02/01/2006") }

func waIdade(aloj, dia time.Time) int {
	a := time.Date(aloj.Year(), aloj.Month(), aloj.Day(), 0, 0, 0, 0, time.UTC)
	d := time.Date(dia.Year(), dia.Month(), dia.Day(), 0, 0, 0, 0, time.UTC)
	n := int(d.Sub(a).Hours() / 24)
	if n < 0 {
		return 0
	}
	return n
}

// waNum formata em pt-BR: 1.234,5.
func waNum(v float64, casas int) string {
	s := fmt.Sprintf("%.*f", casas, math.Abs(v))
	inteiro, dec := s, ""
	if i := strings.IndexByte(s, '.'); i >= 0 {
		inteiro, dec = s[:i], s[i+1:]
	}
	var b strings.Builder
	for i, r := range inteiro {
		if i > 0 && (len(inteiro)-i)%3 == 0 {
			b.WriteByte('.')
		}
		b.WriteRune(r)
	}
	out := b.String()
	if dec != "" {
		out += "," + dec
	}
	if v < 0 && strings.Trim(out, "0.,") != "" {
		out = "-" + out
	}
	return out
}

func waPctSinal(v float64) string {
	s := waNum(v, 1) + " %"
	if v > 0 {
		return "+" + s
	}
	return s
}

// ─── Compartilhar (deep link) e enviar (Cloud API) ─────────────────────

// PedidoEnvio e o corpo de compartilhar/enviar.
type PedidoEnvio struct {
	PedidoMensagem
	RecipientID uuid.UUID `json:"recipient_id"`
	// Mensagem editada pelo usuario na previa (so deep link).
	Mensagem *string `json:"mensagem,omitempty"`
}

// Compartilhamento e o registro do envio manual + o link wa.me.
type Compartilhamento struct {
	Historico model.WhatsappSendHistory `json:"historico"`
	Link      string                    `json:"link"`
}

func (s *WhatsappService) validarRefs(lote *model.Lote, p PedidoEnvio) (*model.WhatsappRecipient, error) {
	r, err := s.repo.FindRecipientByID(lote.ID, p.RecipientID)
	if err != nil {
		return nil, err
	}
	if !s.repo.PertenceAoLote(lote.ID, "pesagens", p.PesagemID) || !s.repo.PertenceAoLote(lote.ID, "mortalidades", p.MortalidadeID) {
		return nil, ErrWASemDados
	}
	return r, nil
}

// Compartilhar registra o compartilhamento pelo deep link (status
// 'compartilhado', gravado quando o app abre o WhatsApp) e devolve o link.
func (s *WhatsappService) Compartilhar(lote *model.Lote, usuarioID uuid.UUID, p PedidoEnvio) (Compartilhamento, error) {
	r, err := s.validarRefs(lote, p)
	if err != nil {
		return Compartilhamento{}, err
	}
	texto := ""
	var refPes, refMort *uuid.UUID
	if p.Mensagem != nil && strings.TrimSpace(*p.Mensagem) != "" {
		texto = strings.TrimSpace(*p.Mensagem)
		if len(texto) > 4000 {
			texto = texto[:4000]
		}
		if _, ok := waTemplatePorTipo[p.TipoEnvio]; !ok {
			return Compartilhamento{}, ErrWATipoInvalido
		}
		refPes, refMort = p.PesagemID, p.MortalidadeID
	} else {
		m, err := s.Previa(lote, p.PedidoMensagem)
		if err != nil {
			return Compartilhamento{}, err
		}
		texto = m.Texto
		switch p.TipoEnvio {
		case WATipoPesagem:
			refPes = m.RefID
		case WATipoMortalidade:
			refMort = m.RefID
		}
	}
	num := r.Numero
	h := model.WhatsappSendHistory{
		WhatsappRecipientID: r.ID, LoteID: &lote.ID, UsuarioID: &usuarioID, Numero: &num, PesagemID: refPes, MortalidadeID: refMort,
		Mensagem: texto, Status: "compartilhado", TipoEnvio: p.TipoEnvio,
	}
	if err := s.repo.CreateSendHistory(&h); err != nil {
		return Compartilhamento{}, err
	}
	return Compartilhamento{Historico: h, Link: whatsapp.DeepLink(r.Numero, texto)}, nil
}

// Enviar enfileira a mensagem na Cloud API (template aprovado). Exige o
// opt-in do titular e respeita opt-out e numero nao entregavel.
func (s *WhatsappService) Enviar(ctx context.Context, lote *model.Lote, usuarioID uuid.UUID, p PedidoEnvio) (*model.WhatsappOutbox, bool, error) {
	if !s.Habilitado() {
		return nil, false, ErrWADesabilitado
	}
	if !s.consentiu(ctx, usuarioID) {
		return nil, false, ErrWAConsentimentoUsuario
	}
	r, err := s.validarRefs(lote, p)
	if err != nil {
		return nil, false, err
	}
	switch {
	case r.NaoEntregavelEm != nil:
		return nil, false, ErrWANaoEntregavel
	case r.OptOutEm != nil:
		return nil, false, ErrWAOptOut
	case r.ConsentimentoEm == nil:
		return nil, false, ErrWASemConsentimento
	}
	m, err := s.Previa(lote, p.PedidoMensagem)
	if err != nil {
		return nil, false, err
	}
	if p.TipoEnvio == WATipoFechamento && s.pdf == nil {
		return nil, false, ErrWAPDFIndisponivel
	}
	ref := lote.ID.String()
	if m.RefID != nil {
		ref = m.RefID.String()
	}
	if p.TipoEnvio == WATipoResumoDiario {
		ref += ":" + m.Params["data"]
	}
	tipo := "template"
	if p.TipoEnvio == WATipoFechamento {
		tipo = "document"
	}
	tpl, lang, texto := m.Template, s.cfg.Lang, m.Texto
	o := &model.WhatsappOutbox{
		IdempotencyKey: p.TipoEnvio + ":" + ref + ":" + r.ID.String(),
		RecipientID:    r.ID, LoteID: &lote.ID, UsuarioID: &usuarioID, Numero: r.Numero, Tipo: tipo, TipoEnvio: p.TipoEnvio,
		TemplateName: &tpl, TemplateLang: &lang, Params: model.StringMap(m.Params), Texto: &texto,
	}
	criada, err := s.repo.Enfileirar(ctx, o)
	if err != nil {
		return nil, false, err
	}
	s.acordar()
	return o, criada, nil
}

// Historico lista os envios do lote.
func (s *WhatsappService) Historico(loteID uuid.UUID, page, size int) ([]repository.HistoricoItem, int64, error) {
	return s.repo.Historico(loteID, page, size)
}

// ─── Worker do outbox ─────────────────────────────────────────────────

func (s *WhatsappService) acordar() {
	select {
	case s.wake <- struct{}{}:
	default:
	}
}

func (s *WhatsappService) bloqueado() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.parado || s.now().Before(s.pausadoAte)
}

func (s *WhatsappService) alertar(titulo, msg string) {
	if s.notifier != nil {
		s.notifier.NotificarAdmins(context.Background(), titulo, msg)
	}
	s.logger.Warn("whatsapp: "+titulo, slog.String("detalhe", msg))
}

// Start inicia o worker (so com a Cloud API ligada).
func (s *WhatsappService) Start() {
	if !s.Habilitado() {
		return
	}
	s.wg.Add(1)
	go func() {
		defer s.wg.Done()
		t := time.NewTicker(5 * time.Second)
		defer t.Stop()
		for {
			ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
			if _, err := s.ProcessarEventos(ctx); err != nil {
				s.logger.Error("whatsapp: falha ao processar webhook", slog.Any("error", err))
			}
			if _, err := s.ProcessarOutbox(ctx); err != nil {
				s.logger.Error("whatsapp: falha ao processar outbox", slog.Any("error", err))
			}
			cancel()
			select {
			case <-s.stop:
				return
			case <-t.C:
			case <-s.wake:
			}
		}
	}()
}

// Stop encerra o worker.
func (s *WhatsappService) Stop() {
	select {
	case <-s.stop:
	default:
		close(s.stop)
	}
	s.wg.Wait()
}

// Acordar e o gatilho do webhook para processar logo.
func (s *WhatsappService) Acordar() { s.acordar() }

// ProcessarOutbox envia um lote de mensagens pendentes (FOR UPDATE SKIP
// LOCKED, com throttle local). Devolve quantas foram tentadas.
func (s *WhatsappService) ProcessarOutbox(ctx context.Context) (int, error) {
	if !s.Habilitado() || s.bloqueado() {
		return 0, nil
	}
	n := 0
	err := s.repo.DB().WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var batch []model.WhatsappOutbox
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE", Options: "SKIP LOCKED"}).
			Where("status IN ? AND next_attempt_at <= ?", []string{model.WAStatusQueued, model.WAStatusRetry}, s.now()).
			Order("created_at").Limit(20).Find(&batch).Error; err != nil {
			return err
		}
		for i := range batch {
			if s.bloqueado() {
				break
			}
			if err := s.limiter.Wait(ctx); err != nil {
				return err
			}
			n++
			if err := s.enviarUm(ctx, tx, &batch[i]); err != nil {
				return err
			}
		}
		return nil
	})
	return n, err
}

func (s *WhatsappService) enviarUm(ctx context.Context, tx *gorm.DB, o *model.WhatsappOutbox) error {
	var r model.WhatsappRecipient
	if err := tx.First(&r, "id = ?", o.RecipientID).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return s.finalizar(tx, o, model.WAStatusCancelled, nil, "destinatario removido")
		}
		return err
	}
	switch o.TipoEnvio {
	case waTipoConfirmacao:
		// resposta a mensagem recebida: dentro da janela de 24 h, sem opt-in
	case waTipoOptin:
		if r.OptOutEm != nil || r.NaoEntregavelEm != nil {
			return s.finalizar(tx, o, model.WAStatusCancelled, nil, "destinatario saiu ou nao e entregavel")
		}
	default:
		if !r.PodeReceberCloud() {
			return s.finalizar(tx, o, model.WAStatusCancelled, nil, "sem consentimento ativo")
		}
	}
	to := r.Numero
	if r.WaID != nil && *r.WaID != "" {
		to = *r.WaID
	}

	var res whatsapp.SendResult
	var err error
	switch o.Tipo {
	case "text":
		if r.LastInboundAt == nil || s.now().Sub(*r.LastInboundAt) >= 24*time.Hour {
			err = &whatsapp.GraphError{Code: 131047, Message: "fora da janela de 24 h (verificado localmente)"}
			break
		}
		txt := ""
		if o.Texto != nil {
			txt = *o.Texto
		}
		res, err = s.sender.SendText(ctx, to, txt)
	default:
		tpl := whatsapp.Templates[deref(o.TemplateName)]
		mediaID, filename := deref(o.MediaID), ""
		if o.Tipo == "document" {
			filename = "fechamento-lote-" + strings.ReplaceAll(o.Params["lote"], "/", "-") + ".pdf"
			if mediaID == "" {
				mediaID, err = s.subirPDF(ctx, o, filename)
				if err == nil {
					o.MediaID = &mediaID
				}
			}
		}
		if err == nil {
			suffix := ""
			if o.LoteID != nil {
				suffix = o.LoteID.String()
			}
			lang := deref(o.TemplateLang)
			if lang == "" {
				lang = s.cfg.Lang
			}
			res, err = s.sender.SendTemplate(ctx, to, tpl.Nome, lang, tpl.Componentes(o.Params, mediaID, filename, suffix))
		}
	}
	o.Attempts++
	if err == nil {
		o.Status, o.WAMID, o.LastErrorCode, o.LastErrorTitle = model.WAStatusSentAPI, &res.WAMID, nil, nil
		if res.WaID != "" && (r.WaID == nil || *r.WaID != res.WaID) {
			if uerr := tx.Model(&model.WhatsappRecipient{}).Where("numero = ?", r.Numero).Update("wa_id", res.WaID).Error; uerr != nil {
				return uerr
			}
		}
		return tx.Save(o).Error
	}
	return s.tratarErro(tx, o, &r, err)
}

func (s *WhatsappService) subirPDF(ctx context.Context, o *model.WhatsappOutbox, filename string) (string, error) {
	if s.pdf == nil || o.LoteID == nil {
		return "", &whatsapp.GraphError{Code: 131053, Message: "pdf indisponivel"}
	}
	data, err := s.pdf.PDFFechamento(ctx, *o.LoteID)
	if err != nil {
		return "", &whatsapp.GraphError{Code: 131053, Message: "falha ao gerar o pdf"}
	}
	return s.sender.UploadMedia(ctx, "application/pdf", filename, data)
}

func deref(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

func (s *WhatsappService) finalizar(tx *gorm.DB, o *model.WhatsappOutbox, status string, code *int, title string) error {
	o.Status, o.LastErrorCode = status, code
	if title != "" {
		o.LastErrorTitle = &title
	}
	return tx.Save(o).Error
}

func (s *WhatsappService) tratarErro(tx *gorm.DB, o *model.WhatsappOutbox, r *model.WhatsappRecipient, err error) error {
	var ge *whatsapp.GraphError
	code := 0
	titulo := err.Error()
	if errors.As(err, &ge) {
		code = ge.Code
		titulo = ge.Message
		if ge.Title != "" {
			titulo = ge.Title + ": " + ge.Message
		}
	}
	if len(titulo) > 300 {
		titulo = titulo[:300]
	}
	var codePtr *int
	if code != 0 {
		codePtr = &code
	}
	o.LastErrorCode, o.LastErrorTitle = codePtr, &titulo
	retry := func(d time.Duration) error {
		if o.Attempts >= whatsapp.MaxTentativas {
			s.alertar("Mensagem de WhatsApp falhou", fmt.Sprintf("Mensagem %s falhou apos %d tentativas (codigo %d).", o.ID, o.Attempts, code))
			o.Status = model.WAStatusFailed
		} else {
			o.Status, o.NextAttemptAt = model.WAStatusRetry, s.now().Add(d)
		}
		return tx.Save(o).Error
	}
	agora := s.now()
	switch whatsapp.Classificar(err) {
	case whatsapp.AcaoRetry:
		return retry(whatsapp.Backoff(o.Attempts, s.rnd))
	case whatsapp.AcaoRetryPar:
		return retry(6*time.Second + whatsapp.Backoff(o.Attempts, s.rnd))
	case whatsapp.AcaoRetryMidia:
		if o.Attempts >= 2 {
			o.Status = model.WAStatusFailed
			return tx.Save(o).Error
		}
		return retry(whatsapp.Backoff(o.Attempts, s.rnd))
	case whatsapp.AcaoNaoEntregavel:
		if uerr := tx.Model(&model.WhatsappRecipient{}).Where("numero = ?", r.Numero).Update("nao_entregavel_em", agora).Error; uerr != nil {
			return uerr
		}
		s.logger.Info("whatsapp: numero nao entregavel", slog.String("recipient_id", r.ID.String()))
		if s.avisos != nil {
			nome := "o destinatario"
			if r.Nome != nil && *r.Nome != "" {
				nome = *r.Nome
			}
			if aerr := s.avisos.EnviarParaLote(context.Background(), r.LoteID, uuid.Nil, notificacao.Mensagem{
				Tipo: notificacao.TipoWhatsApp, Titulo: "WhatsApp nao entregue",
				Corpo: "O WhatsApp nao conseguiu entregar a mensagem para " + nome + ". Confira o numero na tela de WhatsApp do lote.",
				Dados: map[string]interface{}{"lote_id": r.LoteID.String(), "recipient_id": r.ID.String(), "rota": "/lotes/" + r.LoteID.String() + "/whatsapp"},
			}); aerr != nil {
				s.logger.Warn("whatsapp: aviso de nao entregavel falhou", slog.Any("error", aerr))
			}
		}
	case whatsapp.AcaoOptOut:
		if uerr := tx.Model(&model.WhatsappRecipient{}).Where("numero = ?", r.Numero).Update("opt_out_em", agora).Error; uerr != nil {
			return uerr
		}
	case whatsapp.AcaoPausarFila:
		s.mu.Lock()
		s.pausadoAte = agora.Add(time.Hour)
		s.mu.Unlock()
		s.alertar("Fila do WhatsApp pausada", "A Meta sinalizou limite de qualidade/spam (131048). Envios pausados por 1 hora; verifique o quality rating do numero.")
		o.Attempts--
		return retry(time.Hour)
	case whatsapp.AcaoPararWorker:
		s.mu.Lock()
		s.parado = true
		s.mu.Unlock()
		s.alertar("WhatsApp parado", fmt.Sprintf("A Graph API recusou o token ou a conta (codigo %d). O envio foi interrompido ate reiniciar o servico com a configuracao corrigida.", code))
		o.Attempts--
		return retry(time.Minute)
	case whatsapp.AcaoAlertarTemplate:
		s.alertar("Template do WhatsApp com problema", fmt.Sprintf("Template %s recusado (codigo %d): %s", deref(o.TemplateName), code, titulo))
	case whatsapp.AcaoAlertarBug:
		s.alertar("Parametro invalido no WhatsApp", fmt.Sprintf("Mensagem %s recusada (codigo %d): %s", o.ID, code, titulo))
	}
	o.Status = model.WAStatusFailed
	return tx.Save(o).Error
}

// ─── Webhook ─────────────────────────────────────────────────────────

// ProcessarEventos trata os eventos gravados pelo webhook (status e
// mensagens recebidas). Idempotente: o evento e marcado como processado.
func (s *WhatsappService) ProcessarEventos(ctx context.Context) (int, error) {
	evs, err := s.repo.EventosPendentes(ctx, 50)
	if err != nil {
		return 0, err
	}
	for _, ev := range evs {
		var erro *string
		if perr := s.processarEvento(ctx, []byte(ev.Payload)); perr != nil {
			m := perr.Error()
			erro = &m
			s.logger.Error("whatsapp: evento do webhook com erro", slog.String("evento", ev.ID), slog.Any("error", perr))
		}
		if err := s.repo.MarcarEvento(ctx, ev.ID, erro); err != nil {
			return 0, err
		}
	}
	return len(evs), nil
}

func (s *WhatsappService) processarEvento(ctx context.Context, body []byte) error {
	p, err := whatsapp.Parse(body)
	if err != nil {
		return err
	}
	for _, e := range p.Entry {
		for _, ch := range e.Changes {
			for _, st := range ch.Value.Statuses {
				if err := s.aplicarStatus(ctx, st); err != nil {
					return err
				}
			}
			for _, m := range ch.Value.Messages {
				if err := s.tratarInbound(ctx, m); err != nil {
					return err
				}
			}
		}
	}
	return nil
}

func (s *WhatsappService) aplicarStatus(ctx context.Context, st whatsapp.Status) error {
	var pricing *string
	if st.Pricing != nil && st.Pricing.Category != "" {
		pricing = &st.Pricing.Category
	}
	switch st.Status {
	case "failed":
		var code *int
		var title *string
		if len(st.Errors) > 0 {
			code, title = &st.Errors[0].Code, &st.Errors[0].Title
			if st.Errors[0].Code == 131050 || st.Errors[0].Code == 131026 {
				col := "opt_out_em"
				if st.Errors[0].Code == 131026 {
					col = "nao_entregavel_em"
				}
				if err := s.repo.DB().WithContext(ctx).Model(&model.WhatsappRecipient{}).
					Where("numero = ? OR wa_id = ?", st.RecipientID, st.RecipientID).Update(col, s.now()).Error; err != nil {
					return err
				}
			}
		}
		return s.repo.AtualizarStatusPorWAMID(ctx, st.ID, model.WAStatusFailed, 0, code, title, pricing)
	case "sent":
		return s.repo.AtualizarStatusPorWAMID(ctx, st.ID, model.WAStatusSentAPI, 1, nil, nil, pricing)
	case "delivered", "read":
		return s.repo.AtualizarStatusPorWAMID(ctx, st.ID, st.Status, whatsapp.RankStatus(st.Status), nil, nil, pricing)
	}
	return nil
}

func (s *WhatsappService) tratarInbound(ctx context.Context, m whatsapp.Inbound) error {
	novo, err := s.repo.RegistrarInbound(ctx, m.ID, m.From, m.Type)
	if err != nil || !novo {
		return err
	}
	rs, err := s.repo.FindRecipientsByNumero(m.From)
	if err != nil || len(rs) == 0 {
		return err
	}
	agora := s.now()
	db := s.repo.DB().WithContext(ctx).Model(&model.WhatsappRecipient{}).Where("numero = ? OR wa_id = ?", m.From, m.From)
	if err := db.Update("last_inbound_at", agora).Error; err != nil {
		return err
	}
	texto := m.TextoResposta()
	var acao, resposta string
	switch {
	case whatsapp.EhOptOut(texto):
		acao, resposta = "optout", "Pronto: você não vai mais receber mensagens do eGranja neste número. Para voltar a receber, responda ACEITAR."
		err = s.repo.DB().WithContext(ctx).Model(&model.WhatsappRecipient{}).Where("numero = ? OR wa_id = ?", m.From, m.From).
			Update("opt_out_em", agora).Error
	case whatsapp.EhOptIn(texto):
		origem := "inbound"
		if m.Button != nil || m.Interactive != nil {
			origem = "template_optin"
		}
		acao, resposta = "optin", "Obrigado! Você vai receber os relatórios do eGranja por aqui. Para parar, responda SAIR."
		err = s.repo.DB().WithContext(ctx).Model(&model.WhatsappRecipient{}).Where("numero = ? OR wa_id = ?", m.From, m.From).
			Updates(map[string]interface{}{"consentimento_em": agora, "consentimento_origem": origem, "opt_out_em": nil}).Error
	default:
		return nil // canal bidirecional fica para fase posterior (diag §4.8)
	}
	if err != nil {
		return err
	}
	if err := s.repo.MarcarAcaoInbound(ctx, m.ID, acao); err != nil {
		return err
	}
	r := rs[0]
	o := &model.WhatsappOutbox{
		IdempotencyKey: "confirmacao:" + m.ID, RecipientID: r.ID, LoteID: &r.LoteID, Numero: r.Numero,
		Tipo: "text", TipoEnvio: waTipoConfirmacao, Texto: &resposta, Params: model.StringMap{},
	}
	if _, err := s.repo.Enfileirar(ctx, o); err != nil {
		return err
	}
	s.acordar()
	return nil
}
