package handler

import (
	"encoding/json"
	"log/slog"
	"net/http"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// BlockchainHandler expoe a trilha de auditoria do lote (D17). O nome do tipo
// e historico; as rotas continuam em /lotes/:id/rastreabilidade/*.
type BlockchainHandler struct {
	trilha *trilha.Service
	logger *slog.Logger
}

// NewBlockchainHandler cria o handler da trilha de auditoria.
func NewBlockchainHandler(t *trilha.Service, logger *slog.Logger) *BlockchainHandler {
	return &BlockchainHandler{trilha: t, logger: logger}
}

func problemasDTO(ps []trilha.Problema) []dto.TrilhaProblema {
	out := make([]dto.TrilhaProblema, 0, len(ps))
	for _, p := range ps {
		out = append(out, dto.TrilhaProblema{Seq: p.Seq, Evento: p.Evento, Codigo: p.Codigo, Mensagem: p.Mensagem})
	}
	return out
}

func elosDTO(chains []model.RastreabilidadeChain) []dto.TrilhaItemResponse {
	out := make([]dto.TrilhaItemResponse, 0, len(chains))
	for _, ch := range chains {
		out = append(out, dto.TrilhaItemResponse{
			ID: ch.ID, Seq: ch.Seq, Evento: ch.Evento, Dados: ch.Dados,
			HashAtual: ch.HashAtual, HashAnterior: ch.HashAnterior, CreatedAt: ch.CreatedAt,
		})
	}
	return out
}

// montarCadeia le a trilha, verifica de verdade e monta a resposta.
func montarCadeia(c *gin.Context, t *trilha.Service, loteID uuid.UUID) (*dto.TrilhaCadeiaResponse, error) {
	res, chains, err := t.Verificar(c.Request.Context(), loteID)
	if err != nil {
		return nil, err
	}
	return &dto.TrilhaCadeiaResponse{
		LoteID: loteID, Integra: res.Integra, TotalElos: res.TotalElos, Cadeia: elosDTO(chains),
	}, nil
}

// GetRastreabilidade godoc
// @Summary      Trilha de auditoria completa
// @Tags         trilha
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=dto.TrilhaCadeiaResponse}
// @Router       /lotes/{id}/rastreabilidade/completa [get]
func (h *BlockchainHandler) GetRastreabilidade(c *gin.Context) {
	loteID, err := loteIDAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	resp, err := montarCadeia(c, h.trilha, loteID)
	if err != nil {
		h.logger.Error("Erro ao buscar a trilha de auditoria", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao buscar a trilha de auditoria.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// Verificar godoc
// @Summary      Verificar a integridade da trilha
// @Description  Recalcula o SHA-256 de cada elo e confere o encadeamento, a sequencia e os dados.
// @Tags         trilha
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=dto.TrilhaVerificacaoResponse}
// @Router       /lotes/{id}/rastreabilidade/verificar [get]
func (h *BlockchainHandler) Verificar(c *gin.Context) {
	loteID, err := loteIDAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	res, _, err := h.trilha.Verificar(c.Request.Context(), loteID)
	if err != nil {
		h.logger.Error("Erro ao verificar a trilha", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao verificar a integridade.")
		return
	}
	dto.RespondSuccess(c, http.StatusOK, dto.TrilhaVerificacaoResponse{
		LoteID: loteID, Integra: res.Integra, TotalElos: res.TotalElos, HashFinal: res.HashFinal,
		VerificadoEm: res.VerificadoEm, Problemas: problemasDTO(res.Problemas),
	})
}

// Certificado godoc
// @Summary      Certificado da trilha de auditoria
// @Description  Integridade verificada agora, com o que a trilha garante e o que nao garante.
// @Tags         trilha
// @Produce      json
// @Security     BearerAuth
// @Param        id path string true "ID do lote"
// @Success      200 {object} dto.SuccessResponse{data=dto.TrilhaCertificadoResponse}
// @Router       /lotes/{id}/rastreabilidade/certificado [get]
func (h *BlockchainHandler) Certificado(c *gin.Context) {
	loteID, err := loteIDAutorizado(c, uuid.Nil)
	if err != nil {
		return
	}
	res, chains, err := h.trilha.Verificar(c.Request.Context(), loteID)
	if err != nil {
		h.logger.Error("Erro ao gerar o certificado", slog.Any("error", err))
		dto.RespondInternalError(c, "Erro ao gerar certificado.")
		return
	}
	if len(chains) == 0 {
		dto.RespondNotFound(c, "Nenhum evento registrado na trilha deste lote.")
		return
	}
	resumo := map[string]int{}
	for _, ch := range chains {
		resumo[ch.Evento]++
	}
	qr, _ := json.Marshal(map[string]interface{}{
		"lote_id": loteID, "total": len(chains), "hash_final": res.HashFinal,
		"integra": res.Integra, "verificado_em": res.VerificadoEm,
	})
	dto.RespondSuccess(c, http.StatusOK, dto.TrilhaCertificadoResponse{
		LoteID: loteID, Tipo: "trilha_de_auditoria", Integra: res.Integra, VerificadoEm: res.VerificadoEm,
		TotalEventos: len(chains), PrimeiroEvento: chains[0].CreatedAt, UltimoEvento: chains[len(chains)-1].CreatedAt,
		HashRaiz: res.HashRaiz, HashFinal: res.HashFinal, QRCodeData: string(qr), Resumo: resumo,
		AncoraExterna: false, Problemas: problemasDTO(res.Problemas),
		Garantias: []string{
			"Cada evento do lote tem um SHA-256 encadeado ao do evento anterior.",
			"Alterar, remover ou reordenar um evento é detectado ao verificar a trilha.",
			"A inserção é serializada: não existem dois elos concorrentes para o mesmo ponto da cadeia.",
		},
		Limitacoes: []string{
			"Garante integridade interna do registro. Não é uma âncora externa: não há assinatura de terceiro nem carimbo de tempo independente.",
			"Quem controla o banco de dados por completo poderia reescrever a cadeia inteira de forma consistente.",
			"Este certificado não substitui documentos oficiais, como a GTA emitida pelo órgão sanitário.",
		},
	})
}
