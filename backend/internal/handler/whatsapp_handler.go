package handler

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/whatsapp"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// WhatsappHandler expoe o WhatsApp do lote (D43). O lote vem autorizado
// pelo middleware de authz (WA-002/003 cobertos no service e no repositorio).
type WhatsappHandler struct {
	svc    *service.WhatsappService
	repo   *repository.WhatsappRepository
	logger *slog.Logger
}

// NewWhatsappHandler cria o handler.
func NewWhatsappHandler(svc *service.WhatsappService, repo *repository.WhatsappRepository, logger *slog.Logger) *WhatsappHandler {
	return &WhatsappHandler{svc: svc, repo: repo, logger: logger}
}

func (h *WhatsappHandler) fail(c *gin.Context, err error) {
	switch {
	case errors.Is(err, whatsapp.ErrNumeroInvalido):
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "numero", Message: "Numero invalido. Use DDD + numero (ex.: 49 99900-0101) ou +DDI para outro pais."}})
	case errors.Is(err, repository.ErrWhatsappNumeroDuplicado):
		dto.RespondError(c, http.StatusConflict, dto.CodeConflict, "Este numero ja esta cadastrado neste lote.")
	case errors.Is(err, repository.ErrWhatsappRecipientNotFound):
		dto.RespondNotFound(c, "Destinatario nao encontrado neste lote.")
	case errors.Is(err, service.ErrWATipoInvalido):
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "tipo_envio", Message: "Use pesagem, mortalidade, resumo_diario ou fechamento (data AAAA-MM-DD)."}})
	case errors.Is(err, service.ErrWASemDados):
		dto.RespondNotFound(c, "Nao ha registro deste lote para montar a mensagem.")
	case errors.Is(err, service.ErrWATitularNaoConfere):
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "titular", Message: "So o titular pode consentir: o numero precisa ser o telefone do seu perfil."}})
	case errors.Is(err, service.ErrWADesabilitado):
		dto.RespondError(c, http.StatusConflict, "WHATSAPP_CLOUD_DESABILITADO", "O envio automatico pela API oficial do WhatsApp nao esta configurado. Use o compartilhamento pelo app.")
	case errors.Is(err, service.ErrWASemConsentimento):
		dto.RespondError(c, http.StatusConflict, "WHATSAPP_SEM_CONSENTIMENTO", "O destinatario ainda nao aceitou receber mensagens do eGranja.")
	case errors.Is(err, service.ErrWAOptOut):
		dto.RespondError(c, http.StatusConflict, "WHATSAPP_OPT_OUT", "O destinatario pediu para nao receber mais mensagens.")
	case errors.Is(err, service.ErrWANaoEntregavel):
		dto.RespondError(c, http.StatusConflict, "WHATSAPP_NAO_ENTREGAVEL", "Este numero nao recebe mensagens do WhatsApp.")
	case errors.Is(err, service.ErrWAConsentimentoUsuario):
		dto.RespondError(c, http.StatusPreconditionRequired, "CONSENTIMENTO_NECESSARIO", "Para enviar pela API oficial do WhatsApp e preciso aceitar o uso do WhatsApp (Privacidade).")
	case errors.Is(err, service.ErrWAPDFIndisponivel):
		dto.RespondError(c, http.StatusConflict, "WHATSAPP_PDF_INDISPONIVEL", "O PDF do fechamento ainda nao pode ser enviado pela API; compartilhe pelo app.")
	default:
		h.logger.Error("erro no whatsapp", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro no WhatsApp.")
	}
}

// Status informa se a Cloud API esta ligada (o app decide o botao).
func (h *WhatsappHandler) Status(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, gin.H{"cloud_api_habilitada": h.svc.Habilitado(), "canal_padrao": "deep_link"})
}

// Templates lista o catalogo para submissao na Meta (admin).
func (h *WhatsappHandler) Templates(c *gin.Context) {
	out := make([]whatsapp.Template, 0, len(whatsapp.Templates))
	for _, t := range whatsapp.Templates {
		out = append(out, t)
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// ListRecipients lista os destinatarios do lote com a situacao do opt-in.
func (h *WhatsappHandler) ListRecipients(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	rs, err := h.svc.Listar(lote.ID)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, rs)
}

// CreateRecipient cadastra um destinatario (numero normalizado em E.164).
func (h *WhatsappHandler) CreateRecipient(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	var in service.NovoDestinatario
	if err := c.ShouldBindJSON(&in); err != nil || in.Numero == "" {
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "numero", Message: "Informe o numero."}})
		return
	}
	r, err := h.svc.CriarDestinatario(c.Request.Context(), lote, userID, in)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, r)
}

// DeleteRecipient remove (soft delete) o destinatario do lote.
func (h *WhatsappHandler) DeleteRecipient(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	rid, err := uuid.Parse(c.Param("rid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do destinatario invalido.")
		return
	}
	if err := h.repo.DeleteRecipient(lote.ID, rid); err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, map[string]string{"message": "Destinatario removido."})
}

