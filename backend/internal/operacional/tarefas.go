package operacional

import (
	"context"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Status da tarefa.
const (
	TarefaPendente      = "pendente"
	TarefaConcluida     = "concluida"
	TarefaCancelada     = "cancelada"
	AlertaTarefaCritica = "tarefa_critica_vencida"
)

// ParseRecorrencia valida a RRULE simples: FREQ=DAILY|WEEKLY|MONTHLY[;INTERVAL=n].
func ParseRecorrencia(r string) (freq string, intervalo int, err error) {
	intervalo = 1
	for _, parte := range strings.Split(strings.ToUpper(strings.TrimSpace(r)), ";") {
		k, v, ok := strings.Cut(parte, "=")
		if !ok {
			return "", 0, invalido("Recorrencia invalida: use FREQ=DAILY, WEEKLY ou MONTHLY e, opcionalmente, INTERVAL=n.")
		}
		switch k {
		case "FREQ":
			if v != "DAILY" && v != "WEEKLY" && v != "MONTHLY" {
				return "", 0, invalido("Recorrencia invalida: FREQ deve ser DAILY, WEEKLY ou MONTHLY.")
			}
			freq = v
		case "INTERVAL":
			n, e := strconv.Atoi(v)
			if e != nil || n < 1 || n > 365 {
				return "", 0, invalido("Recorrencia invalida: INTERVAL deve estar entre 1 e 365.")
			}
			intervalo = n
		default:
			return "", 0, invalido("Recorrencia invalida: so FREQ e INTERVAL sao aceitos.")
		}
	}
	if freq == "" {
		return "", 0, invalido("Recorrencia invalida: falta FREQ.")
	}
	return freq, intervalo, nil
}

// ProximaOcorrencia devolve a primeira ocorrencia da regra depois de `depois`,
// a partir do prazo atual.
func ProximaOcorrencia(rrule string, prazo, depois time.Time) (time.Time, error) {
	freq, n, err := ParseRecorrencia(rrule)
	if err != nil {
		return time.Time{}, err
	}
	p := prazo
	for i := 0; i < 10000 && !p.After(depois); i++ {
		switch freq {
		case "DAILY":
			p = p.AddDate(0, 0, n)
		case "WEEKLY":
			p = p.AddDate(0, 0, 7*n)
		default:
			p = p.AddDate(0, n, 0)
		}
	}
	return p, nil
}

// Tarefa da equipe (L3).
type Tarefa struct {
	ID                 uuid.UUID      `gorm:"primaryKey" json:"id"`
	GranjaID           uuid.UUID      `json:"granja_id"`
	GalpaoID           *uuid.UUID     `json:"galpao_id,omitempty"`
	LoteID             *uuid.UUID     `json:"lote_id,omitempty"`
	Titulo             string         `json:"titulo"`
	Descricao          *string        `json:"descricao,omitempty"`
	ResponsavelID      *uuid.UUID     `json:"responsavel_id,omitempty"`
	Prazo              *time.Time     `json:"prazo,omitempty"`
	Recorrencia        *string        `json:"recorrencia,omitempty"`
	Critica            bool           `json:"critica"`
	Status             string         `json:"status"`
	ConcluidaEm        *time.Time     `json:"concluida_em,omitempty"`
	ConcluidaPor       *uuid.UUID     `json:"concluida_por,omitempty"`
	EvidenciaMidiaID   *uuid.UUID     `gorm:"column:evidencia_midia_id" json:"evidencia_midia_id,omitempty"`
	AtrasoNotificadoEm *time.Time     `json:"-"`
	CriadaPor          *uuid.UUID     `json:"criada_por,omitempty"`
	Atrasada           bool           `gorm:"-" json:"atrasada"`
	CreatedAt          time.Time      `json:"created_at"`
	UpdatedAt          time.Time      `json:"updated_at"`
	DeletedAt          gorm.DeletedAt `json:"-"`
	OpID               *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (Tarefa) TableName() string { return "tarefas" }

// EstaAtrasada: pendente e com prazo vencido.
func EstaAtrasada(status string, prazo *time.Time, agora time.Time) bool {
	return status == TarefaPendente && prazo != nil && prazo.Before(agora)
}

// TarefaInput e o corpo de POST /granjas/:id/tarefas (e o payload do sync).
type TarefaInput struct {
	ID               *uuid.UUID `json:"id"`
	GalpaoID         *uuid.UUID `json:"galpao_id"`
	LoteID           *uuid.UUID `json:"lote_id"`
	Titulo           string     `json:"titulo" validate:"required,max=160"`
	Descricao        *string    `json:"descricao" validate:"omitempty,max=4000"`
	ResponsavelID    *uuid.UUID `json:"responsavel_id"`
	Prazo            *time.Time `json:"prazo"`
	Recorrencia      *string    `json:"recorrencia" validate:"omitempty,max=60"`
	Critica          bool       `json:"critica"`
	Status           string     `json:"status" validate:"omitempty,oneof=pendente concluida cancelada"`
	EvidenciaMidiaID *uuid.UUID `json:"evidencia_midia_id"`
}

// validarVinculos confere que galpao, lote e responsavel pertencem a granja.
func validarVinculosTarefa(tx *gorm.DB, granjaID uuid.UUID, in TarefaInput) error {
	if in.GalpaoID != nil {
		var n int64
		if err := tx.Table("galpaos").Where("id = ? AND granja_id = ?", *in.GalpaoID, granjaID).Count(&n).Error; err != nil {
			return err
		}
		if n == 0 {
			return invalido("O galpao informado nao pertence a esta granja.")
		}
	}
	if in.LoteID != nil {
		var n int64
		if err := tx.Table("lotes l").Joins("JOIN galpaos g ON g.id = l.galpao_id").
			Where("l.id = ? AND g.granja_id = ?", *in.LoteID, granjaID).Count(&n).Error; err != nil {
			return err
		}
		if n == 0 {
			return invalido("O lote informado nao pertence a esta granja.")
		}
	}
	if in.ResponsavelID != nil {
		var n int64
		err := tx.Raw(`SELECT count(*) FROM (
		        SELECT usuario_id FROM granjas WHERE id = ? AND usuario_id = ?
		        UNION SELECT usuario_id FROM granja_colaboradores WHERE granja_id = ? AND usuario_id = ?
		        UNION SELECT tp.tecnico_id FROM tecnico_produtores tp JOIN granjas g ON g.usuario_id = tp.produtor_id
		              WHERE g.id = ? AND tp.tecnico_id = ?) x`,
			granjaID, *in.ResponsavelID, granjaID, *in.ResponsavelID, granjaID, *in.ResponsavelID).Row().Scan(&n)
		if err != nil {
			return err
		}
		if n == 0 {
			return invalido("O responsavel precisa fazer parte da equipe da granja.")
		}
	}
	if in.Recorrencia != nil && *in.Recorrencia != "" {
		if _, _, err := ParseRecorrencia(*in.Recorrencia); err != nil {
			return err
		}
		if in.Prazo == nil {
			return invalido("Tarefa recorrente precisa de prazo (a primeira ocorrencia).")
		}
	}
	return nil
}

// GravarTarefa cria ou edita a tarefa. completo=false (operador) so permite concluir.
func GravarTarefa(tx *gorm.DB, granjaID uuid.UUID, userID *uuid.UUID, in TarefaInput, id uuid.UUID, opID *uuid.UUID, exists, podeEditar bool, agora time.Time) (*Tarefa, error) {
	if exists {
		var atual Tarefa
		if err := tx.First(&atual, "id = ?", id).Error; err != nil {
			return nil, err
		}
		if !podeEditar {
			if in.Status != TarefaConcluida {
				return nil, negocio(http.StatusForbidden, dto.CodeForbidden, "Seu papel so permite concluir tarefas.")
			}
			return ConcluirTarefa(tx, id, userID, nil, in.EvidenciaMidiaID, opID, agora)
		}
		if err := validarVinculosTarefa(tx, granjaID, in); err != nil {
			return nil, err
		}
		rec := in.Recorrencia
		if rec != nil && *rec == "" {
			rec = nil
		}
		if err := tx.Exec(`UPDATE tarefas SET galpao_id = ?, lote_id = ?, titulo = ?, descricao = ?, responsavel_id = ?,
		        prazo = ?, recorrencia = ?, critica = ?, op_id = ? WHERE id = ?`,
			in.GalpaoID, in.LoteID, in.Titulo, in.Descricao, in.ResponsavelID, in.Prazo, rec, in.Critica, opID, id).Error; err != nil {
			return nil, err
		}
		if in.Status == TarefaConcluida && atual.Status == TarefaPendente {
			return ConcluirTarefa(tx, id, userID, nil, in.EvidenciaMidiaID, opID, agora)
		}
		if in.Status == TarefaCancelada || (in.Status == TarefaPendente && atual.Status != TarefaPendente) {
			if err := tx.Exec(`UPDATE tarefas SET status = ? WHERE id = ?`, in.Status, id).Error; err != nil {
				return nil, err
			}
		}
		var out Tarefa
		return &out, tx.First(&out, "id = ?", id).Error
	}
	if !podeEditar {
		return nil, negocio(http.StatusForbidden, dto.CodeForbidden, "Seu papel nao permite criar tarefas.")
	}
	if err := validarVinculosTarefa(tx, granjaID, in); err != nil {
		return nil, err
	}
	rec := in.Recorrencia
	if rec != nil && *rec == "" {
		rec = nil
	}
	t := Tarefa{ID: id, GranjaID: granjaID, GalpaoID: in.GalpaoID, LoteID: in.LoteID, Titulo: in.Titulo,
		Descricao: in.Descricao, ResponsavelID: in.ResponsavelID, Prazo: in.Prazo, Recorrencia: rec,
		Critica: in.Critica, Status: TarefaPendente, CriadaPor: userID, OpID: opID}
	if err := tx.Create(&t).Error; err != nil {
		return nil, err
	}
	if in.Status == TarefaConcluida {
		return ConcluirTarefa(tx, id, userID, nil, in.EvidenciaMidiaID, nil, agora)
	}
	return &t, nil
}

// ConcluirTarefa registra a execucao. Tarefa recorrente avanca o prazo para a
// proxima ocorrencia e segue pendente; as demais ficam concluidas.
func ConcluirTarefa(tx *gorm.DB, id uuid.UUID, userID *uuid.UUID, obs *string, midia *uuid.UUID, opID *uuid.UUID, agora time.Time) (*Tarefa, error) {
	var t Tarefa
	if err := tx.First(&t, "id = ?", id).Error; err != nil {
		return nil, err
	}
	if t.Status != TarefaPendente {
		return nil, negocio(http.StatusConflict, dto.CodeConflict, "A tarefa nao esta pendente.")
	}
	if err := tx.Exec(`INSERT INTO tarefa_execucoes (id, tarefa_id, executada_em, executada_por, observacao, midia_id)
	                   VALUES (?, ?, ?, ?, ?, ?)`, uuid.New(), id, agora, userID, obs, midia).Error; err != nil {
		return nil, err
	}
	if t.Recorrencia != nil && t.Prazo != nil {
		prox, err := ProximaOcorrencia(*t.Recorrencia, *t.Prazo, agora)
		if err != nil {
			return nil, err
		}
		if err := tx.Exec(`UPDATE tarefas SET prazo = ?, atraso_notificado_em = NULL, op_id = COALESCE(?, op_id) WHERE id = ?`, prox, opID, id).Error; err != nil {
			return nil, err
		}
	} else if err := tx.Exec(`UPDATE tarefas SET status = 'concluida', concluida_em = ?, concluida_por = ?,
	        evidencia_midia_id = COALESCE(?, evidencia_midia_id), op_id = COALESCE(?, op_id) WHERE id = ?`,
		agora, userID, midia, opID, id).Error; err != nil {
		return nil, err
	}
	if t.LoteID != nil {
		if err := tx.Exec(`UPDATE alertas SET status = 'resolvido', resolvido_em = now() WHERE lote_id = ? AND tipo = ? AND status = 'ativo'
		                   AND NOT EXISTS (SELECT 1 FROM tarefas x WHERE x.lote_id = alertas.lote_id AND x.id <> ? AND x.critica
		                                   AND x.status = 'pendente' AND x.deleted_at IS NULL AND x.prazo < ?)`,
			*t.LoteID, AlertaTarefaCritica, id, agora).Error; err != nil {
			return nil, err
		}
	}
	var out Tarefa
	if err := tx.First(&out, "id = ?", id).Error; err != nil {
		return nil, err
	}
	return &out, nil
}

// LembretesTarefas notifica tarefas vencidas (uma vez por vencimento) e abre o
// alerta de tarefa critica vencida no lote, visivel ao tecnico (job do scheduler).
func (a *API) LembretesTarefas(ctx context.Context) (int, error) {
	agora := a.Now()
	var vencidas []Tarefa
	if err := a.DB.WithContext(ctx).Where("status = 'pendente' AND prazo < ? AND atraso_notificado_em IS NULL", agora).Find(&vencidas).Error; err != nil {
		return 0, err
	}
	for _, t := range vencidas {
		titulo := "Tarefa atrasada"
		if t.Critica {
			titulo = "Tarefa critica vencida"
			if t.LoteID != nil {
				_ = a.DB.WithContext(ctx).Exec(`INSERT INTO alertas (lote_id, tipo, prioridade, condicao, mensagem)
				    VALUES (?, ?, 'ALTA', 'tarefa critica vencida', ?)
				    ON CONFLICT (lote_id, tipo) WHERE status = 'ativo' DO UPDATE SET ultima_ocorrencia = now()`,
					*t.LoteID, AlertaTarefaCritica, fmt.Sprintf("A tarefa critica %q esta vencida.", t.Titulo)).Error
			}
		}
		if a.Notif != nil {
			a.Notif.NotificarGranja(ctx, t.GranjaID, titulo, fmt.Sprintf("%s (prazo %s).", t.Titulo, t.Prazo.Format("02/01 15:04")), "/granjas/"+t.GranjaID.String()+"/tarefas")
		}
		if err := a.DB.WithContext(ctx).Exec(`UPDATE tarefas SET atraso_notificado_em = now() WHERE id = ?`, t.ID).Error; err != nil {
			return 0, err
		}
	}
	return len(vencidas), nil
}

// ── Handlers ────────────────────────────────────────────────────────────

func (a *API) podeEditarTarefas(c *gin.Context) bool {
	d, ok := authz.DecisionFrom(c)
	return ok && d.Can(authz.Write)
}

// ListarTarefas: GET /granjas/:id/tarefas?escopo=minhas|equipe&status=&galpao_id=&atrasadas=1
func (a *API) ListarTarefas(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	q := a.DB.Model(&Tarefa{}).Where("granja_id = ?", g.ID)
	if c.Query("escopo") == "minhas" {
		q = q.Where("responsavel_id = ?", usuario(c))
	}
	if st := c.Query("status"); st != "" {
		q = q.Where("status = ?", st)
	}
	if gp := c.Query("galpao_id"); gp != "" {
		q = q.Where("galpao_id = ?", gp)
	}
	if esc, preso := authz.EscopoGalpao(c.Request.Context()); preso { // terminal: so o galpao dele
		q = q.Where("(galpao_id IS NULL OR galpao_id = ?)", esc)
	}
	agora := a.Now()
	if c.Query("atrasadas") == "1" {
		q = q.Where("status = 'pendente' AND prazo < ?", agora)
	}
	var total int64
	var itens []Tarefa
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	// Atrasadas primeiro, depois por prazo.
	if err := q.Order(gorm.Expr("(status = 'pendente' AND prazo < ?) DESC, status, prazo NULLS LAST, created_at", agora)).
		Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	for i := range itens {
		itens[i].Atrasada = EstaAtrasada(itens[i].Status, itens[i].Prazo, agora)
	}
	respostaLista(c, itens, page, size, total)
}

// CriarTarefa: POST /granjas/:id/tarefas
func (a *API) CriarTarefa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in TarefaInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var t *Tarefa
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		t, err = GravarTarefa(tx, g.ID, &uid, in, idOuNovo(in.ID), nil, false, true, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, t)
}

// TarefaPatch altera campos da tarefa (so quem escreve).
type TarefaPatch struct {
	Titulo        *string    `json:"titulo" validate:"omitempty,max=160"`
	Descricao     *string    `json:"descricao" validate:"omitempty,max=4000"`
	ResponsavelID *uuid.UUID `json:"responsavel_id"`
	Prazo         *time.Time `json:"prazo"`
	Recorrencia   *string    `json:"recorrencia" validate:"omitempty,max=60"`
	Critica       *bool      `json:"critica"`
	Status        *string    `json:"status" validate:"omitempty,oneof=pendente cancelada"`
}

// AtualizarTarefa: PATCH /tarefas/:id
func (a *API) AtualizarTarefa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var patch TarefaPatch
	if !bind(c, &patch) {
		return
	}
	id, _ := uuid.Parse(c.Param("id"))
	var out Tarefa
	err := a.DB.Transaction(func(tx *gorm.DB) error {
		if err := tx.First(&out, "id = ?", id).Error; err != nil {
			return err
		}
		in := TarefaInput{GalpaoID: out.GalpaoID, LoteID: out.LoteID, Titulo: out.Titulo, Descricao: out.Descricao,
			ResponsavelID: out.ResponsavelID, Prazo: out.Prazo, Recorrencia: out.Recorrencia, Critica: out.Critica, Status: out.Status}
		if patch.Titulo != nil {
			in.Titulo = *patch.Titulo
		}
		if patch.Descricao != nil {
			in.Descricao = patch.Descricao
		}
		if patch.ResponsavelID != nil {
			in.ResponsavelID = patch.ResponsavelID
		}
		if patch.Prazo != nil {
			in.Prazo = patch.Prazo
		}
		if patch.Recorrencia != nil {
			in.Recorrencia = patch.Recorrencia
		}
		if patch.Critica != nil {
			in.Critica = *patch.Critica
		}
		if patch.Status != nil {
			in.Status = *patch.Status
		}
		t, err := GravarTarefa(tx, g.ID, nil, in, id, nil, true, true, a.Now())
		if t != nil {
			out = *t
		}
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	out.Atrasada = EstaAtrasada(out.Status, out.Prazo, a.Now())
	dto.RespondSuccess(c, http.StatusOK, out)
}

// ConcluirInput e o corpo de POST /tarefas/:id/concluir.
type ConcluirInput struct {
	Observacao *string    `json:"observacao" validate:"omitempty,max=2000"`
	MidiaID    *uuid.UUID `json:"midia_id"`
}

// ConcluirTarefaHTTP: POST /tarefas/:id/concluir (operador pode).
func (a *API) ConcluirTarefaHTTP(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in ConcluirInput
	if c.Request.ContentLength != 0 && !bind(c, &in) {
		return
	}
	id, _ := uuid.Parse(c.Param("id"))
	uid := usuario(c)
	var out *Tarefa
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		var t Tarefa
		if err := tx.First(&t, "id = ? AND granja_id = ?", id, g.ID).Error; err != nil {
			return negocio(http.StatusNotFound, dto.CodeNotFound, "Tarefa nao encontrada.")
		}
		if esc, preso := authz.EscopoGalpao(c.Request.Context()); preso && t.GalpaoID != nil && *t.GalpaoID != esc {
			return negocio(http.StatusNotFound, dto.CodeNotFound, "Tarefa nao encontrada.")
		}
		out, err = ConcluirTarefa(tx, id, &uid, in.Observacao, in.MidiaID, nil, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	out.Atrasada = EstaAtrasada(out.Status, out.Prazo, a.Now())
	dto.RespondSuccess(c, http.StatusOK, out)
}

// ExcluirTarefa: DELETE /tarefas/:id (tombstone; so quem escreve)
func (a *API) ExcluirTarefa(c *gin.Context) {
	id, _ := uuid.Parse(c.Param("id"))
	if err := a.DB.Exec(`UPDATE tarefas SET deleted_at = now() WHERE id = ? AND deleted_at IS NULL`, id).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// EventoLote e um item da linha do tempo do lote.
type EventoLote struct {
	LoteID     uuid.UUID `json:"lote_id"`
	OcorridoEm time.Time `json:"ocorrido_em"`
	Tipo       string    `json:"tipo"`
	Titulo     string    `json:"titulo"`
	Detalhe    *string   `json:"detalhe,omitempty"`
	RefID      uuid.UUID `json:"ref_id"`
}

// LinhaDoTempo: GET /lotes/:id/linha-do-tempo?page=&tipo=
func (a *API) LinhaDoTempo(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	q := a.DB.Table("lote_eventos").Where("lote_id = ?", l.ID)
	if t := c.Query("tipo"); t != "" {
		q = q.Where("tipo = ?", t)
	}
	var total int64
	var itens []EventoLote
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if err := q.Order("ocorrido_em DESC, ref_id").Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	respostaLista(c, itens, page, size, total)
}
