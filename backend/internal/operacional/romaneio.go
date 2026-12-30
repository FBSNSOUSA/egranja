package operacional

import (
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Romaneio e a carga entregue ao frigorifico (I2). Pesos em gramas.
type Romaneio struct {
	ID             uuid.UUID      `gorm:"primaryKey" json:"id"`
	LoteID         uuid.UUID      `json:"lote_id"`
	Data           time.Time      `gorm:"type:date" json:"data"`
	Veiculo        *string        `json:"veiculo,omitempty"`
	AvesCarregadas int            `json:"aves_carregadas"`
	PesoBrutoG     *int64         `gorm:"column:peso_bruto_g" json:"peso_bruto_g,omitempty"`
	PesoLiquidoG   int64          `gorm:"column:peso_liquido_g" json:"peso_liquido_g"`
	MortasChegada  int            `json:"mortas_chegada"`
	Condenadas     int            `json:"condenadas"`
	Observacoes    *string        `json:"observacoes,omitempty"`
	MidiaID        *uuid.UUID     `json:"midia_id,omitempty"`
	ResponsavelID  *uuid.UUID     `json:"responsavel_id,omitempty"`
	AvesEntregues  int            `gorm:"-" json:"aves_entregues"`
	AvisoFicha     *string        `gorm:"-" json:"aviso_ficha,omitempty"` // 1o romaneio: "envie a ficha neste caminhao" (D132)
	CreatedAt      time.Time      `json:"created_at"`
	UpdatedAt      time.Time      `json:"updated_at"`
	DeletedAt      gorm.DeletedAt `json:"-"`
	OpID           *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (Romaneio) TableName() string { return "romaneios" }

// RomaneioInput e o corpo de POST /lotes/:id/romaneios (e o payload do sync).
type RomaneioInput struct {
	ID             *uuid.UUID `json:"id"`
	Data           string     `json:"data" validate:"required"`
	Veiculo        *string    `json:"veiculo" validate:"omitempty,max=40"`
	AvesCarregadas int        `json:"aves_carregadas" validate:"gt=0"`
	PesoBrutoG     *int64     `json:"peso_bruto_g" validate:"omitempty,gt=0"`
	PesoLiquidoG   int64      `json:"peso_liquido_g" validate:"gt=0"`
	MortasChegada  int        `json:"mortas_chegada" validate:"gte=0"`
	Condenadas     int        `json:"condenadas" validate:"gte=0"`
	Observacoes    *string    `json:"observacoes" validate:"omitempty,max=2000"`
	MidiaID        *uuid.UUID `json:"midia_id"`
}

// AvesEntreguesDe: carregadas menos mortas na chegada e condenadas.
func AvesEntreguesDe(carregadas, mortas, condenadas int) int { return carregadas - mortas - condenadas }

// GravarRomaneio valida e grava (ou edita) o romaneio do lote.
func GravarRomaneio(tx *gorm.DB, loteID uuid.UUID, userID *uuid.UUID, in RomaneioInput, id uuid.UUID, opID *uuid.UUID, exists bool) (*Romaneio, error) {
	data, err := parseData("data", in.Data)
	if err != nil {
		return nil, err
	}
	if in.MortasChegada+in.Condenadas > in.AvesCarregadas {
		return nil, invalido("Mortas na chegada e condenadas nao podem passar das aves carregadas.")
	}
	if in.PesoBrutoG != nil && *in.PesoBrutoG < in.PesoLiquidoG {
		return nil, invalido("O peso bruto nao pode ser menor que o peso liquido.")
	}
	var aloj time.Time
	if err := tx.Raw(`SELECT data_alojamento FROM lotes WHERE id = ?`, loteID).Row().Scan(&aloj); err != nil {
		return nil, err
	}
	if data.Before(diaUTC(aloj)) {
		return nil, invalido("A data do romaneio e anterior ao alojamento do lote.")
	}
	r := Romaneio{ID: id, LoteID: loteID, Data: data, Veiculo: in.Veiculo, AvesCarregadas: in.AvesCarregadas,
		PesoBrutoG: in.PesoBrutoG, PesoLiquidoG: in.PesoLiquidoG, MortasChegada: in.MortasChegada, Condenadas: in.Condenadas,
		Observacoes: in.Observacoes, MidiaID: in.MidiaID, ResponsavelID: userID, OpID: opID}
	if exists {
		err = tx.Exec(`UPDATE romaneios SET data = ?, veiculo = ?, aves_carregadas = ?, peso_bruto_g = ?, peso_liquido_g = ?,
		        mortas_chegada = ?, condenadas = ?, observacoes = ?, midia_id = ?, op_id = ? WHERE id = ?`,
			data, r.Veiculo, r.AvesCarregadas, r.PesoBrutoG, r.PesoLiquidoG, r.MortasChegada, r.Condenadas, r.Observacoes, r.MidiaID, opID, id).Error
	} else {
		err = tx.Create(&r).Error
	}
	r.AvesEntregues = AvesEntreguesDe(r.AvesCarregadas, r.MortasChegada, r.Condenadas)
	return &r, err
}

// TotaisRomaneios sao as aves e o peso entregues somados (D22). E a consulta
// que o fechamento do lote usa como sugestao de "aves e peso entregues".
type TotaisRomaneios struct {
	Romaneios      int   `json:"romaneios"`
	AvesCarregadas int   `json:"aves_carregadas"`
	MortasChegada  int   `json:"mortas_chegada"`
	Condenadas     int   `json:"condenadas"`
	AvesEntregues  int   `json:"aves_entregues"`
	PesoEntregueG  int64 `json:"peso_entregue_g"`
}

// ResumoRomaneios soma os romaneios do lote.
func ResumoRomaneios(db *gorm.DB, loteID uuid.UUID) (*TotaisRomaneios, error) {
	t := &TotaisRomaneios{}
	err := db.Raw(`SELECT count(*) AS romaneios, COALESCE(sum(aves_carregadas), 0) AS aves_carregadas,
	        COALESCE(sum(mortas_chegada), 0) AS mortas_chegada, COALESCE(sum(condenadas), 0) AS condenadas,
	        COALESCE(sum(aves_carregadas - mortas_chegada - condenadas), 0) AS aves_entregues,
	        COALESCE(sum(peso_liquido_g), 0) AS peso_entregue_g
	   FROM romaneios WHERE lote_id = ? AND deleted_at IS NULL`, loteID).Scan(t).Error
	return t, err
}

// ListarRomaneios: GET /lotes/:id/romaneios
func (a *API) ListarRomaneios(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	q := a.DB.Model(&Romaneio{}).Where("lote_id = ?", l.ID)
	var total int64
	var itens []Romaneio
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if err := q.Order("data DESC, created_at DESC").Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	for i := range itens {
		itens[i].AvesEntregues = AvesEntreguesDe(itens[i].AvesCarregadas, itens[i].MortasChegada, itens[i].Condenadas)
	}
	respostaLista(c, itens, page, size, total)
}

// CriarRomaneio: POST /lotes/:id/romaneios
func (a *API) CriarRomaneio(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in RomaneioInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var r *Romaneio
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		if r, err = GravarRomaneio(tx, l.ID, &uid, in, idOuNovo(in.ID), nil, false); err != nil {
			return err
		}
		r.AvisoFicha, err = AvisoFichaPrimeiroRomaneio(tx, l.ID, r.ID)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	if r.AvisoFicha != nil {
		a.notificarFicha(c.Request.Context(), l.ID, *r.AvisoFicha)
	}
	dto.RespondSuccess(c, http.StatusCreated, r)
}

// AtualizarRomaneio: PATCH /romaneios/:id (corpo completo, como o POST)
func (a *API) AtualizarRomaneio(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in RomaneioInput
	if !bind(c, &in) {
		return
	}
	id, _ := uuid.Parse(c.Param("id"))
	uid := usuario(c)
	var r *Romaneio
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		r, err = GravarRomaneio(tx, l.ID, &uid, in, id, nil, true)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

// ResumoRomaneiosHTTP: GET /lotes/:id/romaneios/resumo
func (a *API) ResumoRomaneiosHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	t, err := ResumoRomaneios(a.DB, l.ID)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"totais": t,
		"sugestao_fechamento": gin.H{"aves_entregues": t.AvesEntregues, "peso_entregue_g": t.PesoEntregueG}})
}
