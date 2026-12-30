package handler

import (
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
)

// SanidadeHandler gerencia vacinacoes, medicamentos, visitantes, GTA,
// biosseguridade e vacinas programadas. Toda autorizacao vem do middleware de
// rota (internal/authz): o handler so le o recurso autorizado do contexto.
type SanidadeHandler struct {
	vacinacaoRepo   *repository.VacinacaoRepository
	medicamentoRepo *repository.MedicamentoRepository
	visitanteRepo   *repository.VisitanteRepository
	san             *sanidade.Service
	trilha          *trilha.Service
	validate        *validator.Validate
	logger          *slog.Logger
	midias          *service.MidiaService // fotos do checklist de biosseguridade (000301)
}

// WithMidias liga a validacao das fotos do checklist de biosseguridade.
func (h *SanidadeHandler) WithMidias(m *service.MidiaService) *SanidadeHandler {
	h.midias = m
	return h
}

// NewSanidadeHandler cria o handler de sanidade.
func NewSanidadeHandler(
	vacinacaoRepo *repository.VacinacaoRepository,
	medicamentoRepo *repository.MedicamentoRepository,
	visitanteRepo *repository.VisitanteRepository,
	san *sanidade.Service,
	trilha *trilha.Service,
	logger *slog.Logger,
) *SanidadeHandler {
	return &SanidadeHandler{
		vacinacaoRepo: vacinacaoRepo, medicamentoRepo: medicamentoRepo, visitanteRepo: visitanteRepo,
		san: san, trilha: trilha, validate: validator.New(), logger: logger,
	}
}

func (h *SanidadeHandler) internalError(c *gin.Context, msg string, err error) {
	h.logger.Error(msg, slog.Any("error", err))
	dto.RespondInternalError(c, msg+".")
}

func parseData(c *gin.Context, valor, campo string) (time.Time, bool) {
	t, err := time.Parse("2006-01-02", valor)
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, campo+" inválida. Use o formato AAAA-MM-DD.")
		return time.Time{}, false
	}
	return t, true
}

func vacinacaoResp(v model.Vacinacao) dto.VacinacaoResponse {
	return dto.VacinacaoResponse{
		ID: v.ID, LoteID: v.LoteID, Data: v.Data, Vacina: v.Vacina, LoteProduto: v.LoteProduto,
		ViaAdministracao: v.ViaAdministracao, Responsavel: v.Responsavel, Observacao: v.Observacao, CreatedAt: v.CreatedAt,
		Local: v.Local, LoteOrigemID: v.LoteOrigemID, Dose: v.Dose, Fabricante: v.Fabricante, TipoProduto: v.TipoProduto,
	}
}

func medicamentoResp(m model.Medicamento, emCarencia bool) dto.MedicamentoResponse {
	return dto.MedicamentoResponse{
		ID: m.ID, LoteID: m.LoteID, DataInicio: m.DataInicio, DataFim: m.DataFim, Medicamento: m.Medicamento,
		Dosagem: m.Dosagem, Via: m.Via, PeriodoCarenciaDias: m.PeriodoCarenciaDias, Responsavel: m.Responsavel,
		Observacao: m.Observacao, EmCarencia: emCarencia, CreatedAt: m.CreatedAt,
		Quantidade: m.Quantidade, Unidade: m.Unidade, Partida: m.Partida, Validade: m.Validade,
		VeterinarioID: m.VeterinarioID, VeterinarioNome: m.VeterinarioNome, VeterinarioCRMV: m.VeterinarioCRMV,
		Prescricao: m.Prescricao, LiberacaoEm: m.LiberacaoEm(), ValidadeVencida: m.ValidadeVencida(),
	}
}

