package operacional

import (
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"
)

// Modo terminal (L7): tablet fixo no galpao. O dono ou editor cadastra o
// dispositivo (recebe a chave uma unica vez) e define o PIN de cada operador.
// No tablet, o operador escolhe o nome e digita o PIN; o servidor emite um
// token curto (typ=terminal) preso ao galpao, que so vale nas rotas da
// whitelist abaixo e sempre passa pelo internal/authz com o escopo do galpao.

const (
	// TerminalTTL e a validade do token do terminal (curta: o operador digita o PIN de novo).
	TerminalTTL = 2 * time.Hour
	// PinMaxFalhas e o bloqueio do PIN apos falhas seguidas.
	PinMaxFalhas   = 5
	PinBloqueio    = 15 * time.Minute
	HeaderTerminal = "X-Terminal-Key"
)

var pinRe = regexp.MustCompile(`^[0-9]{4,8}$`)

// terminalWhitelist sao as rotas (METODO + padrao do gin) que o token de
// terminal pode chamar: registro diario do galpao, tarefas, sync e apoio.
var terminalWhitelist = map[string]bool{
	"GET /api/v1/terminal/contexto": true,
	"GET /api/v1/lotes/:id":         true,
	// registro diario (escrita e leitura do que ja foi lancado)
	"POST /api/v1/lotes/:id/mortalidades":       true,
	"GET /api/v1/lotes/:id/mortalidades":        true,
	"POST /api/v1/lotes/:id/feed_consumptions":  true,
	"GET /api/v1/lotes/:id/feed_consumptions":   true,
	"POST /api/v1/lotes/:id/feed_receipts":      true,
	"GET /api/v1/lotes/:id/racao/saldo":         true,
	"POST /api/v1/lotes/:id/water_consumptions": true,
	"GET /api/v1/lotes/:id/water_consumptions":  true,
	"POST /api/v1/lotes/:id/ambiencia":          true,
	"POST /api/v1/lotes/:id/pesagens":           true,
	"POST /api/v1/lotes/:id/checklists":         true,
	"PATCH /api/v1/lotes/:id/checklists/:data":  true,
	// agua e pragas do galpao
	"POST /api/v1/galpoes/:id/agua/cloro":      true,
	"GET /api/v1/galpoes/:id/agua/resumo":      true,
	"GET /api/v1/galpoes/:id/pragas/pontos":    true,
	"POST /api/v1/pragas/pontos/:id/inspecoes": true,
	"GET /api/v1/granjas/:id/tarefas":          true,
	"POST /api/v1/tarefas/:id/concluir":        true,
	// sync offline e listas de apoio
	"POST /api/v1/sync/push":         true,
	"GET /api/v1/sync/pull":          true,
	"GET /api/v1/causas-mortalidade": true,
	"GET /api/v1/tipos_racao":        true,
	"POST /api/v1/upload":            true,
}

// TerminalRotaPermitida informa se o token de terminal pode chamar a rota.
func TerminalRotaPermitida(method, fullPath string) bool {
	return terminalWhitelist[method+" "+fullPath]
}

// TerminalGuard e o middleware (depois do AuthMiddleware) que, em sessao de
// terminal, aplica a whitelist, confere se o dispositivo segue ativo e grava o
// escopo de galpao no contexto da requisicao (authz.ComEscopoGalpao).
func TerminalGuard(db *gorm.DB) gin.HandlerFunc {
	return func(c *gin.Context) {
		gv, ok := c.Get(middleware.ContextKeyTerminalGalpao)
		if !ok {
			c.Next()
			return
		}
		galpaoID, _ := gv.(uuid.UUID)
		dv, _ := c.Get(middleware.ContextKeyTerminalDevice)
		deviceID, _ := dv.(uuid.UUID)
		if !TerminalRotaPermitida(c.Request.Method, c.FullPath()) {
			dto.AbortError(c, http.StatusForbidden, "TERMINAL_ROTA_NAO_PERMITIDA", "Esta sessão de terminal não pode usar esta função.")
			return
		}
		var n int64
		if err := db.WithContext(c.Request.Context()).Raw(
			`SELECT count(*) FROM terminal_dispositivos WHERE id = ? AND galpao_id = ? AND revogado_em IS NULL`,
			deviceID, galpaoID).Row().Scan(&n); err != nil || n == 0 {
			dto.AbortError(c, http.StatusUnauthorized, "TERMINAL_REVOGADO", "Dispositivo revogado. Peca ao responsavel um novo cadastro.")
			return
		}
		c.Request = c.Request.WithContext(authz.ComEscopoGalpao(c.Request.Context(), galpaoID))
		c.Next()
	}
}

