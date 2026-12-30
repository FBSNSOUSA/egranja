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
	p.PATCH("/granjas/:id/agua/faixas", az.GranjaParam(authz.Write, log), a.ConfigFaixasAgua)        // D120
	p.PATCH("/galpoes/:id/agua/hora-leitura", az.GalpaoParam(authz.Write, log), a.ConfigHoraLeitura) // D119

	// I1: ciclo do galpao e vazio sanitario
	p.GET("/galpoes/:id/ciclo", galpaoR, a.CicloGalpao)
	p.POST("/galpoes/:id/ciclo/etapas", galpaoReg, a.RegistrarEtapa)
	p.PATCH("/granjas/:id/vazio-sanitario", az.GranjaParam(authz.Write, log), a.ConfigVazio)

	// L7: modo terminal (administracao de dispositivos e PINs; dono e editor)
	galpaoW := az.GalpaoParam(authz.Write, log)
	dispW := az.ViaGalpao(authz.Write, log, "SELECT galpao_id FROM terminal_dispositivos WHERE id = ?")
	p.POST("/galpoes/:id/terminais", galpaoW, a.CriarDispositivo)
	p.GET("/galpoes/:id/terminais", galpaoW, a.ListarDispositivos)
	p.DELETE("/terminais/:id", dispW, a.RevogarDispositivo)
	p.GET("/granjas/:id/operadores", az.GranjaParam(authz.Write, log), a.ListarOperadores)
	p.PUT("/granjas/:id/operadores/:uid/pin", az.GranjaParam(authz.Write, log), a.DefinirPin)
	p.DELETE("/granjas/:id/operadores/:uid/pin", az.GranjaParam(authz.Write, log), a.RemoverPin)

	// I3: registro por voz (propoe; o usuario confirma e grava pelas rotas normais ou sync)
	p.POST("/lotes/:id/voz/propostas", az.LoteParam(authz.Registro, log), a.Voz)
	// D101: foto de anotacao (le a foto e propoe; grava pelas rotas normais ou sync)
	p.POST("/lotes/:id/foto-anotacao/propostas", az.LoteParam(authz.Registro, log), a.FotoAnotacao)

	// L12: PDF de auditoria sanitaria
	p.GET("/lotes/:id/auditoria-sanitaria.pdf", az.LoteParam(authz.ReadGestao, log), a.AuditoriaLote)
	p.GET("/granjas/:id/auditoria-sanitaria.pdf", az.GranjaParam(authz.ReadGestao, log), a.AuditoriaGranja)

	// Onda C2: espelho da ficha do lote em PDF (D134, D135) e completude por pagina (D136)
	p.GET("/lotes/:id/ficha.pdf", az.LoteParam(authz.ReadGestao, log), a.FichaPDFHTTP)
	p.GET("/lotes/:id/ficha/completude", az.LoteParam(authz.Read, log), a.FichaCompletudeHTTP)

	// L2: simulador de resultado do lote (gestao: o operador nao ve financeiro)
	loteG := az.LoteParam(authz.ReadGestao, log)
	loteW := az.LoteParam(authz.Write, log)
	p.POST("/lotes/:id/simulacao", loteG, a.Simular)
	p.GET("/lotes/:id/simulacoes", loteG, a.ListarSimulacoes)
	p.POST("/lotes/:id/simulacoes", loteW, a.SalvarSimulacao)

	// L3: tarefas da equipe e linha do tempo do lote
	granjaR := az.GranjaParam(authz.Read, log)
	granjaW := az.GranjaParam(authz.Write, log)
	loteR := az.LoteParam(authz.Read, log)
	tarefaGranja := func(act authz.Action) gin.HandlerFunc {
		return az.ViaGranja(act, log, "SELECT granja_id FROM tarefas WHERE id = ? AND deleted_at IS NULL")
	}
	p.GET("/granjas/:id/tarefas", granjaR, a.ListarTarefas)
	p.POST("/granjas/:id/tarefas", granjaW, a.CriarTarefa)
	p.PATCH("/tarefas/:id", tarefaGranja(authz.Write), a.AtualizarTarefa)
	p.DELETE("/tarefas/:id", tarefaGranja(authz.Write), a.ExcluirTarefa)
	p.POST("/tarefas/:id/concluir", tarefaGranja(authz.Registro), a.ConcluirTarefaHTTP)
	p.GET("/lotes/:id/linha-do-tempo", loteR, a.LinhaDoTempo)

	// L1: caixa geral (financeiro: leitura so de gestao, escrita so de quem escreve)
	granjaG := az.GranjaParam(authz.ReadGestao, log)
	caixaW := az.ViaGranja(authz.Write, log, "SELECT granja_id FROM caixa_lancamentos WHERE id = ? AND deleted_at IS NULL")
	p.GET("/granjas/:id/caixa", granjaG, a.ListarCaixa)
	p.POST("/granjas/:id/caixa", granjaW, a.CriarCaixa)
	p.GET("/granjas/:id/caixa/resumo", granjaG, a.ResumoCaixa)
	p.PATCH("/caixa/:id", caixaW, a.AtualizarCaixa)
	p.DELETE("/caixa/:id", caixaW, a.ExcluirCaixa)
	p.POST("/caixa/:id/anexo", caixaW, a.AnexoCaixa)

	// L6: NF-e (XML e chave de acesso)
	notaW := az.ViaGranja(authz.Write, log, "SELECT granja_id FROM documentos_fiscais WHERE id = ? AND deleted_at IS NULL")
	p.POST("/granjas/:id/notas/importar-xml", granjaW, a.ImportarXML)
	p.POST("/granjas/:id/notas/por-chave", granjaW, a.PorChave)
	p.GET("/granjas/:id/notas", granjaG, a.ListarNotas)
	p.POST("/notas/:id/confirmar", notaW, a.ConfirmarNota)

	// I2: romaneio de apanha e entrega (alimenta o fechamento, D22)
	loteReg := az.LoteParam(authz.Registro, log)
	romaneioReg := az.ViaLote(authz.Registro, log, "SELECT lote_id FROM romaneios WHERE id = ? AND deleted_at IS NULL")
	p.GET("/lotes/:id/romaneios", loteR, a.ListarRomaneios)
	p.POST("/lotes/:id/romaneios", loteReg, a.CriarRomaneio)
	p.GET("/lotes/:id/romaneios/resumo", loteR, a.ResumoRomaneiosHTTP)
	p.PATCH("/romaneios/:id", romaneioReg, a.AtualizarRomaneio)

	// Onda A: alojamento integrado (formacao do lote e recebimento dos pintos)
	origemW := az.ViaLote(authz.Write, log, "SELECT lote_id FROM lote_origens WHERE id = ? AND deleted_at IS NULL")
	p.GET("/lotes/:id/formacao", loteR, a.FormacaoHTTP)
	p.POST("/lotes/:id/origens", loteW, a.CriarOrigem)
	p.PATCH("/lote-origens/:id", origemW, a.AtualizarOrigem)
	p.DELETE("/lote-origens/:id", origemW, a.ExcluirOrigem)
	p.PUT("/lotes/:id/recebimento", loteW, a.GravarRecebimentoHTTP)

	// Onda B1: ficha do lote, pagina 2 (retiradas para consumo proprio, perfil de pesagem)
	retiradaReg := az.ViaLote(authz.Registro, log, "SELECT lote_id FROM retiradas_aves WHERE id = ? AND deleted_at IS NULL")
	p.GET("/lotes/:id/retiradas", loteR, a.ListarRetiradas)
	p.POST("/lotes/:id/retiradas", loteReg, a.CriarRetirada)
	p.DELETE("/retiradas-aves/:id", retiradaReg, a.ExcluirRetirada)
	p.PATCH("/lotes/:id/ficha", loteW, a.AtualizarFichaLote)

	// Onda B2: ficha do lote, pagina 3 (produtos quimicos, ambiencia, intervalo)
	quimicoReg := az.ViaLote(authz.Registro, log, "SELECT lote_id FROM produtos_quimicos WHERE id = ? AND deleted_at IS NULL")
	acaoReg := az.ViaLote(authz.Registro, log, "SELECT lote_id FROM acoes_ambiente WHERE id = ? AND deleted_at IS NULL")
	p.GET("/lotes/:id/produtos-quimicos", loteR, a.ListarProdutosQuimicos)
	p.POST("/lotes/:id/produtos-quimicos", loteReg, a.CriarProdutoQuimico)
	p.DELETE("/produtos-quimicos/:id", quimicoReg, a.ExcluirProdutoQuimico)
	p.GET("/lotes/:id/ambiente", loteR, a.AmbienteHTTP)
	p.POST("/lotes/:id/ambiente/acoes", loteReg, a.CriarAcaoAmbiente)
	p.DELETE("/acoes-ambiente/:id", acaoReg, a.ExcluirAcaoAmbiente)
	p.GET("/lotes/:id/intervalo", loteR, a.IntervaloHTTP)

	// Onda C1: assistencia tecnica (visita, orientacoes) e fechamento da ficha
	loteVisita := az.LoteParam(authz.Visita, log)
	visitaV := az.ViaLote(authz.Visita, log, "SELECT lote_id FROM visitas_tecnicas WHERE id = ? AND deleted_at IS NULL")
	orientacaoV := az.ViaLote(authz.Visita, log, "SELECT lote_id FROM orientacoes_tecnicas WHERE id = ? AND deleted_at IS NULL")
	orientacaoR := az.ViaLote(authz.Read, log, "SELECT lote_id FROM orientacoes_tecnicas WHERE id = ? AND deleted_at IS NULL")
	loteC := az.LoteParam(authz.Chat, log)
	p.GET("/visitas/modelos", a.ModelosVisitaHTTP)
	p.GET("/lotes/:id/visitas", loteR, a.ListarVisitas)
	p.POST("/lotes/:id/visitas", loteVisita, a.CriarVisita) // D129
	p.PATCH("/visitas/:id", visitaV, a.AtualizarVisita)
	p.DELETE("/visitas/:id", visitaV, a.ExcluirVisita)
	p.GET("/lotes/:id/orientacoes", loteR, a.ListarOrientacoes)
	p.POST("/lotes/:id/orientacoes", loteVisita, a.CriarOrientacao)
	p.POST("/orientacoes/:id/ciencia", orientacaoR, a.CienciaOrientacao) // D130: dono e editor
	p.DELETE("/orientacoes/:id", orientacaoV, a.ExcluirOrientacao)
	p.GET("/lotes/:id/fechamento/dossie", loteR, a.DossieHTTP)
	p.PATCH("/lotes/:id/fechamento/dossie", loteC, a.AtualizarDossieHTTP)   // D132
	p.POST("/lotes/:id/fechamento/ciencias", loteC, a.RegistrarCienciaHTTP) // D133

	// L4: pragas e roedores
	pontoR := az.ViaGalpao(authz.Read, log, "SELECT galpao_id FROM pontos_controle_pragas WHERE id = ? AND deleted_at IS NULL")
	pontoReg := az.ViaGalpao(authz.Registro, log, "SELECT galpao_id FROM pontos_controle_pragas WHERE id = ? AND deleted_at IS NULL")
	p.GET("/galpoes/:id/pragas/pontos", galpaoR, a.ListarPontos)
	p.POST("/galpoes/:id/pragas/pontos", galpaoReg, a.CriarPonto)
	p.GET("/galpoes/:id/pragas/resumo", galpaoR, a.ResumoPragas)
	p.GET("/pragas/pontos/:id/inspecoes", pontoR, a.HistoricoPonto)
	p.POST("/pragas/pontos/:id/inspecoes", pontoReg, a.CriarInspecao)
}
