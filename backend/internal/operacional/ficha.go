package operacional

import (
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Ficha do lote, pagina 2 (Onda B1): retiradas de aves para consumo proprio
// (D113), dados da ficha no lote (perfil de pesagem, inicio da racao final) e
// os lembretes das pesagens programadas (D117).

// RetiradaAves sao aves vivas retiradas do lote para consumo proprio. Reduzem
// as aves vivas, mas nao sao mortalidade nem perda de viabilidade (D113).
type RetiradaAves struct {
	ID            uuid.UUID      `gorm:"primaryKey" json:"id"`
	LoteID        uuid.UUID      `json:"lote_id"`
	Data          time.Time      `gorm:"type:date" json:"data"`
	Quantidade    int            `json:"quantidade"`
	Motivo        string         `json:"motivo"`
	Observacao    *string        `json:"observacao,omitempty"`
	ResponsavelID *uuid.UUID     `json:"responsavel_id,omitempty"`
	CreatedAt     time.Time      `json:"created_at"`
	UpdatedAt     time.Time      `json:"updated_at"`
	DeletedAt     gorm.DeletedAt `json:"-"`
	OpID          *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (RetiradaAves) TableName() string { return "retiradas_aves" }

// RetiradaInput e o corpo de POST /lotes/:id/retiradas e o payload do sync.
type RetiradaInput struct {
	ID         *uuid.UUID `json:"id"`
	Data       string     `json:"data" validate:"required"`
	Quantidade int        `json:"quantidade" validate:"required,gt=0"`
	Motivo     string     `json:"motivo" validate:"omitempty,oneof=consumo_proprio outro"`
	Observacao *string    `json:"observacao" validate:"omitempty,max=2000"`
}

// SyncRetiradaAves e a entidade do sync (filha de lote, acao Registro).
const SyncRetiradaAves = "retirada_aves"

// dominioParaNegocio converte a recusa do dominio (P2-A) na recusa do modulo.
func dominioParaNegocio(err error) error {
	var ed *service.ErroDominio
	if errors.As(err, &ed) {
		return &erroNegocio{Status: ed.Status, Code: ed.Code, Message: ed.Message, Details: ed.Details}
	}
	return err
}

// gravarRetirada grava (ou edita) a retirada. A validacao de data e de aves
// vivas e feita antes pelo chamador (REST: IndicadoresService; sync: ApplyCtx).
func gravarRetirada(tx *gorm.DB, loteID uuid.UUID, userID *uuid.UUID, in RetiradaInput, data time.Time, id uuid.UUID, opID *uuid.UUID, exists bool) (*RetiradaAves, error) {
	motivo := in.Motivo
	if motivo == "" {
		motivo = "consumo_proprio"
	}
	obs := limpar(in.Observacao)
	r := RetiradaAves{ID: id, LoteID: loteID, Data: data, Quantidade: in.Quantidade, Motivo: motivo,
		Observacao: obs, ResponsavelID: userID, OpID: opID}
	var err error
	if exists {
		err = tx.Exec(`UPDATE retiradas_aves SET data = ?, quantidade = ?, motivo = ?, observacao = ?, op_id = ? WHERE id = ?`,
			data, in.Quantidade, motivo, obs, opID, id).Error
	} else {
		err = tx.Create(&r).Error
	}
	return &r, err
}

// ListarRetiradas: GET /lotes/:id/retiradas
func (a *API) ListarRetiradas(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var itens []RetiradaAves
	if err := a.DB.Where("lote_id = ?", l.ID).Order("data DESC, created_at DESC").Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	total := 0
	for _, r := range itens {
		total += r.Quantidade
	}
	if itens == nil {
		itens = []RetiradaAves{}
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"itens": itens, "total": total})
}

// CriarRetirada: POST /lotes/:id/retiradas
func (a *API) CriarRetirada(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in RetiradaInput
	if !bind(c, &in) {
		return
	}
	data, err := parseData("data", in.Data)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	uid := usuario(c)
	id := idOuNovo(in.ID)
	var r *RetiradaAves
	err = a.DB.Transaction(func(tx *gorm.DB) error {
		if err := tx.Exec(`SELECT 1 FROM lotes WHERE id = ? FOR UPDATE`, l.ID).Error; err != nil {
			return err
		}
		if a.Indicadores != nil {
			if err := a.Indicadores.ValidarRetiradaEm(tx, l, data, in.Quantidade, id); err != nil {
				return dominioParaNegocio(err)
			}
		}
		var err error
		r, err = gravarRetirada(tx, l.ID, &uid, in, data, id, nil, false)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, r)
}

// ExcluirRetirada: DELETE /retiradas-aves/:id (exclusao logica, como o sync).
func (a *API) ExcluirRetirada(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	if !l.IsAtivo() {
		a.responderErro(c, negocio(http.StatusConflict, "LOTE_FINALIZADO", "Lote finalizado: os registros são somente leitura."))
		return
	}
	res := a.DB.Exec(`UPDATE retiradas_aves SET deleted_at = now() WHERE id = ? AND lote_id = ? AND deleted_at IS NULL`, c.Param("id"), l.ID)
	if res.Error != nil {
		a.responderErro(c, res.Error)
		return
	}
	if res.RowsAffected == 0 {
		a.responderErro(c, negocio(http.StatusNotFound, dto.CodeNotFound, "Retirada não encontrada."))
		return
	}
	c.Status(http.StatusNoContent)
}

// ── Dados da ficha no lote ─────────────────────────────────────────────

// FichaLoteInput e o corpo de PATCH /lotes/:id/ficha. Campo ausente mantem o
// valor; string vazia limpa (volta ao derivado).
type FichaLoteInput struct {
	PerfilPesagem        *string `json:"perfil_pesagem" validate:"omitempty,oneof=leve pesado"`
	DataInicioRacaoFinal *string `json:"data_inicio_racao_final"`
	LimparPerfil         bool    `json:"limpar_perfil"`
	// ObservacoesParceiro (D125): texto livre da ficha; vazio limpa.
	ObservacoesParceiro *string `json:"observacoes_parceiro" validate:"omitempty,max=4000"`
}

// AtualizarFichaLote: PATCH /lotes/:id/ficha (acao Write).
func (a *API) AtualizarFichaLote(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in FichaLoteInput
	if !bind(c, &in) {
		return
	}
	err := a.DB.Transaction(func(tx *gorm.DB) error {
		if err := exigirLoteAtivo(tx, l.ID); err != nil {
			return err
		}
		sets := map[string]interface{}{}
		if in.PerfilPesagem != nil {
			sets["perfil_pesagem"] = *in.PerfilPesagem
		} else if in.LimparPerfil {
			sets["perfil_pesagem"] = nil
		}
		if in.DataInicioRacaoFinal != nil {
			s := strings.TrimSpace(*in.DataInicioRacaoFinal)
			if s == "" {
				sets["data_inicio_racao_final"] = nil
			} else {
				d, err := parseData("data_inicio_racao_final", s)
				if err != nil {
					return err
				}
				if d.Before(diaUTC(l.DataAlojamento)) {
					return invalido("O início da ração final não pode ser antes do alojamento.")
				}
				sets["data_inicio_racao_final"] = d
			}
		}
		if in.ObservacoesParceiro != nil {
			sets["observacoes_parceiro"] = limpar(in.ObservacoesParceiro)
		}
		if len(sets) == 0 {
			return nil
		}
		if err := tx.Model(&model.Lote{}).Where("id = ?", l.ID).Updates(sets).Error; err != nil {
			return err
		}
		if in.ObservacoesParceiro != nil && len(sets) == 1 {
			return nil // so o texto mudou: os lembretes de pesagem nao mudam
		}
		return GerarLembretesPesagem(tx, l.ID)
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	var atual model.Lote
	if err := a.DB.First(&atual, "id = ?", l.ID).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	perfil, fonte := service.PerfilPesagemLote(&atual)
	dto.RespondSuccess(c, http.StatusOK, gin.H{
		"perfil_pesagem": perfil, "perfil_fonte": fonte, "data_inicio_racao_final": atual.DataInicioRacaoFinal,
		"observacoes_parceiro": atual.ObservacoesParceiro,
	})
}

// ── Lembretes das pesagens programadas (D117) ──────────────────────────

// prefixoLembretePesagem identifica as tarefas geradas pelo plano de pesagem.
const prefixoLembretePesagem = "Pesagem programada: "

func tituloLembretePesagem(idade int) string {
	return fmt.Sprintf("%s%d dias", prefixoLembretePesagem, idade)
}

// GerarLembretesPesagem cria (ou ajusta) uma tarefa por idade programada do
// perfil do lote, com prazo no fim do dia programado no fuso da granja. E
// idempotente: as pendentes fora do plano atual saem, as que faltam entram e
// o prazo acompanha o alojamento. Concluidas ficam como estao. Lote
// finalizado nao recebe lembretes.
func GerarLembretesPesagem(tx *gorm.DB, loteID uuid.UUID) error {
	var l model.Lote
	if err := tx.First(&l, "id = ?", loteID).Error; err != nil {
		return err
	}
	if !l.IsAtivo() {
		return nil
	}
	var ctx struct {
		GranjaID uuid.UUID
		Timezone string
	}
	if err := tx.Raw(`SELECT ga.granja_id, gr.timezone FROM galpaos ga JOIN granjas gr ON gr.id = ga.granja_id WHERE ga.id = ?`,
		l.GalpaoID).Scan(&ctx).Error; err != nil {
		return err
	}
	loc := model.LocationOrDefault(ctx.Timezone)
	perfil, _ := service.PerfilPesagemLote(&l)
	plano := service.PlanosPesagem[perfil]
	desejado := map[string]time.Time{}
	for _, idade := range plano {
		d := l.DataAlojamento.AddDate(0, 0, idade)
		desejado[tituloLembretePesagem(idade)] = time.Date(d.Year(), d.Month(), d.Day(), 23, 59, 0, 0, loc)
	}
	var atuais []Tarefa
	if err := tx.Where("lote_id = ? AND titulo LIKE ?", loteID, prefixoLembretePesagem+"%").Find(&atuais).Error; err != nil {
		return err
	}
	existe := map[string]bool{}
	for _, t := range atuais {
		existe[t.Titulo] = true
		prazo, ok := desejado[t.Titulo]
		if t.Status != TarefaPendente {
			continue
		}
		if !ok {
			if err := tx.Exec(`UPDATE tarefas SET deleted_at = now() WHERE id = ?`, t.ID).Error; err != nil {
				return err
			}
			continue
		}
		if t.Prazo == nil || !t.Prazo.Equal(prazo) {
			if err := tx.Exec(`UPDATE tarefas SET prazo = ?, atraso_notificado_em = NULL WHERE id = ?`, prazo, t.ID).Error; err != nil {
				return err
			}
		}
	}
	desc := "Pesagem da ficha do lote. Ao registrar a pesagem com esta idade programada, o lembrete é concluído."
	for _, idade := range plano {
		titulo := tituloLembretePesagem(idade)
		if existe[titulo] {
			continue
		}
		prazo := desejado[titulo]
		t := Tarefa{ID: uuid.New(), GranjaID: ctx.GranjaID, GalpaoID: &l.GalpaoID, LoteID: &l.ID, Titulo: titulo,
			Descricao: &desc, Prazo: &prazo, Status: TarefaPendente}
		if err := tx.Create(&t).Error; err != nil {
			return err
		}
	}
	return nil
}

// ConcluirLembretePesagem conclui o lembrete da idade programada quando a
// pesagem e registrada (sem idade programada, nada a fazer).
func ConcluirLembretePesagem(tx *gorm.DB, loteID uuid.UUID, idade *int, userID uuid.UUID, agora time.Time) error {
	if idade == nil {
		return nil
	}
	var ids []uuid.UUID
	if err := tx.Raw(`SELECT id FROM tarefas WHERE lote_id = ? AND titulo = ? AND status = 'pendente' AND deleted_at IS NULL`,
		loteID, tituloLembretePesagem(*idade)).Scan(&ids).Error; err != nil {
		return err
	}
	for _, id := range ids {
		var uid *uuid.UUID
		if userID != uuid.Nil {
			uid = &userID
		}
		if _, err := ConcluirTarefa(tx, id, uid, nil, nil, nil, agora); err != nil {
			return err
		}
	}
	return nil
}

// registrarSyncFicha liga os lembretes e a retirada de aves ao sync.
func registrarSyncFicha(reg func(service.SyncEntity)) {
	service.HookLoteCriado = GerarLembretesPesagem
	service.HookPesagemRegistrada = func(tx *gorm.DB, loteID uuid.UUID, idade *int, userID uuid.UUID) error {
		return ConcluirLembretePesagem(tx, loteID, idade, userID, time.Now())
	}
	reg(service.SyncEntity{
		Name: SyncRetiradaAves, Table: "retiradas_aves", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in RetiradaInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			data, err := parseData("data", in.Data)
			if err != nil {
				return paraRejeicao(a, err)
			}
			if err := a.ValidarRetirada(data, in.Quantidade); err != nil {
				return err
			}
			if _, err := gravarRetirada(a.Tx, a.ParentID, &a.UserID, in, data, a.ID, &a.OpID, a.Exists); err != nil {
				return err
			}
			if !a.Exists {
				a.Event(a.ParentID, "retirada_aves", map[string]interface{}{
					"data": data.Format(layoutData), "quantidade": in.Quantidade, "motivo": in.Motivo,
				})
			}
			return nil
		},
	})
}
