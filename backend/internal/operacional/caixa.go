package operacional

import (
	"math"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// categoriasCusto sao as categorias que o custo por lote ja aceita; as demais
// do caixa viram "outros" no custo do lote.
var categoriasCusto = map[string]bool{"mao_de_obra": true, "energia": true, "aquecimento": true, "cama": true,
	"manutencao": true, "depreciacao": true, "agua": true, "outros": true}

// CaixaLancamento e um lancamento do caixa geral.
type CaixaLancamento struct {
	ID        uuid.UUID      `gorm:"primaryKey" json:"id"`
	GranjaID  uuid.UUID      `json:"granja_id"`
	Tipo      string         `json:"tipo"`
	Categoria string         `json:"categoria"`
	Valor     float64        `json:"valor"`
	Data      time.Time      `gorm:"type:date" json:"data"`
	Descricao *string        `json:"descricao,omitempty"`
	MidiaID   *uuid.UUID     `json:"midia_id,omitempty"`
	CriadoPor *uuid.UUID     `json:"criado_por,omitempty"`
	Rateio    []CaixaRateio  `gorm:"-" json:"rateio,omitempty"`
	CreatedAt time.Time      `json:"created_at"`
	UpdatedAt time.Time      `json:"updated_at"`
	DeletedAt gorm.DeletedAt `json:"-"`
}

// TableName da tabela.
func (CaixaLancamento) TableName() string { return "caixa_lancamentos" }

// CaixaRateio e a parte do lancamento atribuida a um lote.
type CaixaRateio struct {
	ID           uuid.UUID `gorm:"primaryKey" json:"id"`
	LancamentoID uuid.UUID `json:"-"`
	LoteID       uuid.UUID `json:"lote_id"`
	Percentual   float64   `json:"percentual"`
	Valor        float64   `json:"valor"`
}

// TableName da tabela.
func (CaixaRateio) TableName() string { return "caixa_rateios" }

// RateioInput e uma fatia do rateio.
type RateioInput struct {
	LoteID     uuid.UUID `json:"lote_id" validate:"required"`
	Percentual float64   `json:"percentual" validate:"gt=0,lte=100"`
}

// CaixaInput e o corpo de POST /granjas/:id/caixa.
type CaixaInput struct {
	ID        *uuid.UUID    `json:"id"`
	Tipo      string        `json:"tipo" validate:"required,oneof=despesa receita"`
	Categoria string        `json:"categoria" validate:"required,oneof=mao_de_obra energia aquecimento cama manutencao depreciacao agua venda_cama_esterco insumos outros"`
	Valor     float64       `json:"valor" validate:"gt=0"`
	Data      string        `json:"data" validate:"required"`
	Descricao *string       `json:"descricao" validate:"omitempty,max=200"`
	MidiaID   *uuid.UUID    `json:"midia_id"`
	Rateio    []RateioInput `json:"rateio" validate:"omitempty,dive"`
}

// CaixaPatch altera um lancamento. Rateio presente (mesmo vazio) o substitui.
type CaixaPatch struct {
	Categoria *string        `json:"categoria" validate:"omitempty,oneof=mao_de_obra energia aquecimento cama manutencao depreciacao agua venda_cama_esterco insumos outros"`
	Valor     *float64       `json:"valor" validate:"omitempty,gt=0"`
	Data      *string        `json:"data"`
	Descricao *string        `json:"descricao" validate:"omitempty,max=200"`
	Rateio    *[]RateioInput `json:"rateio" validate:"omitempty,dive"`
}

// CalcularRateio reparte o valor pelos percentuais (soma = 100). Cada parcela
// e arredondada em centavos e a ultima absorve a diferenca, de modo que a
// soma dos custos e exatamente o valor do lancamento.
func CalcularRateio(valor float64, fatias []RateioInput) ([]float64, error) {
	if len(fatias) == 0 {
		return nil, nil
	}
	soma := 0.0
	vistos := map[uuid.UUID]bool{}
	for _, f := range fatias {
		soma += f.Percentual
		if vistos[f.LoteID] {
			return nil, invalido("Lote repetido no rateio.")
		}
		vistos[f.LoteID] = true
	}
	if math.Abs(soma-100) > 0.009 {
		return nil, invalido("Os percentuais do rateio devem somar 100%.")
	}
	out := make([]float64, len(fatias))
	acum := 0.0
	for i, f := range fatias {
		if i == len(fatias)-1 {
			out[i] = Centavos(valor - acum)
			break
		}
		out[i] = Centavos(valor * f.Percentual / 100)
		acum += out[i]
	}
	return out, nil
}

// aplicarRateio substitui o rateio e os custos_lote gerados, na transacao.
func aplicarRateio(tx *gorm.DB, l CaixaLancamento, fatias []RateioInput) error {
	// Apagar o rateio apaga os custos ligados (ON DELETE CASCADE).
	if err := tx.Exec(`DELETE FROM caixa_rateios WHERE lancamento_id = ?`, l.ID).Error; err != nil {
		return err
	}
	if len(fatias) == 0 {
		return nil
	}
	if l.Tipo != "despesa" {
		return invalido("Somente despesas podem ser rateadas entre lotes.")
	}
	valores, err := CalcularRateio(l.Valor, fatias)
	if err != nil {
		return err
	}
	for i, f := range fatias {
		var n int64
		if err := tx.Table("lotes lo").Joins("JOIN galpaos g ON g.id = lo.galpao_id").
			Where("lo.id = ? AND g.granja_id = ?", f.LoteID, l.GranjaID).Count(&n).Error; err != nil {
			return err
		}
		if n == 0 {
			return invalido("Um dos lotes do rateio nao pertence a esta granja.")
		}
		rid := uuid.New()
		if err := tx.Create(&CaixaRateio{ID: rid, LancamentoID: l.ID, LoteID: f.LoteID, Percentual: f.Percentual, Valor: valores[i]}).Error; err != nil {
			return err
		}
		cat := l.Categoria
		if !categoriasCusto[cat] {
			cat = "outros"
		}
		if err := tx.Exec(`INSERT INTO custos_lote (id, lote_id, categoria, descricao, valor, data, caixa_rateio_id)
		                   VALUES (?, ?, ?, ?, ?, ?, ?)`,
			uuid.New(), f.LoteID, cat, l.Descricao, valores[i], l.Data, rid).Error; err != nil {
			return err
		}
	}
	return nil
}

func carregarRateio(db *gorm.DB, l *CaixaLancamento) error {
	return db.Where("lancamento_id = ?", l.ID).Order("percentual DESC, lote_id").Find(&l.Rateio).Error
}

// CriarLancamento grava o lancamento e o rateio.
func CriarLancamento(tx *gorm.DB, granjaID uuid.UUID, userID uuid.UUID, in CaixaInput, id uuid.UUID) (*CaixaLancamento, error) {
	data, err := parseData("data", in.Data)
	if err != nil {
		return nil, err
	}
	l := CaixaLancamento{ID: id, GranjaID: granjaID, Tipo: in.Tipo, Categoria: in.Categoria, Valor: Centavos(in.Valor),
		Data: data, Descricao: in.Descricao, MidiaID: in.MidiaID, CriadoPor: &userID}
	if err := tx.Create(&l).Error; err != nil {
		return nil, err
	}
	if err := aplicarRateio(tx, l, in.Rateio); err != nil {
		return nil, err
	}
	return &l, carregarRateio(tx, &l)
}

// ResumoCaixa e o resumo do mes.
type ResumoCaixa struct {
	Mes       string             `json:"mes"`
	Receitas  float64            `json:"receitas"`
	Despesas  float64            `json:"despesas"`
	Saldo     float64            `json:"saldo"`
	PorCateg  map[string]float64 `json:"despesas_por_categoria"`
	Rateado   float64            `json:"despesas_rateadas_em_lotes"`
	SemRateio float64            `json:"despesas_sem_rateio"`
}

// MontarResumoCaixa soma o mes (AAAA-MM) da granja.
func MontarResumoCaixa(db *gorm.DB, granjaID uuid.UUID, mes string) (*ResumoCaixa, error) {
	ini, err := time.Parse("2006-01", mes)
	if err != nil {
		return nil, invalido("O mes deve estar no formato AAAA-MM.")
	}
	fim := ini.AddDate(0, 1, 0)
	var linhas []CaixaLancamento
	if err := db.Where("granja_id = ? AND data >= ? AND data < ?", granjaID, ini, fim).Find(&linhas).Error; err != nil {
		return nil, err
	}
	r := &ResumoCaixa{Mes: mes, PorCateg: map[string]float64{}}
	for _, l := range linhas {
		if l.Tipo == "receita" {
			r.Receitas += l.Valor
			continue
		}
		r.Despesas += l.Valor
		r.PorCateg[l.Categoria] += l.Valor
		var rat float64
		if err := db.Raw(`SELECT COALESCE(sum(valor), 0) FROM caixa_rateios WHERE lancamento_id = ?`, l.ID).Row().Scan(&rat); err != nil {
			return nil, err
		}
		r.Rateado += rat
	}
	r.Receitas, r.Despesas = Centavos(r.Receitas), Centavos(r.Despesas)
	r.Rateado = Centavos(r.Rateado)
	r.SemRateio = Centavos(r.Despesas - r.Rateado)
	r.Saldo = Centavos(r.Receitas - r.Despesas)
	for k, v := range r.PorCateg {
		r.PorCateg[k] = Centavos(v)
	}
	return r, nil
}

// ── Handlers ────────────────────────────────────────────────────────────

// ListarCaixa: GET /granjas/:id/caixa?mes=AAAA-MM&tipo=&categoria=
func (a *API) ListarCaixa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	q := a.DB.Model(&CaixaLancamento{}).Where("granja_id = ?", g.ID)
	if mes := c.Query("mes"); mes != "" {
		ini, err := time.Parse("2006-01", mes)
		if err != nil {
			a.responderErro(c, invalido("O mes deve estar no formato AAAA-MM."))
			return
		}
		q = q.Where("data >= ? AND data < ?", ini, ini.AddDate(0, 1, 0))
	}
	if t := c.Query("tipo"); t != "" {
		q = q.Where("tipo = ?", t)
	}
	if cat := c.Query("categoria"); cat != "" {
		q = q.Where("categoria = ?", cat)
	}
	var total int64
	var itens []CaixaLancamento
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if err := q.Order("data DESC, created_at DESC").Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	for i := range itens {
		if err := carregarRateio(a.DB, &itens[i]); err != nil {
			a.responderErro(c, err)
			return
		}
	}
	respostaLista(c, itens, page, size, total)
}