// ListVacinacoes godoc
// @Summary      Listar vacinacoes
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=[]dto.VacinacaoResponse}
// @Router       /lotes/{id}/vacinacoes [get]
func (h *SanidadeHandler) ListVacinacoes(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	vacinacoes, err := h.vacinacaoRepo.FindByLote(lote.ID)
	if err != nil {
		h.internalError(c, "Erro ao listar vacinacoes", err)
		return
	}
	resp := make([]dto.VacinacaoResponse, 0, len(vacinacoes))
	for _, v := range vacinacoes {
		resp = append(resp, vacinacaoResp(v))
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// CreateVacinacao godoc
// @Summary      Registrar vacinacao
// @Tags         sanidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body dto.CreateVacinacaoRequest true "Dados da vacinacao"
// @Success      201 {object} dto.SuccessResponse{data=dto.VacinacaoResponse}
// @Router       /lotes/{id}/vacinacoes [post]
func (h *SanidadeHandler) CreateVacinacao(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	var req dto.CreateVacinacaoRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	data, ok := parseData(c, req.Data, "Data")
	if !ok {
		return
	}
	v := model.Vacinacao{
		LoteID: lote.ID, Data: data, Vacina: req.Vacina, LoteProduto: req.LoteProduto,
		ViaAdministracao: req.ViaAdministracao, Responsavel: req.Responsavel, Observacao: req.Observacao,
		Local: req.Local, LoteOrigemID: req.LoteOrigemID, Dose: req.Dose, Fabricante: req.Fabricante, TipoProduto: req.TipoProduto,
	}
	if err := h.san.RegistrarVacinacao(c.Request.Context(), &v); err != nil {
		var ve *sanidade.ValidacaoError
		if errors.As(err, &ve) {
			dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, ve.Mensagem,
				dto.ErrorDetail{Field: ve.Campo, Message: ve.Mensagem})
			return
		}
		h.internalError(c, "Erro ao registrar vacinacao", err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, vacinacaoResp(v))
}

// ListMedicamentos godoc
// @Summary      Listar medicamentos
// @Description  em_carencia compara data_fim + carencia com a data prevista de abate do lote (D26).
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=[]dto.MedicamentoResponse}
// @Router       /lotes/{id}/medicamentos [get]
func (h *SanidadeHandler) ListMedicamentos(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	meds, err := h.medicamentoRepo.FindByLote(lote.ID)
	if err != nil {
		h.internalError(c, "Erro ao listar medicamentos", err)
		return
	}
	_, bloqueiam := sanidade.CalcularCarencia(meds, lote.DataPrevistaAbate)
	emCarencia := map[uuid.UUID]bool{}
	for _, m := range bloqueiam {
		emCarencia[m.ID] = true
	}
	resp := make([]dto.MedicamentoResponse, 0, len(meds))
	for _, m := range meds {
		resp = append(resp, medicamentoResp(m, emCarencia[m.ID]))
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// CreateMedicamento godoc
// @Summary      Registrar medicamento
// @Description  Campos da ficha da integradora (D121). Operador tambem registra (acao Registro).
// @Tags         sanidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body sanidade.MedicamentoInput true "Dados do medicamento"
// @Success      201 {object} dto.SuccessResponse{data=dto.MedicamentoResponse}
// @Router       /lotes/{id}/medicamentos [post]
func (h *SanidadeHandler) CreateMedicamento(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	var req sanidade.MedicamentoInput
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	var uid *uuid.UUID
	if u, ok := middleware.GetUserIDFromContext(c); ok {
		uid = &u
	}
	m, err := h.san.RegistrarMedicamento(c.Request.Context(), lote.ID, req, uid)
	if err != nil {
		var ve *sanidade.ValidacaoError
		if errors.As(err, &ve) {
			dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, ve.Mensagem,
				dto.ErrorDetail{Field: ve.Campo, Message: ve.Mensagem})
			return
		}
		h.internalError(c, "Erro ao registrar medicamento", err)
		return
	}
	_, bloqueia := sanidade.CalcularCarencia([]model.Medicamento{*m}, lote.DataPrevistaAbate)
	dto.RespondSuccess(c, http.StatusCreated, medicamentoResp(*m, len(bloqueia) > 0))
}

// ── Visitantes (D62) ─────────────────────────────────────────────────────

// visitanteResp monta a resposta. O documento ja esta mascarado no banco; a
// placa so aparece inteira para dono e editor.
func visitanteResp(v model.Visitante, mascarar bool) dto.VisitanteResponse {
	av := sanidade.AvaliarVisitante(v.DataEntrada, v.UltimoContatoAves)
	r := dto.VisitanteResponse{
		ID: v.ID, GranjaID: v.GranjaID, Nome: v.Nome, Origem: v.Origem, Motivo: v.Motivo,
		UltimoContatoAves: v.UltimoContatoAves, DataEntrada: v.DataEntrada, DataSaida: v.DataSaida,
		Observacao: v.Observacao, CreatedAt: v.CreatedAt, Alerta48h: av.Alerta, HorasDesdeContato: av.Horas,
		Mascarado: mascarar,
	}
	if v.Documento != nil {
		doc := sanidade.MascararDocumento(*v.Documento) // defesa: dado antigo nunca sai inteiro
		r.Documento = &doc
	}
	if v.PlacaVeiculo != nil {
		p := *v.PlacaVeiculo
		if mascarar {
			p = sanidade.MascararPlaca(p)
		}
		r.PlacaVeiculo = &p
	}
	return r
}

// veCompleto: so dono e editor veem a placa inteira; tecnico e visualizador, mascarada.
func veCompleto(c *gin.Context) bool {
	d, ok := authz.DecisionFrom(c)
	return ok && (d.Owner || d.Colaborador == authz.PermEditor)
}

// ListVisitantes godoc
// @Summary      Listar visitantes
// @Description  Documento sempre mascarado; placa mascarada para tecnico e visualizador.
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Success      200 {object} dto.SuccessResponse{data=[]dto.VisitanteResponse}
// @Router       /granjas/{id}/visitantes [get]
func (h *SanidadeHandler) ListVisitantes(c *gin.Context) {
	granja, _, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	page, perPage := dto.ParsePagination(c)
	visitantes, total, err := h.visitanteRepo.FindByGranja(granja.ID, page, perPage)
	if err != nil {
		h.internalError(c, "Erro ao listar visitantes", err)
		return
	}
	mascarar := !veCompleto(c)
	resp := make([]dto.VisitanteResponse, 0, len(visitantes))
	for _, v := range visitantes {
		resp = append(resp, visitanteResp(v, mascarar))
	}
	dto.RespondSuccessWithPagination(c, resp, dto.NewPaginationMeta(page, perPage, total))
}

// CreateVisitante godoc
// @Summary      Registrar visitante
// @Description  O documento e guardado mascarado (so os ultimos 4 caracteres). Entrada com menos de 48 h do ultimo contato com aves gera alerta e notificacao.
// @Tags         sanidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Param        body body dto.CreateVisitanteRequest true "Dados do visitante"
// @Success      201 {object} dto.SuccessResponse{data=dto.VisitanteResponse}
// @Router       /granjas/{id}/visitantes [post]
func (h *SanidadeHandler) CreateVisitante(c *gin.Context) {
	granja, _, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	var req dto.CreateVisitanteRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	entrada, perr := time.Parse("2006-01-02T15:04:05", req.DataEntrada)
	if perr != nil {
		if entrada, perr = time.Parse(time.RFC3339, req.DataEntrada); perr != nil {
			if entrada, perr = time.Parse("2006-01-02", req.DataEntrada); perr != nil {
				dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Data de entrada inválida.")
				return
			}
		}
	}
	v := model.Visitante{
		GranjaID: granja.ID, Nome: req.Nome, Origem: req.Origem, Motivo: req.Motivo,
		PlacaVeiculo: req.PlacaVeiculo, DataEntrada: entrada, Observacao: req.Observacao,
	}
	if req.Documento != nil && *req.Documento != "" {
		doc := sanidade.MascararDocumento(*req.Documento)
		v.Documento = &doc
	}
	if req.UltimoContatoAves != nil && *req.UltimoContatoAves != "" {
		uca, ok := parseData(c, *req.UltimoContatoAves, "Data do ultimo contato com aves")
		if !ok {
			return
		}
		v.UltimoContatoAves = &uca
	}
	if err := h.visitanteRepo.Create(&v); err != nil {
		h.internalError(c, "Erro ao registrar visitante", err)
		return
	}
	resp := visitanteResp(v, !veCompleto(c))
	if resp.Alerta48h && resp.HorasDesdeContato != nil {
		if err := h.san.NotificarVisitante48h(c.Request.Context(), granja.ID, *resp.HorasDesdeContato); err != nil {
			h.logger.Error("falha ao notificar visitante com menos de 48 h", slog.Any("error", err))
		}
	}
	dto.RespondSuccess(c, http.StatusCreated, resp)
}

// RegistrarSaidaVisitante godoc
// @Summary      Registrar saida de visitante
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Param        vid path string true "ID do visitante"
// @Success      200 {object} dto.SuccessResponse
// @Router       /granjas/{id}/visitantes/{vid}/saida [patch]
func (h *SanidadeHandler) RegistrarSaidaVisitante(c *gin.Context) {
	granja, _, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	vid, perr := uuid.Parse(c.Param("vid"))
	if perr != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID do visitante inválido.")
		return
	}
	if err := h.visitanteRepo.RegistrarSaida(vid, granja.ID); err != nil {
		if errors.Is(err, repository.ErrVisitanteNotFound) {
			dto.RespondNotFound(c, "Visitante não encontrado.")
			return
		}
		h.internalError(c, "Erro ao registrar saida", err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, map[string]string{"message": "Saída registrada."})
}

// ── Trilha de auditoria (D17) ────────────────────────────────────────────

// GetRastreabilidade godoc
// @Summary      Trilha de auditoria do lote
// @Description  Elos em ordem, com o resultado da verificacao (SHA-256 recalculado).
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=dto.TrilhaCadeiaResponse}
// @Router       /lotes/{id}/rastreabilidade [get]
func (h *SanidadeHandler) GetRastreabilidade(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	resp, err := montarCadeia(c, h.trilha, lote.ID)
	if err != nil {
		h.internalError(c, "Erro ao buscar a trilha de auditoria", err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// ── GTA (REQ-006, DOM-013) ───────────────────────────────────────────────

// GetGTA godoc
// @Summary      Dados da GTA do lote
// @Description  Resumo do lote, carencia na data prevista de abate (D26) e GTAs emitidas.
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=dto.GTAResumoResponse}
// @Router       /lotes/{id}/gta [get]
func (h *SanidadeHandler) GetGTA(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	vacinacoes, err := h.vacinacaoRepo.FindByLote(lote.ID)
	if err != nil {
		h.internalError(c, "Erro ao montar os dados da GTA", err)
		return
	}
	meds, err := h.medicamentoRepo.FindByLote(lote.ID)
	if err != nil {
		h.internalError(c, "Erro ao montar os dados da GTA", err)
		return
	}
	if err := h.montarGTA(c, lote, vacinacoes, meds); err != nil {
		h.internalError(c, "Erro ao montar os dados da GTA", err)
	}
}

func (h *SanidadeHandler) montarGTA(c *gin.Context, lote *model.Lote, vacs []model.Vacinacao, meds []model.Medicamento) error {
	ctx := c.Request.Context()
	vivas, err := h.san.AvesVivas(ctx, lote)
	if err != nil {
		return err
	}
	em, bloqueiam, err := h.san.LoteEmCarencia(ctx, lote.ID, lote.DataPrevistaAbate)
	if err != nil {
		return err
	}
	gtas, err := h.san.ListarGTAs(ctx, lote.ID)
	if err != nil {
		return err
	}
	resp := dto.GTAResumoResponse{
		LoteID: lote.ID, Galpao: lote.Galpao.Nome, DataAlojamento: lote.DataAlojamento.Format("2006-01-02"),
		DataPrevistaAbate: lote.DataPrevistaAbate.Format("2006-01-02"), Tipo: lote.Tipo, Linhagem: lote.Linhagem,
		AvesAlojadas: lote.Quantidade, AvesVivas: vivas, EmCarencia: em, Carencia: bloqueiam,
		Vacinacoes: []dto.VacinacaoResponse{}, Medicamentos: []dto.MedicamentoResponse{}, Gtas: gtas,
	}
	if resp.Carencia == nil {
		resp.Carencia = []sanidade.Medicamento{}
	}
	if resp.Gtas == nil {
		resp.Gtas = []sanidade.GTA{}
	}
	emCarencia := map[uuid.UUID]bool{}
	for _, m := range bloqueiam {
		emCarencia[m.ID] = true
	}
	for _, v := range vacs {
		resp.Vacinacoes = append(resp.Vacinacoes, vacinacaoResp(v))
	}
	for _, m := range meds {
		resp.Medicamentos = append(resp.Medicamentos, medicamentoResp(m, emCarencia[m.ID]))
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
	return nil
}

// RegistrarGTA godoc
// @Summary      Registrar GTA do lote (entrada de pintos ou saida para abate)
// @Description  O Granjex registra a guia emitida pelo orgao estadual; nunca emite (D106). Na saida, bloqueia (409 LOTE_EM_CARENCIA) com medicamento em carencia na data de abate, a menos que venha justificativa (D26). A entrada nao tem data de abate nem regra de carencia (D107).
// @Tags         sanidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body sanidade.GTAInput true "Dados da GTA"
// @Success      201 {object} dto.SuccessResponse{data=sanidade.GTA}
// @Router       /lotes/{id}/gta [post]
func (h *SanidadeHandler) RegistrarGTA(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	var req sanidade.GTAInput
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	g, err := h.san.RegistrarGTA(c.Request.Context(), uid, lote, req)
	var carencia *sanidade.CarenciaError
	var ve *sanidade.ValidacaoError
	switch {
	case errors.As(err, &carencia):
		dto.RespondErrorDetails(c, http.StatusConflict, "LOTE_EM_CARENCIA",
			"O lote tem medicamento em carência na data de abate. Informe uma justificativa para registrar mesmo assim.",
			map[string]interface{}{"medicamentos": carencia.Medicamentos})
	case errors.Is(err, sanidade.ErrQuantidadeExcede):
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "A quantidade supera as aves vivas do lote.",
			dto.ErrorDetail{Field: "quantidade", Message: "Maior que as aves vivas do lote."})
	case errors.As(err, &ve):
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, ve.Mensagem,
			dto.ErrorDetail{Field: ve.Campo, Message: ve.Mensagem})
	case err != nil:
		h.internalError(c, "Erro ao registrar a GTA", err)
	default:
		dto.RespondSuccess(c, http.StatusCreated, g)
	}
}

// GetGTAPDF godoc
// @Summary      PDF da GTA
// @Tags         sanidade
// @Produce      application/pdf
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        gid path string true "ID da GTA"
// @Router       /lotes/{id}/gta/{gid}/pdf [get]
func (h *SanidadeHandler) GetGTAPDF(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	gid, perr := uuid.Parse(c.Param("gid"))
	if perr != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID da GTA inválido.")
		return
	}
	g, err := h.san.BuscarGTA(c.Request.Context(), lote.ID, gid)
	if errors.Is(err, sanidade.ErrNaoEncontrado) {
		dto.RespondNotFound(c, "GTA não encontrada.")
		return
	}
	if err != nil {
		h.internalError(c, "Erro ao buscar a GTA", err)
		return
	}
	linhagem := ""
	if lote.Linhagem != nil {
		linhagem = *lote.Linhagem
	}
	c.Header("Content-Disposition", `attachment; filename="gta-`+g.ID.String()+`.pdf"`)
	c.Data(http.StatusOK, "application/pdf", sanidade.GTAPDF(*g, lote.Galpao.Nome, linhagem))
}

// ── Biosseguridade ───────────────────────────────────────────────────────

// ItensBiosseguranca godoc
// @Summary      Catalogo de itens da biosseguridade
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Router       /biosseguranca/itens [get]
func (h *SanidadeHandler) ItensBiosseguranca(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, sanidade.ItensBiosseguranca)
}