// RotasTerminal registra as rotas publicas do terminal (chave do dispositivo
// no header X-Terminal-Key, sem JWT) e o contexto (com token de terminal).
func (a *API) RotasTerminal(pub, p *gin.RouterGroup, limit gin.HandlerFunc) {
	pub.GET("/terminal/operadores", limit, a.TerminalOperadores)
	pub.POST("/terminal/login", limit, a.TerminalLogin)
	p.GET("/terminal/contexto", a.TerminalContexto)
}

type dispositivo struct {
	ID        uuid.UUID
	GranjaID  uuid.UUID
	GalpaoID  uuid.UUID
	Nome      string
	GalpaoNom string
	GranjaNom string
}

// dispositivoDaChave resolve o dispositivo pela chave do header (hash SHA-256).
func (a *API) dispositivoDaChave(c *gin.Context) (*dispositivo, bool) {
	chave := strings.TrimSpace(c.GetHeader(HeaderTerminal))
	if chave == "" {
		dto.RespondUnauthorized(c, "Chave do terminal não informada.")
		return nil, false
	}
	var d dispositivo
	res := a.DB.WithContext(c.Request.Context()).Raw(`SELECT t.id, t.granja_id, t.galpao_id, t.nome, p.nome AS galpao_nom, g.nome AS granja_nom
	    FROM terminal_dispositivos t JOIN galpaos p ON p.id = t.galpao_id JOIN granjas g ON g.id = t.granja_id
	   WHERE t.chave_hash = ? AND t.revogado_em IS NULL`, auth.HashToken(chave)).Scan(&d)
	if res.Error != nil {
		a.responderErro(c, res.Error)
		return nil, false
	}
	if res.RowsAffected == 0 {
		dto.RespondUnauthorized(c, "Terminal não reconhecido ou revogado.")
		return nil, false
	}
	return &d, true
}

// TerminalOperadores: GET /terminal/operadores (header X-Terminal-Key)
func (a *API) TerminalOperadores(c *gin.Context) {
	d, ok := a.dispositivoDaChave(c)
	if !ok {
		return
	}
	var ops []struct {
		UsuarioID uuid.UUID `json:"usuario_id"`
		Nome      string    `json:"nome"`
	}
	if err := a.DB.Raw(`SELECT u.id AS usuario_id, u.nome FROM terminal_pins tp JOIN usuarios u ON u.id = tp.usuario_id AND u.ativo
	   WHERE tp.granja_id = ? ORDER BY u.nome`, d.GranjaID).Scan(&ops).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{
		"terminal":   gin.H{"id": d.ID, "nome": d.Nome, "galpao_id": d.GalpaoID, "galpao_nome": d.GalpaoNom, "granja_nome": d.GranjaNom},
		"operadores": ops})
}

// LoginTerminalInput e o corpo de POST /terminal/login.
type LoginTerminalInput struct {
	UsuarioID uuid.UUID `json:"usuario_id" validate:"required"`
	PIN       string    `json:"pin" validate:"required"`
}

