package server

import (
	"database/sql"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/operacional"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/gin-gonic/gin"
)

// routes monta o roteador. Regra (D11): toda rota com :id de granja, galpao
// ou lote passa pelo middleware de authz com a acao explicita; o handler so
// le o recurso autorizado do contexto.
func (s *Server) routes(sqlDB *sql.DB, expectedVersion uint) *gin.Engine {
	cfg, log, r := s.cfg, s.logger, s.repos

	// ── Servicos ────────────────────────────────────────────────────────
	guard := auth.NewLoginGuard(cfg.LoginMaxFailures, cfg.LoginLockout)
	authService := service.NewAuthService(r.usuario, r.refresh, s.Tokens, guard, cfg, log)
	adminService := service.NewAdminService(r.usuario, r.refresh, cfg.BcryptCost)
	indicadoresService := service.NewIndicadoresService(r.lote, log)
	blockchainService := trilha.New(s.db, log) // trilha de auditoria (D17)
	consentimentoService := consentimento.New(s.db)
	privacidadeService := privacidade.NewService(s.db, consentimentoService, log).ComMidia(s.Midias)
	sanidadeService := sanidade.New(s.db, blockchainService, notificadorSanidade{s.Notificacoes}, log) // P2-C: central + ntfy + e-mail
	s.sanidade, s.consentimento = sanidadeService, consentimentoService
	// P2-A: carencia do P2-E (D26, falha fechado) e trilha na transacao do fechamento.
	indicadoresService.WithCarencia(sanidadeService).WithTrilha(blockchainService)
	s.retencao = privacidade.NewRetencao(s.db, politicaRetencao(cfg), log).ComMidia(s.Midias)
	s.retencao.Registrar(expurgadorMidias(s.Midias))
	s.retencao.Registrar(expurgadorMidiasIA(s.Midias))
	s.registrarRetencaoSync() // P2-B (integracao.go)
	relatorioService := service.NewRelatorioService(
		r.lote, r.mortalidade, r.pesagem, r.feed, r.water,
		r.custo, r.remuneracao, indicadoresService, log,
	)
	alertaService := service.NewAlertaService(
		r.lote, r.mortalidade, r.pesagem, r.water, r.feed,
		r.checklist, indicadoresService, r.usuario, log,
	)
	pdf := pdfFechamento{lotes: r.lote, relatorios: relatorioService} // P2-A -> P2-D (integracao.go)
	s.buildIA(indicadoresService)                                     // P2-D: registro de provedores de IA (ia.go)
	s.buildWhatsapp(indicadoresService, pdf)                          // P2-D: WhatsApp (whatsapp.go)
	s.buildIACampo()                                                  // P3-B: IA de campo (iacampo.go)
	s.climaProv = novoProvedorClima(cfg, log)
	s.clima = service.NewClimaServiceComProvedor(r.clima, s.climaProv, cfg.ClimaCacheTTL, log)

	az := authz.New(s.db)
	s.buildCobranca(az) // D88: escrita depende da cobranca do dono (contas.go)
	tickets := auth.NewTicketStore(auth.WSTicketTTL)

	// ── Handlers ────────────────────────────────────────────────────────
	authH := handler.NewAuthHandler(authService, log).WithResetMailer(s.resetMailer())
	adminH := handler.NewAdminHandler(adminService, log)
	healthH := handler.NewHealthHandler(sqlDB, expectedVersion, log)
	granjaH := handler.NewGranjaHandler(r.granja, r.lote, r.colaborador, log)
	galpaoH := handler.NewGalpaoHandler(r.galpao, r.granja, r.colaborador, log).WithAuthz(az)
	loteH := handler.NewLoteHandler(r.lote, r.galpao, r.granja, r.colaborador, indicadoresService, blockchainService, log).WithAuthz(az)
	colabH := handler.NewColaboradorHandler(r.colaborador, r.granja, r.usuario, log)
	// P2-A: regras de dominio (DOM-016) injetadas nos handlers de registro.
	pesagemH := handler.NewPesagemHandler(r.pesagem, r.lote, blockchainService, log).WithDominio(indicadoresService)
	mortH := handler.NewMortalidadeHandler(r.mortalidade, r.lote, blockchainService, log).WithDominio(indicadoresService)
	racaoH := handler.NewRacaoHandler(r.feed, r.lote, log).WithDominio(indicadoresService)
	aguaH := handler.NewAguaHandler(r.water, r.lote, log).WithDominio(indicadoresService)
	ambH := handler.NewAmbienciaHandler(r.ambiencia, r.lote, log)
	indH := handler.NewIndicadoresHandler(indicadoresService, r.lote, log)
	checkH := handler.NewChecklistHandler(r.checklist, r.lote, log).WithMidias(s.Midias)
	msgH := handler.NewMensagemHandler(r.mensagem, r.lote, log).WithAuthz(az).WithIntegracoes(s.Midias, s.Hub, s.Notificacoes)
	benchH := handler.NewBenchmarkHandler(log)
	sanH := handler.NewSanidadeHandler(r.vacinacao, r.medicamento, r.visitante, sanidadeService, blockchainService, log).WithMidias(s.Midias)
	fotoH := handler.NewFotoHandler(s.db, s.Midias, log)
	privH := handler.NewPrivacidadeHandler(privacidadeService, consentimentoService, cfg.PrivacyContactEmail, log)
	causasH := handler.NewCausasHandler(s.db, log)
	finH := handler.NewFinanceiroHandler(r.custo, r.remuneracao, r.lote, log)
	relH := handler.NewRelatorioHandler(relatorioService, r.lote, log)
	tecH := handler.NewTecnicoHandler(r.lote, r.usuario, indicadoresService, log)
	syncService := service.NewSyncService(repository.NewSyncRepository(s.db), az, blockchainService, log).WithDominio(indicadoresService)
	syncH := handler.NewSyncHandler(syncService, log)
	uploadH := handler.NewUploadHandler(s.Midias, az, log)
	notifH := handler.NewNotificacaoHandler(s.Notificacoes, s.deps.assinante, cfg.NtfyPublicURL, log)
	iotGwH := handler.NewIoTGatewayHandler(s.IoT, cfg.MQTTTopicPrefix, log)
	tipoRacaoH := handler.NewTipoRacaoHandler(r.tipoRacao, log)
	wsH := handler.NewWSHandler(s.Hub, msgH, az, s.db, tickets, cfg.CORSOrigins, log)
	s.alertas = alertaService
	alertaH := handler.NewAlertaHandler(alertaService, r.lote, r.colaborador, log)
	iotH := handler.NewIoTHandler(r.iot, r.galpao, r.colaborador, log)
	climaH := handler.NewClimaHandler(s.clima, r.galpao, r.colaborador, log)
	bcH := handler.NewBlockchainHandler(blockchainService, log)

	// ── Router e middlewares globais ────────────────────────────────────
	gin.SetMode(cfg.GinMode())
	router := gin.New()
	router.HandleMethodNotAllowed = true
	// D15: sem TRUSTED_PROXIES, X-Forwarded-For e ignorado (ClientIP = conexao).
	if err := router.SetTrustedProxies(cfg.TrustedProxies); err != nil {
		log.Error("TRUSTED_PROXIES invalido; nenhum proxy sera confiavel", "error", err)
		_ = router.SetTrustedProxies(nil)
	}
	router.Use(
		middleware.RequestID(),
		middleware.Recovery(log),
		middleware.RequestLogger(log),
		middleware.SecurityHeaders(),
		middleware.CORSMiddleware(cfg.CORSOrigins),
	)
	router.NoRoute(middleware.NotFound())
	router.NoMethod(middleware.MethodNotAllowed())

	router.GET("/health", healthH.Check)
	router.GET("/ready", healthH.Ready)

	// WebSocket: autenticado por ticket de uso unico (IOT-003), nunca por JWT na URL.
	router.GET("/ws/lotes/:id", wsH.HandleWebSocket)
	router.GET("/ws/usuario", wsH.HandleUsuario)
	router.GET("/ws/galpoes/:id", wsH.HandleGalpao)

	api := router.Group("/api/v1")
	api.Use(s.limiter(cfg.RateLimitGeneral).Middleware(), middleware.BodyLimit(cfg.MaxBodyBytes, map[string]int64{
		"/api/v1/upload": 9 << 20,
		// D101: foto de anotacao (o handler limita a imagem a 5 MB).
		"/api/v1/lotes/:id/foto-anotacao/propostas": 6 << 20,
		// I3: registro por voz (o handler limita o audio a 5 MB).
		"/api/v1/lotes/:id/voz/propostas": 6 << 20,
	}))

	// ── Auth publica (limites proprios, D15) ────────────────────────────
	pub := api.Group("/auth")
	pub.POST("/login", s.limiter(cfg.RateLimitLogin).Middleware(), authH.Login)
	pub.POST("/register", s.limiter(cfg.RateLimitRegister).Middleware(), authH.Register)
	pub.POST("/refresh", s.limiter(cfg.RateLimitRefresh).Middleware(), authH.Refresh)
	forgot := s.limiter(cfg.RateLimitForgot).Middleware()
	pub.POST("/forgot-password", forgot, authH.ForgotPassword)
	pub.POST("/reset-password", forgot, authH.ResetPassword)
	api.GET("/privacidade/aviso", privH.Aviso) // publico: o cadastro precisa ler antes de aceitar (D60)

	// Gateway IoT: autenticado pela API key do gateway, nao por JWT (D45).
	api.POST("/iot/:id/dados", s.limiter(120).Middleware(), iotGwH.ReceberDados)

	p := api.Group("")
	p.Use(middleware.AuthMiddleware(s.Tokens, log))
	p.Use(operacional.TerminalGuard(s.db)) // P3-D L7: token de terminal so nas rotas da whitelist, preso ao galpao

	// Atalhos de autorizacao por acao.
	loteR := az.LoteParam(authz.Read, log)
	loteW := az.LoteParam(authz.Write, log)
	loteC := az.LoteParam(authz.Chat, log)
	loteReg := az.LoteParam(authz.Registro, log) // P3-D: editor, dono e operador
	loteG := az.LoteParam(authz.ReadGestao, log) // P3-D: gestao (sem operador)
	granjaR := az.GranjaParam(authz.Read, log)
	granjaW := az.GranjaParam(authz.Write, log)
	granjaM := az.GranjaParam(authz.Manage, log)
	galpaoR := az.GalpaoParam(authz.Read, log)
	galpaoW := az.GalpaoParam(authz.Write, log)

	// Conta e sessao
	p.POST("/auth/logout", authH.Logout)
	p.GET("/auth/profile", authH.GetProfile)
	p.PATCH("/auth/profile", authH.UpdateProfile)
	p.PUT("/auth/profile/foto", fotoH.FotoPerfil) // midia contexto perfil (000301)
	p.POST("/ws/ticket", wsH.IssueTicket)

	// LGPD (D60, D61): sempre sobre o proprio usuario autenticado
	p.GET("/privacidade/status", privH.Status)
	p.POST("/privacidade/aceite", privH.Aceitar)
	p.GET("/privacidade/consentimentos", privH.ListConsentimentos)
	p.PUT("/privacidade/consentimentos/:tipo", privH.SetConsentimento)
	p.GET("/auth/account/export", privH.Exportar)
	p.DELETE("/auth/account", privH.Excluir)

	// Listas de referencia (sem recurso de dono)
	p.GET("/causas-mortalidade", causasH.List)
	p.GET("/biosseguranca/itens", sanH.ItensBiosseguranca)

	// Administracao (D10)
	adm := p.Group("/admin", middleware.RequireTipo(middleware.TipoAdmin))
	adm.GET("/tecnicos", adminH.ListTecnicos)
	adm.POST("/tecnicos", adminH.CreateTecnico)
	adm.GET("/tecnicos/:id", adminH.GetTecnico)
	adm.PATCH("/tecnicos/:id", adminH.UpdateTecnico)
	adm.DELETE("/tecnicos/:id", adminH.DeleteTecnico)
	adm.GET("/tecnicos/:id/produtores", adminH.ListProdutoresDoTecnico)
	adm.POST("/tecnicos/:id/produtores", adminH.VincularProdutor)
	adm.DELETE("/tecnicos/:id/produtores/:pid", adminH.DesvincularProdutor)
	adm.GET("/produtores", adminH.ListProdutores)

	// Listagens: o escopo vem dos repositorios (proprio + colaborado + vinculado).
	p.GET("/granjas", granjaH.List)
	p.POST("/granjas", escritaPropria(az, log), granjaH.Create)
	p.GET("/galpaos", galpaoH.List)
	p.POST("/galpaos", galpaoH.Create) // authz no corpo (granja_id, Write)
	p.GET("/lotes", loteH.List)
	p.POST("/lotes", loteH.Create) // authz no corpo (galpao_id, Write)
	p.GET("/tipos_racao", tipoRacaoH.List)
	p.GET("/benchmarks/:linhagem", benchH.Get)
	p.GET("/alertas", alertaH.ListAll)
	p.PATCH("/mensagens/:mid/lida", msgH.MarcarLida) // authz pela mensagem -> lote

	// Granja
	p.GET("/granjas/:id", granjaR, granjaH.Get)
	p.PATCH("/granjas/:id", granjaW, granjaH.Update) // D102: inclui telefone e integradora
	p.GET("/granjas/:id/colaboradores", granjaM, colabH.List)
	p.POST("/granjas/:id/colaboradores", granjaM, colabH.Add)
	p.DELETE("/granjas/:id/colaboradores/:uid", granjaM, colabH.Remove)
	p.GET("/granjas/:id/biosseguranca", granjaR, sanH.ListBiosseguranca)
	p.POST("/granjas/:id/biosseguranca", granjaW, sanH.CreateBiosseguranca)
	p.PUT("/granjas/:id/foto", granjaW, fotoH.FotoGranja) // midia contexto granja (000301)
	p.GET("/granjas/:id/visitantes", granjaR, sanH.ListVisitantes)
	p.POST("/granjas/:id/visitantes", granjaW, sanH.CreateVisitante)
	p.PATCH("/granjas/:id/visitantes/:vid/saida", granjaW, sanH.RegistrarSaidaVisitante)

	// Galpao
	p.GET("/galpoes/:id/iot/readings", galpaoR, iotH.ListReadings)
	p.GET("/galpoes/:id/iot/latest", galpaoR, iotH.Latest)
	p.GET("/galpoes/:id/iot/balanca", galpaoR, iotH.Balanca) // pesagem automatica (Granjex)
	p.GET("/galpoes/:id/iot/historico", galpaoR, iotH.Historico)
	p.GET("/galpoes/:id/iot/status", galpaoR, iotGwH.Status)
	p.GET("/galpoes/:id/iot/gateways", galpaoR, iotGwH.ListarGateways)
	p.POST("/galpoes/:id/iot/gateways", galpaoW, iotGwH.CriarGateway)
	p.POST("/galpoes/:id/iot/gateways/:gid/rotacionar", galpaoW, iotGwH.RotacionarChave)
	p.DELETE("/galpoes/:id/iot/gateways/:gid", galpaoW, iotGwH.RevogarGateway)
	p.PATCH("/galpoes/:id/iot/sensores/:tipo", galpaoW, iotGwH.ConfigurarSensor)
	// Rotas da especificacao (§4.18): /iot/{galpao_id}/status e /historico.
	p.GET("/iot/:id/status", galpaoR, iotGwH.Status)
	p.GET("/iot/:id/historico", galpaoR, iotH.Historico)
	p.GET("/galpoes/:id/clima/previsao", galpaoR, climaH.Previsao)
	p.GET("/galpoes/:id/clima/alertas", galpaoR, climaH.Alertas)

	// Lote e filhos
	l := p.Group("/lotes/:id")
	l.GET("", loteR, loteH.Get)
	l.PATCH("/finalizar", loteW, loteH.Finalizar)
	l.GET("/indicadores", loteR, indH.Get)
	l.GET("/pesagens", loteR, pesagemH.List)
	l.POST("/pesagens", loteReg, pesagemH.Create)
	l.GET("/pesagens/:pid", loteR, pesagemH.Get)
	l.GET("/mortalidades", loteR, mortH.List)
	l.POST("/mortalidades", loteReg, mortH.Create)
	l.GET("/feed_receipts", loteR, racaoH.ListReceipts)
	l.POST("/feed_receipts", loteReg, racaoH.CreateReceipt)
	l.GET("/feed_consumptions", loteR, racaoH.ListConsumptions)
	l.POST("/feed_consumptions", loteReg, racaoH.CreateConsumption)
	l.GET("/racao/saldo", loteR, racaoH.Saldo)
	l.GET("/racao/balanco", loteR, relH.BalancoRacao)                       // D112: balanco da ficha
	l.GET("/relatorio/mortalidade-semanal", loteR, relH.MortalidadeSemanal) // D111: grade da ficha
	l.GET("/relatorio/pesagem-programada", loteR, relH.PlanoPesagem)        // D116
	l.GET("/water_consumptions", loteR, aguaH.List)
	l.POST("/water_consumptions", loteReg, aguaH.Create)
	l.GET("/ambiencia", loteR, ambH.List)
	l.POST("/ambiencia", loteReg, ambH.Create)
	l.GET("/checklists", loteR, checkH.List)
	l.POST("/checklists", loteReg, checkH.Create)
	l.PATCH("/checklists/:data", loteReg, checkH.UpdateByData)
	l.GET("/mensagens", loteR, msgH.List)
	l.POST("/mensagens", loteC, msgH.Create)
	l.POST("/visitas", loteC, msgH.CriarVisita)
	l.GET("/alertas", loteR, alertaH.ListByLote)
	l.GET("/alertas/historico", loteR, alertaH.Historico)
	s.whatsappRoutes(router, p, adm, l, loteR, loteW) // P2-D (whatsapp.go)
	s.mapaRoutes(router, p, granjaR)                  // P3-A (mapa.go)
	l.GET("/vacinacoes", loteR, sanH.ListVacinacoes)
	l.POST("/vacinacoes", loteW, sanH.CreateVacinacao)
	l.GET("/medicamentos", loteR, sanH.ListMedicamentos)
	l.POST("/medicamentos", loteReg, sanH.CreateMedicamento) // D121: o operador tambem registra
	l.GET("/gta", loteR, sanH.GetGTA)
	l.POST("/gta", loteW, sanH.RegistrarGTA)
	l.GET("/gta/:gid/pdf", loteR, sanH.GetGTAPDF)
	l.GET("/vacinas-programadas", loteR, sanH.ListVacinasProgramadas)
	l.POST("/vacinas-programadas", loteW, sanH.CreateVacinaProgramada)
	l.PATCH("/vacinas-programadas/:vid/cancelar", loteW, sanH.CancelVacinaProgramada)
	l.GET("/rastreabilidade", loteR, sanH.GetRastreabilidade)
	l.GET("/custos", loteG, finH.ListCustos)
	l.POST("/custos", loteW, finH.CreateCusto)
	l.DELETE("/custos/:cid", loteW, finH.DeleteCusto)
	l.POST("/remuneracao", loteW, finH.CreateRemuneracao)
	l.GET("/financeiro/resumo", loteG, finH.ResumoFinanceiro)
	l.GET("/financeiro/relatorio", loteG, finH.RelatorioFinanceiro)
	l.GET("/relatorio/fechamento", loteG, relH.Fechamento)
	l.GET("/relatorio/comparativo", loteG, relH.Comparativo)
	l.GET("/relatorio/pesagens", loteG, relH.Pesagens)
	l.GET("/relatorio/mortalidade", loteG, relH.Mortalidade)
	l.GET("/relatorio/conversao", loteG, relH.ConversaoAlimentar)
	l.GET("/relatorio/consumo", loteG, relH.Consumo)
	l.GET("/exportar/csv", loteG, relH.ExportCSV)
	s.iaRoutes(l, adm, loteG, loteC)                // P2-D (ia.go)
	s.painelRoutes(p, l, indicadoresService, loteR) // P3-C (p3c.go)
	s.iaCampoRoutes(p, l, az)                       // P3-B (iacampo.go)
	l.GET("/rastreabilidade/completa", loteR, bcH.GetRastreabilidade)
	l.GET("/rastreabilidade/verificar", loteR, bcH.Verificar)
	l.GET("/rastreabilidade/certificado", loteR, bcH.Certificado)

	// Tecnico (lista dos produtores vinculados)
	tec := p.Group("/tecnico", middleware.RequireTipo(middleware.TipoTecnico))
	tec.GET("/lotes", tecH.ListLotes)
	tec.GET("/alertas", tecH.ListAlertas)

	// Sync offline-first (D30/D31): authz por operacao no service (SEC-022), docs/sync.md
	p.POST("/sync/push", syncH.Push)
	p.GET("/sync/pull", syncH.Pull)
	// Midias no storage S3 com authz por lote (INT-001, SEC-016)
	p.POST("/upload", uploadH.Upload)
	p.POST("/midias/presign", uploadH.Presign)
	p.POST("/midias/:id/confirmar", uploadH.Confirmar)
	p.GET("/midias/:id", uploadH.Get)

	// Central de notificacoes e push (D42)
	p.GET("/notificacoes", notifH.Listar)
	p.GET("/notificacoes/nao-lidas", notifH.Contagem)
	p.POST("/notificacoes/lidas", notifH.MarcarTodas)
	p.PATCH("/notificacoes/:nid/lida", notifH.MarcarLida)
	p.GET("/notificacoes/preferencias", notifH.Preferencias)
	p.PUT("/notificacoes/preferencias", notifH.SalvarPreferencias)
	p.POST("/notificacoes/push/assinatura", notifH.AssinarPush)
	p.DELETE("/notificacoes/push/assinatura", notifH.RevogarPush)

	s.p3dRoutes(api, p, az, syncService, indicadoresService) // P3-D: lacunas do benchmark (p3d.go)
	s.contasRoutes(api, p, adm, authH, authService)          // contas, cooperados, organizacoes e cobranca (contas.go)

	return router
}