// Convidar reenvia o convite de opt-in pela Cloud API.
func (h *WhatsappHandler) Convidar(c *gin.Context) {
	userID, _ := middleware.GetUserIDFromContext(c)
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	rid, err := uuid.Parse(c.Param("rid"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do destinatario invalido.")
		return
	}
	r, err := h.repo.FindRecipientByID(lote.ID, rid)
	if err != nil {
		h.fail(c, err)
		return
	}
	if err := h.svc.Convidar(c.Request.Context(), lote, userID, r); err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusAccepted, map[string]string{"message": "Convite enfileirado."})
}

func pedidoDaQuery(c *gin.Context) (service.PedidoMensagem, bool) {
	p := service.PedidoMensagem{TipoEnvio: c.Query("tipo"), Data: c.Query("data")}
	if s := c.Query("ref_id"); s != "" {
		id, err := uuid.Parse(s)
		if err != nil {
			dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ref_id invalido.")
			return p, false
		}
		switch p.TipoEnvio {
		case service.WATipoPesagem:
			p.PesagemID = &id
		case service.WATipoMortalidade:
			p.MortalidadeID = &id
		}
	}
	return p, true
}

// Previa monta a mensagem no backend (?tipo=&ref_id=&data=).
func (h *WhatsappHandler) Previa(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	p, ok := pedidoDaQuery(c)
	if !ok {
		return
	}
	m, err := h.svc.Previa(lote, p)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, m)
}

// Compartilhar registra o compartilhamento manual (deep link, WA-001).
func (h *WhatsappHandler) Compartilhar(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	var in service.PedidoEnvio
	if err := c.ShouldBindJSON(&in); err != nil || in.RecipientID == uuid.Nil {
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "recipient_id", Message: "Informe o destinatario."}})
		return
	}
	out, err := h.svc.Compartilhar(lote, userID, in)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, out)
}

// Enviar enfileira na Cloud API (202; 200 se ja estava na fila).
func (h *WhatsappHandler) Enviar(c *gin.Context) {
	userID, ok := middleware.GetUserIDFromContext(c)
	if !ok {
		dto.RespondUnauthorized(c, "Usuario nao autenticado.")
		return
	}
	lote, err := loteAutorizado(c, userID)
	if err != nil {
		return
	}
	var in service.PedidoEnvio
	if err := c.ShouldBindJSON(&in); err != nil || in.RecipientID == uuid.Nil {
		dto.RespondValidationError(c, []dto.ErrorDetail{{Field: "recipient_id", Message: "Informe o destinatario."}})
		return
	}
	o, criada, err := h.svc.Enviar(c.Request.Context(), lote, userID, in)
	if err != nil {
		h.fail(c, err)
		return
	}
	status := http.StatusAccepted
	if !criada {
		status = http.StatusOK
	}
	dto.RespondSuccess(c, status, o)
}

// Historico lista compartilhamentos e envios do lote.
func (h *WhatsappHandler) Historico(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	page, size := dto.ParsePagination(c)
	items, total, err := h.svc.Historico(lote.ID, page, size)
	if err != nil {
		h.fail(c, err)
		return
	}
	dto.RespondSuccessWithPagination(c, items, dto.NewPaginationMeta(page, size, total))
}

// ─── Webhook publico (/api/v1/webhooks/whatsapp) ──────────────────────

// WebhookVerify responde o desafio de verificacao da Meta.
func (h *WhatsappHandler) WebhookVerify(c *gin.Context) {
	cfg := h.svc.Config()
	if !cfg.Enabled {
		dto.RespondNotFound(c, "Recurso nao encontrado.")
		return
	}
	if c.Query("hub.mode") == "subscribe" && whatsapp.VerificarToken(cfg.VerifyToken, c.Query("hub.verify_token")) {
		c.String(http.StatusOK, c.Query("hub.challenge"))
		return
	}
	dto.RespondForbidden(c, "Token de verificacao invalido.")
}

// WebhookReceive valida a assinatura, grava o evento cru (idempotente) e
// responde 200 na hora; o processamento e assincrono.
func (h *WhatsappHandler) WebhookReceive(c *gin.Context) {
	cfg := h.svc.Config()
	if !cfg.Enabled {
		dto.RespondNotFound(c, "Recurso nao encontrado.")
		return
	}
	body, err := io.ReadAll(io.LimitReader(c.Request.Body, 1<<20+1))
	if err != nil || len(body) > 1<<20 {
		dto.RespondError(c, http.StatusRequestEntityTooLarge, dto.CodePayloadTooLarge, "Corpo grande demais.")
		return
	}
	if !whatsapp.VerificarAssinatura(cfg.AppSecret, body, c.GetHeader("X-Hub-Signature-256")) {
		dto.RespondUnauthorized(c, "Assinatura invalida.")
		return
	}
	if _, err := whatsapp.Parse(body); err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "JSON invalido.")
		return
	}
	sum := sha256.Sum256(body)
	if _, err := h.repo.RegistrarEvento(c.Request.Context(), hex.EncodeToString(sum[:]), body); err != nil {
		h.logger.Error("whatsapp: falha ao gravar evento do webhook", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao registrar o evento.")
		return
	}
	h.svc.Acordar()
	c.Status(http.StatusOK)
}