// TerminalLogin: POST /terminal/login (header X-Terminal-Key)
func (a *API) TerminalLogin(c *gin.Context) {
	d, ok := a.dispositivoDaChave(c)
	if !ok {
		return
	}
	var in LoginTerminalInput
	if !bind(c, &in) {
		return
	}
	invalida := func() { dto.RespondUnauthorized(c, "Operador ou PIN inválido.") }
	var row struct {
		PinHash      string
		Falhas       int
		BloqueadoAte *time.Time
	}
	res := a.DB.Raw(`SELECT pin_hash, falhas, bloqueado_ate FROM terminal_pins WHERE granja_id = ? AND usuario_id = ?`, d.GranjaID, in.UsuarioID).Scan(&row)
	if res.Error != nil {
		a.responderErro(c, res.Error)
		return
	}
	if res.RowsAffected == 0 {
		invalida()
		return
	}
	agora := a.Now()
	if row.BloqueadoAte != nil && row.BloqueadoAte.After(agora) {
		dto.RespondErrorDetails(c, http.StatusTooManyRequests, "PIN_BLOQUEADO",
			"PIN bloqueado por tentativas erradas. Tente de novo mais tarde.",
			map[string]interface{}{"bloqueado_ate": row.BloqueadoAte.UTC()})
		return
	}
	if bcrypt.CompareHashAndPassword([]byte(row.PinHash), []byte(in.PIN)) != nil {
		falhas := row.Falhas + 1
		var bloqueio *time.Time
		if falhas >= PinMaxFalhas {
			t := agora.Add(PinBloqueio)
			bloqueio, falhas = &t, 0
		}
		a.DB.Exec(`UPDATE terminal_pins SET falhas = ?, bloqueado_ate = ?, updated_at = now() WHERE granja_id = ? AND usuario_id = ?`,
			falhas, bloqueio, d.GranjaID, in.UsuarioID)
		invalida()
		return
	}
	// O papel e conferido a cada login: quem perdeu o acesso a granja nao entra.
	dec, err := a.Az.DecisionForGranja(c.Request.Context(), in.UsuarioID, d.GranjaID)
	var u struct {
		Nome  string
		Tipo  string
		Ativo bool
	}
	a.DB.Raw(`SELECT nome, tipo, ativo FROM usuarios WHERE id = ?`, in.UsuarioID).Scan(&u)
	if err != nil || !u.Ativo || !dec.Can(authz.Registro) {
		invalida()
		return
	}
	a.DB.Exec(`UPDATE terminal_pins SET falhas = 0, bloqueado_ate = NULL WHERE granja_id = ? AND usuario_id = ?`, d.GranjaID, in.UsuarioID)
	a.DB.Exec(`UPDATE terminal_dispositivos SET ultimo_uso = now() WHERE id = ?`, d.ID)
	tok, err := a.Tokens.IssueTerminal(in.UsuarioID, u.Tipo, d.GalpaoID, d.ID, TerminalTTL)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{
		"access_token": tok, "token_type": "Bearer", "expires_in": int(TerminalTTL.Seconds()),
		"galpao_id": d.GalpaoID, "granja_id": d.GranjaID,
		"usuario": gin.H{"id": in.UsuarioID, "nome": u.Nome},
	})
}

