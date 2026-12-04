package operacional

import (
	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/gin-gonic/gin"
)

// Rotas registra as rotas do pacote no grupo autenticado /api/v1. Toda rota
// passa por internal/authz com a acao explicita (D11): leitura = Read,
// registro de campo = Registro (inclui o operador), gestao = Write ou
// ReadGestao.
func (a *API) Rotas(p *gin.RouterGroup, log *slog.Logger) {
	az := a.Az
	galpaoR := az.GalpaoParam(authz.Read, log)
	galpaoReg := az.GalpaoParam(authz.Registro, log)

	// L5: agua (cloro e higienizacao)
	p.GET("/galpoes/:id/agua/cloro", galpaoR, a.ListarCloro)
	p.POST("/galpoes/:id/agua/cloro", galpaoReg, a.CriarCloro)
	p.GET("/galpoes/:id/agua/higienizacoes", galpaoR, a.ListarHigienizacoes)
	p.POST("/galpoes/:id/agua/higienizacoes", galpaoReg, a.CriarHigienizacao)
	p.GET("/galpoes/:id/agua/resumo", galpaoR, a.ResumoAgua)

	// L2: simulador de resultado do lote (gestao: o operador nao ve financeiro)
	loteG := az.LoteParam(authz.ReadGestao, log)
	loteW := az.LoteParam(authz.Write, log)
	p.POST("/lotes/:id/simulacao", loteG, a.Simular)
	p.GET("/lotes/:id/simulacoes", loteG, a.ListarSimulacoes)
	p.POST("/lotes/:id/simulacoes", loteW, a.SalvarSimulacao)

	// L4: pragas e roedores
	pontoR := az.ViaGalpao(authz.Read, log, "SELECT galpao_id FROM pontos_controle_pragas WHERE id = ? AND deleted_at IS NULL")
	pontoReg := az.ViaGalpao(authz.Registro, log, "SELECT galpao_id FROM pontos_controle_pragas WHERE id = ? AND deleted_at IS NULL")
	p.GET("/galpoes/:id/pragas/pontos", galpaoR, a.ListarPontos)
	p.POST("/galpoes/:id/pragas/pontos", galpaoReg, a.CriarPonto)
	p.GET("/galpoes/:id/pragas/resumo", galpaoR, a.ResumoPragas)
	p.GET("/pragas/pontos/:id/inspecoes", pontoR, a.HistoricoPonto)
	p.POST("/pragas/pontos/:id/inspecoes", pontoReg, a.CriarInspecao)
}