// ListBiosseguranca godoc
// @Summary      Checklists de biosseguridade da granja
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Router       /granjas/{id}/biosseguranca [get]
func (h *SanidadeHandler) ListBiosseguranca(c *gin.Context) {
	granja, _, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	page, perPage := dto.ParsePagination(c)
	itens, total, err := h.san.ListarBiosseguranca(c.Request.Context(), granja.ID, page, perPage)
	if err != nil {
		h.internalError(c, "Erro ao listar checklists de biosseguridade", err)
		return
	}
	if itens == nil {
		itens = []sanidade.ChecklistBiosseguranca{}
	}
	dto.RespondSuccessWithPagination(c, itens, dto.NewPaginationMeta(page, perPage, total))
}

// CreateBiosseguranca godoc
// @Summary      Registrar checklist de biosseguridade
// @Description  Todos os itens do catalogo devem ser respondidos; o score e conformes/total x 100.
// @Tags         sanidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID da granja"
// @Param        body body dto.BiosseguridadeRequest true "Respostas"
// @Router       /granjas/{id}/biosseguranca [post]
func (h *SanidadeHandler) CreateBiosseguranca(c *gin.Context) {
	granja, _, err := granjaAutorizada(c)
	if err != nil {
		return
	}
	uid, ok := userIDFrom(c)
	if !ok {
		return
	}
	var req dto.BiosseguridadeRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	data, ok := parseData(c, req.Data, "Data")
	if !ok {
		return
	}
	var fotos []uuid.UUID
	for _, r := range req.Itens {
		fotos = append(fotos, r.MidiaIDs...)
	}
	if h.midias != nil && len(fotos) > 0 {
		err := h.midias.Validar(c.Request.Context(), fotos, service.AlvoMidia{GranjaID: &granja.ID}, uid, service.ContextoBiosseguranca)
		if errors.Is(err, service.ErrMidiaReferencia) {
			dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Foto inválida: envie a foto com contexto biossegurança nesta granja.",
				dto.ErrorDetail{Field: "itens.midia_ids", Message: "mídia inválida"})
			return
		}
		if err != nil {
			h.internalError(c, "Erro ao validar as fotos", err)
			return
		}
	}
	chk, err := h.san.RegistrarBiosseguranca(c.Request.Context(), granja.ID, uid, data, req.Itens, req.Observacao)
	var eb *sanidade.ErroBiosseguranca
	switch {
	case errors.As(err, &eb):
		dto.RespondError(c, http.StatusUnprocessableEntity, dto.CodeValidation, eb.Msg, dto.ErrorDetail{Field: "itens", Message: eb.Msg})
	case err != nil:
		h.internalError(c, "Erro ao registrar o checklist de biosseguridade", err)
	default:
		dto.RespondSuccess(c, http.StatusCreated, chk)
	}
}