// TerminalContexto: GET /terminal/contexto (token de terminal): galpao, lote ativo e operador.
func (a *API) TerminalContexto(c *gin.Context) {
	gv, ok := c.Get(middleware.ContextKeyTerminalGalpao)
	if !ok {
		dto.RespondError(c, http.StatusForbidden, dto.CodeForbidden, "Disponível só em sessão de terminal.")
		return
	}
	galpaoID := gv.(uuid.UUID)
	uid := usuario(c)
	var info struct {
		GalpaoNome string
		GranjaID   uuid.UUID
		Operador   string
	}
	a.DB.Raw(`SELECT p.nome AS galpao_nome, p.granja_id, (SELECT nome FROM usuarios WHERE id = ?) AS operador FROM galpaos p WHERE p.id = ?`, uid, galpaoID).Scan(&info)
	var lote struct {
		ID             uuid.UUID
		DataAlojamento time.Time
		Quantidade     int
	}
	res := a.DB.Raw(`SELECT id, data_alojamento, quantidade FROM lotes WHERE galpao_id = ? AND status = 'ativo' AND deleted_at IS NULL
	   ORDER BY data_alojamento DESC LIMIT 1`, galpaoID).Scan(&lote)
	out := gin.H{"galpao_id": galpaoID, "galpao_nome": info.GalpaoNome, "granja_id": info.GranjaID,
		"operador": gin.H{"id": uid, "nome": info.Operador}, "lote_ativo": nil}
	if res.RowsAffected > 0 {
		out["lote_ativo"] = gin.H{"id": lote.ID, "data_alojamento": lote.DataAlojamento.Format(layoutData),
			"quantidade": lote.Quantidade, "idade_dias": int(diaUTC(a.Now()).Sub(diaUTC(lote.DataAlojamento)).Hours() / 24)}
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// ── Administracao (dono e editor) ───────────────────────────────────────

// CriarDispositivo: POST /galpoes/:id/terminais {nome}. A chave aparece so aqui.
func (a *API) CriarDispositivo(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok || g.GranjaID == nil {
		authz.Missing(c)
		return
	}
	var in struct {
		Nome string `json:"nome" validate:"required,max=80"`
	}
	if !bind(c, &in) {
		return
	}
	raw, hash, err := auth.NewOpaqueToken()
	if err != nil {
		a.responderErro(c, err)
		return
	}
	id := uuid.New()
	uid := usuario(c)
	if err := a.DB.Exec(`INSERT INTO terminal_dispositivos (id, granja_id, galpao_id, nome, chave_hash, criado_por) VALUES (?, ?, ?, ?, ?, ?)`,
		id, *g.GranjaID, g.ID, in.Nome, hash, uid).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, gin.H{"id": id, "nome": in.Nome, "galpao_id": g.ID, "chave": raw,
		"aviso": "Guarde a chave agora: ela não será mostrada de novo."})
}

// ListarDispositivos: GET /galpoes/:id/terminais
func (a *API) ListarDispositivos(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var out []struct {
		ID         uuid.UUID  `json:"id"`
		Nome       string     `json:"nome"`
		UltimoUso  *time.Time `json:"ultimo_uso"`
		RevogadoEm *time.Time `json:"revogado_em"`
		CreatedAt  time.Time  `json:"created_at"`
	}
	if err := a.DB.Raw(`SELECT id, nome, ultimo_uso, revogado_em, created_at FROM terminal_dispositivos WHERE galpao_id = ? ORDER BY created_at DESC`, g.ID).Scan(&out).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// RevogarDispositivo: DELETE /terminais/:id
func (a *API) RevogarDispositivo(c *gin.Context) {
	if _, ok := authz.GalpaoFrom(c); !ok {
		authz.Missing(c)
		return
	}
	if err := a.DB.Exec(`UPDATE terminal_dispositivos SET revogado_em = now() WHERE id = ? AND revogado_em IS NULL`, c.Param("id")).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// ListarOperadores: GET /granjas/:id/operadores (quem pode ter PIN e se ja tem)
func (a *API) ListarOperadores(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var out []struct {
		UsuarioID uuid.UUID `json:"usuario_id"`
		Nome      string    `json:"nome"`
		Permissao string    `json:"permissao"`
		TemPin    bool      `json:"tem_pin"`
	}
	if err := a.DB.Raw(`SELECT u.id AS usuario_id, u.nome, gc.permissao,
	        EXISTS (SELECT 1 FROM terminal_pins tp WHERE tp.granja_id = gc.granja_id AND tp.usuario_id = u.id) AS tem_pin
	   FROM granja_colaboradores gc JOIN usuarios u ON u.id = gc.usuario_id AND u.ativo
	  WHERE gc.granja_id = ? AND gc.permissao IN ('operador', 'editor') ORDER BY u.nome`, g.ID).Scan(&out).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, out)
}

// DefinirPin: PUT /granjas/:id/operadores/:uid/pin {pin} (4 a 8 digitos)
func (a *API) DefinirPin(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in struct {
		PIN string `json:"pin" validate:"required"`
	}
	if !bind(c, &in) {
		return
	}
	if !pinRe.MatchString(in.PIN) {
		a.responderErro(c, invalido("O PIN deve ter de 4 a 8 digitos."))
		return
	}
	alvo, err := uuid.Parse(c.Param("uid"))
	if err != nil {
		a.responderErro(c, invalido("Operador invalido."))
		return
	}
	dec, err := a.Az.DecisionForGranja(c.Request.Context(), alvo, g.ID)
	if err != nil || !dec.Can(authz.Registro) {
		a.responderErro(c, negocio(http.StatusUnprocessableEntity, "USUARIO_SEM_PAPEL", "So editor ou operador da granja pode ter PIN."))
		return
	}
	if caller, ok := authz.DecisionFrom(c); dec.Owner && ok && !caller.Owner {
		a.responderErro(c, negocio(http.StatusForbidden, dto.CodeForbidden, "So o proprietario define o proprio PIN."))
		return
	}
	hash, err := bcrypt.GenerateFromPassword([]byte(in.PIN), bcrypt.DefaultCost)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	if err := a.DB.Exec(`INSERT INTO terminal_pins (granja_id, usuario_id, pin_hash) VALUES (?, ?, ?)
	   ON CONFLICT (granja_id, usuario_id) DO UPDATE SET pin_hash = EXCLUDED.pin_hash, falhas = 0, bloqueado_ate = NULL, updated_at = now()`,
		g.ID, alvo, string(hash)).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// RemoverPin: DELETE /granjas/:id/operadores/:uid/pin
func (a *API) RemoverPin(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	if err := a.DB.Exec(`DELETE FROM terminal_pins WHERE granja_id = ? AND usuario_id = ?`, g.ID, c.Param("uid")).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}
