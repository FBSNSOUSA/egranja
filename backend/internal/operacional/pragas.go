package operacional

import (
	"context"
	"fmt"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// PragasPeriodicidadePadraoDias: A VALIDAR PELO VETERINARIO.
const PragasPeriodicidadePadraoDias = 7

// Situacao de um ponto de controle.
const (
	SituacaoEmDia    = "em_dia"
	SituacaoAtrasado = "atrasado"
)

// SituacaoPonto decide se o ponto esta em dia: a ultima inspecao (ou, sem
// nenhuma, a criacao do ponto) mais a periodicidade nao venceu.
func SituacaoPonto(ultimaInspecao *time.Time, criadoEm time.Time, periodicidadeDias int, hoje time.Time) string {
	base := criadoEm
	if ultimaInspecao != nil {
		base = *ultimaInspecao
	}
	venc := diaUTC(base).AddDate(0, 0, periodicidadeDias)
	if diaUTC(hoje).After(venc) {
		return SituacaoAtrasado
	}
	return SituacaoEmDia
}

// PontoPraga e um ponto de controle (isca, armadilha ou armadilha de
// cascudinho, D131).
type PontoPraga struct {
	ID                uuid.UUID      `gorm:"primaryKey" json:"id"`
	GalpaoID          uuid.UUID      `json:"galpao_id"`
	Tipo              string         `json:"tipo"`
	Codigo            string         `json:"codigo"`
	Posicao           *string        `json:"posicao,omitempty"`
	PeriodicidadeDias int            `json:"periodicidade_dias"`
	Ativo             bool           `json:"ativo"`
	UltimaInspecao    *time.Time     `gorm:"-" json:"ultima_inspecao,omitempty"`
	UltimaAtividade   *bool          `gorm:"-" json:"ultima_atividade,omitempty"`
	UltimaContagem    *int           `gorm:"-" json:"ultima_contagem,omitempty"`
	Situacao          string         `gorm:"-" json:"situacao,omitempty"`
	CreatedAt         time.Time      `json:"created_at"`
	UpdatedAt         time.Time      `json:"updated_at"`
	DeletedAt         gorm.DeletedAt `json:"-"`
	OpID              *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (PontoPraga) TableName() string { return "pontos_controle_pragas" }

// InspecaoPraga e a visita de inspecao a um ponto.
type InspecaoPraga struct {
	ID            uuid.UUID      `gorm:"primaryKey" json:"id"`
	PontoID       uuid.UUID      `json:"ponto_id"`
	GalpaoID      uuid.UUID      `json:"galpao_id"`
	Data          time.Time      `gorm:"type:date" json:"data"`
	Atividade     bool           `json:"atividade"`
	IscaTrocada   bool           `json:"isca_trocada"`
	Contagem      *int           `json:"contagem,omitempty"` // insetos na armadilha de cascudinho (D131)
	MidiaID       *uuid.UUID     `json:"midia_id,omitempty"`
	ResponsavelID *uuid.UUID     `json:"responsavel_id,omitempty"`
	Observacao    *string        `json:"observacao,omitempty"`
	CreatedAt     time.Time      `json:"created_at"`
	UpdatedAt     time.Time      `json:"updated_at"`
	DeletedAt     gorm.DeletedAt `json:"-"`
	OpID          *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (InspecaoPraga) TableName() string { return "inspecoes_pragas" }

// PontoInput e o corpo de POST /galpoes/:id/pragas/pontos.
type PontoInput struct {
	ID                *uuid.UUID `json:"id"`
	Tipo              string     `json:"tipo" validate:"required,oneof=isca armadilha cascudinho"`
	Codigo            string     `json:"codigo" validate:"required,max=30"`
	Posicao           *string    `json:"posicao" validate:"omitempty,max=120"`
	PeriodicidadeDias int        `json:"periodicidade_dias" validate:"omitempty,gte=1,lte=90"`
	Ativo             *bool      `json:"ativo"`
}

// InspecaoInput e o corpo de POST /pragas/pontos/:id/inspecoes.
type InspecaoInput struct {
	ID          *uuid.UUID `json:"id"`
	PontoID     *uuid.UUID `json:"ponto_id"` // so no sync; na REST vem da rota
	Data        string     `json:"data"`
	Atividade   *bool      `json:"atividade"`
	IscaTrocada bool       `json:"isca_trocada"`
	// Contagem: insetos na armadilha de cascudinho; sem atividade informada,
	// atividade = contagem > 0 (D131).
	Contagem   *int       `json:"contagem" validate:"omitempty,gte=0,lte=100000"`
	MidiaID    *uuid.UUID `json:"midia_id"`
	Observacao *string    `json:"observacao" validate:"omitempty,max=2000"`
}

// GravarPonto cria ou edita um ponto de controle.
func GravarPonto(tx *gorm.DB, galpaoID uuid.UUID, in PontoInput, id uuid.UUID, opID *uuid.UUID, exists bool) (*PontoPraga, error) {
	per := in.PeriodicidadeDias
	if per == 0 {
		per = PragasPeriodicidadePadraoDias
	}
	ativo := true
	if in.Ativo != nil {
		ativo = *in.Ativo
	}
	p := PontoPraga{ID: id, GalpaoID: galpaoID, Tipo: in.Tipo, Codigo: in.Codigo, Posicao: in.Posicao,
		PeriodicidadeDias: per, Ativo: ativo, OpID: opID}
	var dup int64
	if err := tx.Model(&PontoPraga{}).Where("galpao_id = ? AND codigo = ? AND id <> ?", galpaoID, in.Codigo, id).Count(&dup).Error; err != nil {
		return nil, err
	}
	if dup > 0 {
		return nil, negocio(http.StatusConflict, dto.CodeConflict, "Ja existe um ponto com este codigo no galpao.")
	}
	var err error
	if exists {
		err = tx.Exec(`UPDATE pontos_controle_pragas SET tipo = ?, codigo = ?, posicao = ?, periodicidade_dias = ?, ativo = ?, op_id = ? WHERE id = ?`,
			p.Tipo, p.Codigo, p.Posicao, p.PeriodicidadeDias, p.Ativo, opID, id).Error
	} else {
		err = tx.Create(&p).Error
	}
	return &p, err
}

// GravarInspecao registra a inspecao do ponto.
func GravarInspecao(tx *gorm.DB, pontoID, galpaoID uuid.UUID, userID *uuid.UUID, in InspecaoInput, id uuid.UUID, opID *uuid.UUID, exists bool, hoje time.Time) (*InspecaoPraga, error) {
	data := diaUTC(hoje)
	if in.Data != "" {
		var err error
		if data, err = parseData("data", in.Data); err != nil {
			return nil, err
		}
	}
	if data.After(diaUTC(hoje).AddDate(0, 0, 1)) {
		return nil, invalido("A inspecao nao pode estar no futuro.")
	}
	if in.Atividade == nil {
		if in.Contagem == nil {
			return nil, invalido("Informe se houve atividade ou a contagem de insetos.")
		}
		at := *in.Contagem > 0
		in.Atividade = &at
	}
	var n int64
	if err := tx.Model(&PontoPraga{}).Where("id = ? AND galpao_id = ?", pontoID, galpaoID).Count(&n).Error; err != nil {
		return nil, err
	}
	if n == 0 {
		return nil, negocio(http.StatusNotFound, dto.CodeNotFound, "Ponto de controle nao encontrado neste galpao.")
	}
	i := InspecaoPraga{ID: id, PontoID: pontoID, GalpaoID: galpaoID, Data: data, Atividade: *in.Atividade,
		IscaTrocada: in.IscaTrocada, Contagem: in.Contagem, MidiaID: in.MidiaID, ResponsavelID: userID, Observacao: in.Observacao, OpID: opID}
	var err error
	if exists {
		err = tx.Exec(`UPDATE inspecoes_pragas SET data = ?, atividade = ?, isca_trocada = ?, contagem = ?, midia_id = ?, observacao = ?, op_id = ? WHERE id = ?`,
			data, i.Atividade, i.IscaTrocada, i.Contagem, i.MidiaID, i.Observacao, opID, id).Error
	} else {
		err = tx.Create(&i).Error
	}
	return &i, err
}

// PontosComSituacao lista os pontos do galpao com a situacao calculada.
func PontosComSituacao(db *gorm.DB, galpaoID uuid.UUID, hoje time.Time) ([]PontoPraga, error) {
	var pontos []PontoPraga
	if err := db.Where("galpao_id = ?", galpaoID).Order("codigo").Find(&pontos).Error; err != nil {
		return nil, err
	}
	for i := range pontos {
		var ult InspecaoPraga
		res := db.Where("ponto_id = ?", pontos[i].ID).Order("data DESC, created_at DESC").Limit(1).Find(&ult)
		if res.Error != nil {
			return nil, res.Error
		}
		var d *time.Time
		if res.RowsAffected > 0 {
			d = &ult.Data
			pontos[i].UltimaInspecao = d
			at := ult.Atividade
			pontos[i].UltimaAtividade = &at
			pontos[i].UltimaContagem = ult.Contagem
		}
		pontos[i].Situacao = SituacaoPonto(d, pontos[i].CreatedAt, pontos[i].PeriodicidadeDias, hoje)
		if !pontos[i].Ativo {
			pontos[i].Situacao = "inativo"
		}
	}
	return pontos, nil
}

// ResumoPragas e o painel do galpao.
type ResumoPragas struct {
	Total          int    `json:"total_pontos"`
	EmDia          int    `json:"em_dia"`
	Atrasados      int    `json:"atrasados"`
	ComAtividade   int    `json:"com_atividade_na_ultima_inspecao"`
	PeriodicidadeP int    `json:"periodicidade_padrao_dias"`
	LimiaresVersao string `json:"limiares_versao"`
}

// MontarResumoPragas conta pontos por situacao.
func MontarResumoPragas(db *gorm.DB, galpaoID uuid.UUID, hoje time.Time) (*ResumoPragas, error) {
	pontos, err := PontosComSituacao(db, galpaoID, hoje)
	if err != nil {
		return nil, err
	}
	r := &ResumoPragas{PeriodicidadeP: PragasPeriodicidadePadraoDias, LimiaresVersao: LimiaresVersao}
	for _, p := range pontos {
		if !p.Ativo {
			continue
		}
		r.Total++
		if p.Situacao == SituacaoAtrasado {
			r.Atrasados++
		} else {
			r.EmDia++
		}
		if p.UltimaAtividade != nil && *p.UltimaAtividade {
			r.ComAtividade++
		}
	}
	return r, nil
}

// LembretesPragas avisa a granja dos pontos atrasados (job do scheduler, P2-C).
// Um aviso por galpao por dia.
func (a *API) LembretesPragas(ctx context.Context) (int, error) {
	var galpoes []struct {
		ID       uuid.UUID
		GranjaID uuid.UUID
		Nome     string
	}
	if err := a.DB.WithContext(ctx).Raw(`SELECT DISTINCT p.id, p.granja_id, p.nome FROM galpaos p
	      JOIN pontos_controle_pragas x ON x.galpao_id = p.id AND x.deleted_at IS NULL AND x.ativo`).Scan(&galpoes).Error; err != nil {
		return 0, err
	}
	enviados := 0
	for _, g := range galpoes {
		r, err := MontarResumoPragas(a.DB.WithContext(ctx), g.ID, a.Now())
		if err != nil {
			return enviados, err
		}
		if r.Atrasados == 0 || a.Notif == nil {
			continue
		}
		a.Notif.NotificarGranja(ctx, g.GranjaID, "Inspeção de pragas atrasada",
			pontosAtrasados(r.Atrasados, g.Nome),
			"/galpoes/"+g.ID.String()+"/pragas")
		enviados++
	}
	return enviados, nil
}

// ── Handlers ────────────────────────────────────────────────────────────

// ListarPontos: GET /galpoes/:id/pragas/pontos
func (a *API) ListarPontos(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	pontos, err := PontosComSituacao(a.DB, g.ID, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	page, size, off := paginar(c)
	total := int64(len(pontos))
	fim := off + size
	if off > len(pontos) {
		off = len(pontos)
	}
	if fim > len(pontos) {
		fim = len(pontos)
	}
	respostaLista(c, pontos[off:fim], page, size, total)
}

// CriarPonto: POST /galpoes/:id/pragas/pontos
func (a *API) CriarPonto(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in PontoInput
	if !bind(c, &in) {
		return
	}
	var p *PontoPraga
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		p, err = GravarPonto(tx, g.ID, in, idOuNovo(in.ID), nil, false)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, p)
}

// CriarInspecao: POST /pragas/pontos/:id/inspecoes (galpao resolvido pelo ponto)
func (a *API) CriarInspecao(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	pontoID, err := uuid.Parse(c.Param("id"))
	if err != nil {
		dto.RespondError(c, http.StatusBadRequest, dto.CodeBadRequest, "Identificador inválido.")
		return
	}
	var in InspecaoInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var i *InspecaoPraga
	err = a.DB.Transaction(func(tx *gorm.DB) (err error) {
		i, err = GravarInspecao(tx, pontoID, g.ID, &uid, in, idOuNovo(in.ID), nil, false, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, i)
}

// HistoricoPonto: GET /pragas/pontos/:id/inspecoes
func (a *API) HistoricoPonto(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	var total int64
	var itens []InspecaoPraga
	q := a.DB.Model(&InspecaoPraga{}).Where("ponto_id = ? AND galpao_id = ?", c.Param("id"), g.ID)
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if err := q.Order("data DESC, created_at DESC").Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	respostaLista(c, itens, page, size, total)
}

// ResumoPragas: GET /galpoes/:id/pragas/resumo
func (a *API) ResumoPragas(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	r, err := MontarResumoPragas(a.DB, g.ID, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

// pontosAtrasados: "1 ponto ... está" / "3 pontos ... estão" com a inspeção atrasada.
func pontosAtrasados(n int, galpao string) string {
	verbo := "estão"
	if n == 1 {
		verbo = "está"
	}
	return fmt.Sprintf("%s de isca, armadilha ou cascudinho do galpão %s %s com a inspeção atrasada.",
		service.Plural(n, "ponto", "pontos"), galpao, verbo)
}