// ── Vacinas programadas ──────────────────────────────────────────────────

// ListVacinasProgramadas godoc
// @Summary      Calendario de vacinas do lote
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Router       /lotes/{id}/vacinas-programadas [get]
func (h *SanidadeHandler) ListVacinasProgramadas(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	itens, err := h.san.ListarProgramadas(c.Request.Context(), lote.ID)
	if err != nil {
		h.internalError(c, "Erro ao listar vacinas programadas", err)
		return
	}
	if itens == nil {
		itens = []sanidade.VacinaProgramada{}
	}
	dto.RespondSuccess(c, http.StatusOK, itens)
}

// CreateVacinaProgramada godoc
// @Summary      Programar vacina
// @Tags         sanidade
// @Accept       json
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        body body dto.ProgramarVacinaRequest true "Vacina e data"
// @Router       /lotes/{id}/vacinas-programadas [post]
func (h *SanidadeHandler) CreateVacinaProgramada(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	var req dto.ProgramarVacinaRequest
	if !bindAndValidate(c, h.validate, &req) {
		return
	}
	data, ok := parseData(c, req.DataPrevista, "Data prevista")
	if !ok {
		return
	}
	v, err := h.san.ProgramarVacina(c.Request.Context(), lote.ID, req.Vacina, data)
	if err != nil {
		h.internalError(c, "Erro ao programar a vacina", err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, v)
}

// CancelVacinaProgramada godoc
// @Summary      Cancelar vacina programada
// @Tags         sanidade
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Param        vid path string true "ID da vacina programada"
// @Router       /lotes/{id}/vacinas-programadas/{vid}/cancelar [patch]
func (h *SanidadeHandler) CancelVacinaProgramada(c *gin.Context) {
	lote, err := loteAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	vid, perr := uuid.Parse(c.Param("vid"))
	if perr != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "ID inválido.")
		return
	}
	switch err := h.san.CancelarProgramada(c.Request.Context(), lote.ID, vid); {
	case errors.Is(err, sanidade.ErrNaoEncontrado):
		dto.RespondNotFound(c, "Vacina programada não encontrada ou já concluída.")
	case err != nil:
		h.internalError(c, "Erro ao cancelar a vacina programada", err)
	default:
		dto.RespondSuccess(c, http.StatusOK, map[string]string{"message": "Vacina cancelada."})
	}
}