// CriarCaixa: POST /granjas/:id/caixa
func (a *API) CriarCaixa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in CaixaInput
	if !bind(c, &in) {
		return
	}
	var l *CaixaLancamento
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		l, err = CriarLancamento(tx, g.ID, usuario(c), in, idOuNovo(in.ID))
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, l)
}

// AtualizarCaixa: PATCH /caixa/:id (o rateio e refeito: o custo nunca duplica)
func (a *API) AtualizarCaixa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var p CaixaPatch
	if !bind(c, &p) {
		return
	}
	var l CaixaLancamento
	err := a.DB.Transaction(func(tx *gorm.DB) error {
		if err := tx.First(&l, "id = ? AND granja_id = ?", c.Param("id"), g.ID).Error; err != nil {
			return negocio(http.StatusNotFound, dto.CodeNotFound, "Lancamento nao encontrado.")
		}
		if p.Categoria != nil {
			l.Categoria = *p.Categoria
		}
		if p.Valor != nil {
			l.Valor = Centavos(*p.Valor)
		}
		if p.Descricao != nil {
			l.Descricao = p.Descricao
		}
		if p.Data != nil {
			d, err := parseData("data", *p.Data)
			if err != nil {
				return err
			}
			l.Data = d
		}
		if err := tx.Save(&l).Error; err != nil {
			return err
		}
		if p.Rateio != nil {
			return aplicarRateio(tx, l, *p.Rateio)
		}
		// Sem novo rateio, mas valor/categoria mudaram: refaz com as fatias atuais.
		var atuais []CaixaRateio
		if err := tx.Where("lancamento_id = ?", l.ID).Find(&atuais).Error; err != nil {
			return err
		}
		fatias := make([]RateioInput, len(atuais))
		for i, r := range atuais {
			fatias[i] = RateioInput{LoteID: r.LoteID, Percentual: r.Percentual}
		}
		return aplicarRateio(tx, l, fatias)
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	_ = carregarRateio(a.DB, &l)
	dto.RespondSuccess(c, http.StatusOK, l)
}

// ExcluirCaixa: DELETE /caixa/:id (remove tambem os custos gerados)
func (a *API) ExcluirCaixa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	err := a.DB.Transaction(func(tx *gorm.DB) error {
		res := tx.Exec(`UPDATE caixa_lancamentos SET deleted_at = now() WHERE id = ? AND granja_id = ? AND deleted_at IS NULL`, c.Param("id"), g.ID)
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			return negocio(http.StatusNotFound, dto.CodeNotFound, "Lancamento nao encontrado.")
		}
		return tx.Exec(`DELETE FROM caixa_rateios WHERE lancamento_id = ?`, c.Param("id")).Error
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	c.Status(http.StatusNoContent)
}

// AnexoCaixa: POST /caixa/:id/anexo { midia_id } (upload pela URL pre-assinada do P2-C)
func (a *API) AnexoCaixa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in struct {
		MidiaID uuid.UUID `json:"midia_id" validate:"required"`
	}
	if !bind(c, &in) {
		return
	}
	var n int64
	if err := a.DB.Table("midias").Where("id = ? AND usuario_id = ? AND status = 'ativo'", in.MidiaID, usuario(c)).Count(&n).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if n == 0 {
		a.responderErro(c, invalido("Midia nao encontrada ou ainda nao confirmada."))
		return
	}
	res := a.DB.Exec(`UPDATE caixa_lancamentos SET midia_id = ? WHERE id = ? AND granja_id = ? AND deleted_at IS NULL`, in.MidiaID, c.Param("id"), g.ID)
	if res.Error != nil || res.RowsAffected == 0 {
		a.responderErro(c, negocio(http.StatusNotFound, dto.CodeNotFound, "Lancamento nao encontrado."))
		return
	}
	c.Status(http.StatusNoContent)
}

// ResumoCaixa: GET /granjas/:id/caixa/resumo?mes=AAAA-MM
func (a *API) ResumoCaixa(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	mes := c.Query("mes")
	if mes == "" {
		mes = a.Now().Format("2006-01")
	}
	r, err := MontarResumoCaixa(a.DB, g.ID, mes)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}
