package operacional

import (
	"fmt"
	"math"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Limiares padrao. A VALIDAR PELO VETERINARIO: sao ponto de partida
// configuravel por granja (colunas em granjas), nunca diagnostico.
const (
	LimiaresVersao              = "2026-12-a-validar-pelo-veterinario"
	CloroMinPadraoPPM           = 1.0
	CloroMaxPadraoPPM           = 3.0
	HigienizacaoIntervaloPadrao = 90 // dias
	// MargemAmarelaCloro: fora da faixa por ate 20% da propria faixa e amarelo.
	MargemAmarelaCloro = 0.20
)

// Pontos de medicao do cloro.
const (
	PontoCaixa      = "caixa"
	PontoPontaLinha = "ponta_linha"
	AlertaCloro     = "cloro_fora_faixa"
)

// Semaforo do cloro.
const (
	SemaforoVerde    = "verde"
	SemaforoAmarelo  = "amarelo"
	SemaforoVermelho = "vermelho"
)

// SemaforoCloro classifica o ppm medido contra a faixa-alvo da granja.
func SemaforoCloro(ppm, min, max float64) string {
	if ppm >= min && ppm <= max {
		return SemaforoVerde
	}
	margem := (max - min) * MargemAmarelaCloro
	if ppm >= min-margem && ppm <= max+margem {
		return SemaforoAmarelo
	}
	return SemaforoVermelho
}

// StatusHigienizacao diz se a limpeza da caixa esta em dia.
func StatusHigienizacao(proxima *time.Time, hoje time.Time) string {
	switch {
	case proxima == nil:
		return "nunca"
	case diaUTC(*proxima).Before(diaUTC(hoje)):
		return "atrasada"
	default:
		return "em_dia"
	}
}

// MedicaoCloro e a medicao de cloro residual (L5).
type MedicaoCloro struct {
	ID            uuid.UUID      `gorm:"primaryKey" json:"id"`
	GalpaoID      uuid.UUID      `json:"galpao_id"`
	Ponto         string         `json:"ponto"`
	PPM           float64        `gorm:"column:ppm" json:"ppm"`
	MedidoEm      time.Time      `json:"medido_em"`
	Origem        string         `json:"origem"`
	ResponsavelID *uuid.UUID     `json:"responsavel_id,omitempty"`
	Observacao    *string        `json:"observacao,omitempty"`
	Semaforo      string         `gorm:"-" json:"semaforo,omitempty"`
	CreatedAt     time.Time      `json:"created_at"`
	UpdatedAt     time.Time      `json:"updated_at"`
	DeletedAt     gorm.DeletedAt `json:"-"`
	OpID          *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (MedicaoCloro) TableName() string { return "medicoes_cloro" }

// Higienizacao e a limpeza da caixa d'agua.
type Higienizacao struct {
	ID              uuid.UUID      `gorm:"primaryKey" json:"id"`
	GalpaoID        uuid.UUID      `json:"galpao_id"`
	Data            time.Time      `gorm:"type:date" json:"data"`
	Produto         string         `json:"produto"`
	ResponsavelID   *uuid.UUID     `json:"responsavel_id,omitempty"`
	MidiaID         *uuid.UUID     `json:"midia_id,omitempty"`
	ProximaPrevista *time.Time     `gorm:"type:date" json:"proxima_prevista,omitempty"`
	Observacao      *string        `json:"observacao,omitempty"`
	CreatedAt       time.Time      `json:"created_at"`
	UpdatedAt       time.Time      `json:"updated_at"`
	DeletedAt       gorm.DeletedAt `json:"-"`
	OpID            *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (Higienizacao) TableName() string { return "higienizacoes_caixa" }

// CloroInput e o corpo de POST /galpoes/:id/agua/cloro (e o payload do sync).
type CloroInput struct {
	ID         *uuid.UUID `json:"id"`
	Ponto      string     `json:"ponto" validate:"required,oneof=caixa ponta_linha"`
	PPM        float64    `json:"ppm" validate:"gte=0,lte=20"`
	MedidoEm   *time.Time `json:"medido_em"`
	Origem     string     `json:"origem" validate:"omitempty,oneof=manual iot"`
	Observacao *string    `json:"observacao" validate:"omitempty,max=2000"`
}

// HigienizacaoInput e o corpo de POST /galpoes/:id/agua/higienizacoes.
type HigienizacaoInput struct {
	ID              *uuid.UUID `json:"id"`
	Data            string     `json:"data" validate:"required"`
	Produto         string     `json:"produto" validate:"required,max=120"`
	MidiaID         *uuid.UUID `json:"midia_id"`
	ProximaPrevista *string    `json:"proxima_prevista"`
	Observacao      *string    `json:"observacao" validate:"omitempty,max=2000"`
}

type faixaGranja struct {
	Min       float64
	Max       float64
	Intervalo int
}

func faixaDoGalpao(tx *gorm.DB, galpaoID uuid.UUID) (faixaGranja, error) {
	var f faixaGranja
	err := tx.Raw(`SELECT g.cloro_min_ppm AS min, g.cloro_max_ppm AS max, g.higienizacao_intervalo_dias AS intervalo
	                 FROM galpaos p JOIN granjas g ON g.id = p.granja_id WHERE p.id = ?`, galpaoID).Scan(&f).Error
	if err == nil && f.Max == 0 {
		f = faixaGranja{CloroMinPadraoPPM, CloroMaxPadraoPPM, HigienizacaoIntervaloPadrao}
	}
	return f, err
}

// GravarCloro grava (ou edita, com exists) a medicao e avalia o alerta. E a
// unica rota de escrita: REST e sync chamam esta funcao.
func GravarCloro(tx *gorm.DB, galpaoID uuid.UUID, userID *uuid.UUID, in CloroInput, id uuid.UUID, opID *uuid.UUID, exists bool, agora time.Time) (*MedicaoCloro, error) {
	medido := agora
	if in.MedidoEm != nil {
		medido = *in.MedidoEm
	}
	if medido.After(agora.Add(10 * time.Minute)) {
		return nil, invalido("A medicao nao pode estar no futuro.")
	}
	origem := in.Origem
	if origem == "" {
		origem = "manual"
	}
	m := MedicaoCloro{ID: id, GalpaoID: galpaoID, Ponto: in.Ponto, PPM: math.Round(in.PPM*100) / 100,
		MedidoEm: medido.UTC(), Origem: origem, ResponsavelID: userID, Observacao: in.Observacao, OpID: opID}
	var err error
	if exists {
		err = tx.Exec(`UPDATE medicoes_cloro SET ponto = ?, ppm = ?, medido_em = ?, origem = ?, observacao = ?, op_id = ? WHERE id = ?`,
			m.Ponto, m.PPM, m.MedidoEm, m.Origem, m.Observacao, opID, id).Error
	} else {
		err = tx.Create(&m).Error
	}
	if err != nil {
		return nil, err
	}
	f, err := faixaDoGalpao(tx, galpaoID)
	if err != nil {
		return nil, err
	}
	m.Semaforo = SemaforoCloro(m.PPM, f.Min, f.Max)
	if err := avaliarAlertaCloro(tx, galpaoID, m, f); err != nil {
		return nil, err
	}
	return &m, nil
}

// avaliarAlertaCloro grava ou resolve o alerta no sistema de alertas do lote
// ativo do galpao (P2-A) se esta for a medicao mais recente do ponto.
func avaliarAlertaCloro(tx *gorm.DB, galpaoID uuid.UUID, m MedicaoCloro, f faixaGranja) error {
	var maisRecente time.Time
	if err := tx.Raw(`SELECT COALESCE(max(medido_em), 'epoch') FROM medicoes_cloro WHERE galpao_id = ? AND deleted_at IS NULL`, galpaoID).Row().Scan(&maisRecente); err != nil {
		return err
	}
	if m.MedidoEm.Before(maisRecente) {
		return nil // medicao retroativa nao decide o alerta
	}
	var loteID uuid.UUID
	row := tx.Raw(`SELECT id FROM lotes WHERE galpao_id = ? AND status = 'ativo' ORDER BY data_alojamento DESC LIMIT 1`, galpaoID).Row()
	if err := row.Scan(&loteID); err != nil {
		return nil // sem lote ativo: nao ha onde gravar o alerta
	}
	if m.Semaforo == SemaforoVerde {
		return tx.Exec(`UPDATE alertas SET status = 'resolvido', resolvido_em = now() WHERE lote_id = ? AND tipo = ? AND status = 'ativo'`, loteID, AlertaCloro).Error
	}
	limite := f.Min
	cond := fmt.Sprintf("cloro abaixo de %.1f ppm", f.Min)
	if m.PPM > f.Max {
		limite = f.Max
		cond = fmt.Sprintf("cloro acima de %.1f ppm", f.Max)
	}
	prio := "MEDIA"
	if m.Semaforo == SemaforoVermelho {
		prio = "ALTA"
	}
	msg := fmt.Sprintf("Cloro medido em %.2f ppm (%s), fora da faixa-alvo da granja. Faixa padrao a validar pelo veterinario.", m.PPM, m.Ponto)
	return tx.Exec(`INSERT INTO alertas (lote_id, tipo, prioridade, condicao, mensagem, valor, limite)
	                VALUES (?, ?, ?, ?, ?, ?, ?)
	                ON CONFLICT (lote_id, tipo) WHERE status = 'ativo'
	                DO UPDATE SET prioridade = EXCLUDED.prioridade, condicao = EXCLUDED.condicao, mensagem = EXCLUDED.mensagem,
	                              valor = EXCLUDED.valor, limite = EXCLUDED.limite, ultima_ocorrencia = now()`,
		loteID, AlertaCloro, prio, cond, msg, m.PPM, limite).Error
}

// GravarHigienizacao grava a limpeza; proxima_prevista padrao = data + intervalo da granja.
func GravarHigienizacao(tx *gorm.DB, galpaoID uuid.UUID, userID *uuid.UUID, in HigienizacaoInput, id uuid.UUID, opID *uuid.UUID, exists bool) (*Higienizacao, error) {
	data, err := parseData("data", in.Data)
	if err != nil {
		return nil, err
	}
	var prox time.Time
	if in.ProximaPrevista != nil && *in.ProximaPrevista != "" {
		if prox, err = parseData("proxima_prevista", *in.ProximaPrevista); err != nil {
			return nil, err
		}
		if prox.Before(data) {
			return nil, invalido("A proxima limpeza deve ser depois da data da limpeza.")
		}
	} else {
		f, err := faixaDoGalpao(tx, galpaoID)
		if err != nil {
			return nil, err
		}
		prox = data.AddDate(0, 0, f.Intervalo)
	}
	h := Higienizacao{ID: id, GalpaoID: galpaoID, Data: data, Produto: in.Produto, ResponsavelID: userID,
		MidiaID: in.MidiaID, ProximaPrevista: &prox, Observacao: in.Observacao, OpID: opID}
	if exists {
		err = tx.Exec(`UPDATE higienizacoes_caixa SET data = ?, produto = ?, midia_id = ?, proxima_prevista = ?, observacao = ?, op_id = ? WHERE id = ?`,
			data, h.Produto, h.MidiaID, prox, h.Observacao, opID, id).Error
	} else {
		err = tx.Create(&h).Error
	}
	if err != nil {
		return nil, err
	}
	return &h, nil
}

// ── Handlers ────────────────────────────────────────────────────────────

// ListarCloro: GET /galpoes/:id/agua/cloro
func (a *API) ListarCloro(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	q := a.DB.Model(&MedicaoCloro{}).Where("galpao_id = ?", g.ID)
	if de := c.Query("de"); de != "" {
		q = q.Where("medido_em >= ?", de)
	}
	if ate := c.Query("ate"); ate != "" {
		q = q.Where("medido_em <= ?", ate)
	}
	var total int64
	var itens []MedicaoCloro
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if err := q.Order("medido_em DESC").Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	f, _ := faixaDoGalpao(a.DB, g.ID)
	for i := range itens {
		itens[i].Semaforo = SemaforoCloro(itens[i].PPM, f.Min, f.Max)
	}
	respostaLista(c, itens, page, size, total)
}

// CriarCloro: POST /galpoes/:id/agua/cloro
func (a *API) CriarCloro(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in CloroInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var m *MedicaoCloro
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		m, err = GravarCloro(tx, g.ID, &uid, in, idOuNovo(in.ID), nil, false, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, m)
}

// ListarHigienizacoes: GET /galpoes/:id/agua/higienizacoes
func (a *API) ListarHigienizacoes(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	var total int64
	var itens []Higienizacao
	q := a.DB.Model(&Higienizacao{}).Where("galpao_id = ?", g.ID)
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

// CriarHigienizacao: POST /galpoes/:id/agua/higienizacoes
func (a *API) CriarHigienizacao(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in HigienizacaoInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var h *Higienizacao
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		h, err = GravarHigienizacao(tx, g.ID, &uid, in, idOuNovo(in.ID), nil, false)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, h)
}

// ResumoAgua e o painel de agua do galpao.
type ResumoAgua struct {
	FaixaMinPPM    float64                  `json:"faixa_min_ppm"`
	FaixaMaxPPM    float64                  `json:"faixa_max_ppm"`
	LimiaresVersao string                   `json:"limiares_versao"`
	AValidar       bool                     `json:"limiares_a_validar_pelo_veterinario"`
	UltimaMedicao  map[string]*MedicaoCloro `json:"ultima_medicao_por_ponto"`
	UltimaHigien   *Higienizacao            `json:"ultima_higienizacao"`
	Higienizacao   string                   `json:"higienizacao_status"`
	DiasParaLimpar *int                     `json:"dias_para_proxima_limpeza"`
}

// MontarResumoAgua monta o resumo (funcao pura sobre o banco, testavel).
func MontarResumoAgua(db *gorm.DB, galpaoID uuid.UUID, hoje time.Time) (*ResumoAgua, error) {
	f, err := faixaDoGalpao(db, galpaoID)
	if err != nil {
		return nil, err
	}
	r := &ResumoAgua{FaixaMinPPM: f.Min, FaixaMaxPPM: f.Max, LimiaresVersao: LimiaresVersao, AValidar: true,
		UltimaMedicao: map[string]*MedicaoCloro{}}
	for _, ponto := range []string{PontoCaixa, PontoPontaLinha} {
		var m MedicaoCloro
		res := db.Where("galpao_id = ? AND ponto = ?", galpaoID, ponto).Order("medido_em DESC").Limit(1).Find(&m)
		if res.Error != nil {
			return nil, res.Error
		}
		if res.RowsAffected > 0 {
			m.Semaforo = SemaforoCloro(m.PPM, f.Min, f.Max)
			r.UltimaMedicao[ponto] = &m
		} else {
			r.UltimaMedicao[ponto] = nil
		}
	}
	var h Higienizacao
	res := db.Where("galpao_id = ?", galpaoID).Order("data DESC, created_at DESC").Limit(1).Find(&h)
	if res.Error != nil {
		return nil, res.Error
	}
	var prox *time.Time
	if res.RowsAffected > 0 {
		r.UltimaHigien = &h
		prox = h.ProximaPrevista
	}
	r.Higienizacao = StatusHigienizacao(prox, hoje)
	if prox != nil {
		d := int(diaUTC(*prox).Sub(diaUTC(hoje)).Hours() / 24)
		r.DiasParaLimpar = &d
	}
	return r, nil
}

// ResumoAgua: GET /galpoes/:id/agua/resumo
func (a *API) ResumoAgua(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	r, err := MontarResumoAgua(a.DB, g.ID, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}
