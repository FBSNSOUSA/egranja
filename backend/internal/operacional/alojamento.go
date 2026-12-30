package operacional

import (
	"database/sql"
	"errors"
	"fmt"
	"math"
	"net/http"
	"sort"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Alojamento integrado (Onda A, D102 a D105): formacao do lote (origens),
// recebimento dos pintos e o recalculo de quantidade, tipo e linhagem.

// LoteOrigem e uma linha da "Formacao do lote" da ficha da integradora.
type LoteOrigem struct {
	ID                   uuid.UUID      `gorm:"primaryKey" json:"id"`
	LoteID               uuid.UUID      `json:"lote_id"`
	Incubatorio          string         `json:"incubatorio"`
	LoteRecria           *string        `json:"lote_recria,omitempty"`
	RecriaGlobalGap      bool           `gorm:"column:recria_global_gap" json:"recria_global_gap"`
	LoteProducao         *string        `json:"lote_producao,omitempty"`
	ProducaoGlobalGap    bool           `gorm:"column:producao_global_gap" json:"producao_global_gap"`
	QuantidadeProgramada *int           `json:"quantidade_programada,omitempty"`
	QuantidadeAlojada    int            `json:"quantidade_alojada"`
	IdadeMatrizSemanas   *int           `json:"idade_matriz_semanas,omitempty"`
	LinhagemCodigo       *string        `json:"linhagem_codigo,omitempty"`
	Linhagem             *string        `json:"linhagem,omitempty"`
	Sexo                 string         `json:"sexo"`
	CreatedAt            time.Time      `json:"created_at"`
	UpdatedAt            time.Time      `json:"updated_at"`
	DeletedAt            gorm.DeletedAt `json:"-"`
	OpID                 *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (LoteOrigem) TableName() string { return "lote_origens" }

// OrigemInput e o corpo de POST /lotes/:id/origens e o payload do sync.
type OrigemInput struct {
	ID                   *uuid.UUID `json:"id"`
	Incubatorio          string     `json:"incubatorio" validate:"required,max=120"`
	LoteRecria           *string    `json:"lote_recria" validate:"omitempty,max=40"`
	RecriaGlobalGap      bool       `json:"recria_global_gap"`
	LoteProducao         *string    `json:"lote_producao" validate:"omitempty,max=40"`
	ProducaoGlobalGap    bool       `json:"producao_global_gap"`
	QuantidadeProgramada *int       `json:"quantidade_programada" validate:"omitempty,gt=0"`
	QuantidadeAlojada    int        `json:"quantidade_alojada" validate:"required,gt=0"`
	IdadeMatrizSemanas   *int       `json:"idade_matriz_semanas" validate:"omitempty,gte=18,lte=80"`
	LinhagemCodigo       *string    `json:"linhagem_codigo" validate:"omitempty,max=40"`
	// Linhagem canonica (curva). Vazia = deduzida do codigo (LinhagemCanonica).
	Linhagem *string `json:"linhagem" validate:"omitempty,max=50"`
	Sexo     string  `json:"sexo" validate:"required,oneof=Femea Macho Misto"`
}

// LinhagemCanonica traduz o codigo de linhagem da integradora (ex.: RO_95TM1)
// para a linhagem das curvas de referencia. Mapa de prefixos A VALIDAR com a
// integradora; sem correspondencia devolve nil.
func LinhagemCanonica(codigo string) *string {
	c := strings.ToUpper(strings.TrimSpace(codigo))
	if c == "" {
		return nil
	}
	var out string
	switch {
	case strings.Contains(c, "ROSS") || strings.HasPrefix(c, "RO"):
		out = "Ross 308"
	case strings.Contains(c, "COBB") || strings.HasPrefix(c, "CO") || strings.HasPrefix(c, "CB"):
		out = "Cobb 500"
	case strings.Contains(c, "HUBBARD") || strings.HasPrefix(c, "HU") || strings.HasPrefix(c, "HB"):
		out = "Hubbard"
	default:
		return nil
	}
	return &out
}

// Formacao e o resultado derivado das origens (D103).
type Formacao struct {
	Origens       int     `json:"origens"`
	Programada    int     `json:"quantidade_programada"`
	Alojada       int     `json:"quantidade_alojada"`
	MortosChegada int     `json:"mortos_chegada"`
	AvesAlojadas  int     `json:"aves_alojadas"` // alojada - mortos na chegada = lotes.quantidade
	Tipo          string  `json:"tipo"`
	Linhagem      *string `json:"linhagem,omitempty"`
}

// CalcularFormacao soma as origens: aves do lote = soma das alojadas menos os
// mortos na chegada (DOA, D104); tipo = sexo unico ou Misto; linhagem = a de
// maior quantidade (canonica, senao o codigo).
func CalcularFormacao(origens []LoteOrigem, mortosChegada int) Formacao {
	f := Formacao{Origens: len(origens), MortosChegada: mortosChegada, Tipo: "Misto"}
	sexos := map[string]bool{}
	porLinhagem := map[string]int{}
	for _, o := range origens {
		f.Alojada += o.QuantidadeAlojada
		if o.QuantidadeProgramada != nil {
			f.Programada += *o.QuantidadeProgramada
		}
		sexos[o.Sexo] = true
		lin := ""
		if o.Linhagem != nil && *o.Linhagem != "" {
			lin = *o.Linhagem
		} else if o.LinhagemCodigo != nil {
			lin = strings.TrimSpace(*o.LinhagemCodigo)
		}
		if lin != "" {
			porLinhagem[lin] += o.QuantidadeAlojada
		}
	}
	if len(sexos) == 1 {
		for s := range sexos {
			f.Tipo = s
		}
	}
	nomes := make([]string, 0, len(porLinhagem))
	for n := range porLinhagem {
		nomes = append(nomes, n)
	}
	sort.Slice(nomes, func(i, j int) bool {
		if porLinhagem[nomes[i]] != porLinhagem[nomes[j]] {
			return porLinhagem[nomes[i]] > porLinhagem[nomes[j]]
		}
		return nomes[i] < nomes[j]
	})
	if len(nomes) > 0 {
		f.Linhagem = &nomes[0]
	}
	f.AvesAlojadas = f.Alojada - mortosChegada
	return f
}

func origensAtivas(tx *gorm.DB, loteID uuid.UUID) ([]LoteOrigem, error) {
	var out []LoteOrigem
	err := tx.Where("lote_id = ?", loteID).Order("created_at, id").Find(&out).Error
	return out, err
}

func mortosChegada(tx *gorm.DB, loteID uuid.UUID) (int, error) {
	var n sql.NullInt64
	err := tx.Raw(`SELECT mortos_chegada FROM lote_recebimentos WHERE lote_id = ? AND deleted_at IS NULL`, loteID).Row().Scan(&n)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, nil
	}
	return int(n.Int64), err
}

// RecalcularFormacao aplica a formacao ao lote: com origens, lotes.quantidade
// = soma das alojadas - mortos na chegada, e tipo/linhagem derivados. Sem
// origens, o lote continua com os dados digitados (fluxo simples).
func RecalcularFormacao(tx *gorm.DB, loteID uuid.UUID) (*Formacao, error) {
	origens, err := origensAtivas(tx, loteID)
	if err != nil {
		return nil, err
	}
	doa, err := mortosChegada(tx, loteID)
	if err != nil {
		return nil, err
	}
	f := CalcularFormacao(origens, doa)
	if len(origens) == 0 {
		return &f, nil
	}
	if f.AvesAlojadas <= 0 {
		return nil, invalido("Os mortos na chegada não podem ser iguais ou maiores que as aves alojadas.")
	}
	if err := tx.Exec(`UPDATE lotes SET quantidade = ?, tipo = ?, linhagem = COALESCE(?, linhagem) WHERE id = ?`,
		f.AvesAlojadas, f.Tipo, f.Linhagem, loteID).Error; err != nil {
		return nil, err
	}
	return &f, nil
}

// exigirLoteAtivo recusa alteracao de formacao em lote finalizado.
func exigirLoteAtivo(tx *gorm.DB, loteID uuid.UUID) error {
	var status string
	if err := tx.Raw(`SELECT status FROM lotes WHERE id = ?`, loteID).Row().Scan(&status); err != nil {
		return err
	}
	if status != "ativo" {
		return negocio(http.StatusConflict, "LOTE_FINALIZADO", "Lote finalizado: a formação não pode ser alterada.")
	}
	return nil
}

// GravarOrigem valida e grava (ou edita) uma origem e recalcula o lote.
func GravarOrigem(tx *gorm.DB, loteID uuid.UUID, in OrigemInput, id uuid.UUID, opID *uuid.UUID, exists bool) (*LoteOrigem, error) {
	if err := exigirLoteAtivo(tx, loteID); err != nil {
		return nil, err
	}
	inc := strings.TrimSpace(in.Incubatorio)
	if inc == "" {
		return nil, invalido("Informe o incubatório da origem.")
	}
	lin := limpar(in.Linhagem)
	cod := limpar(in.LinhagemCodigo)
	if lin == nil && cod != nil {
		lin = LinhagemCanonica(*cod)
	}
	o := LoteOrigem{ID: id, LoteID: loteID, Incubatorio: inc, LoteRecria: limpar(in.LoteRecria), RecriaGlobalGap: in.RecriaGlobalGap,
		LoteProducao: limpar(in.LoteProducao), ProducaoGlobalGap: in.ProducaoGlobalGap, QuantidadeProgramada: in.QuantidadeProgramada,
		QuantidadeAlojada: in.QuantidadeAlojada, IdadeMatrizSemanas: in.IdadeMatrizSemanas, LinhagemCodigo: cod, Linhagem: lin,
		Sexo: in.Sexo, OpID: opID}
	var err error
	if exists {
		err = tx.Exec(`UPDATE lote_origens SET incubatorio = ?, lote_recria = ?, recria_global_gap = ?, lote_producao = ?,
		        producao_global_gap = ?, quantidade_programada = ?, quantidade_alojada = ?, idade_matriz_semanas = ?,
		        linhagem_codigo = ?, linhagem = ?, sexo = ?, op_id = ? WHERE id = ?`,
			o.Incubatorio, o.LoteRecria, o.RecriaGlobalGap, o.LoteProducao, o.ProducaoGlobalGap, o.QuantidadeProgramada,
			o.QuantidadeAlojada, o.IdadeMatrizSemanas, o.LinhagemCodigo, o.Linhagem, o.Sexo, opID, id).Error
	} else {
		err = tx.Create(&o).Error
	}
	if err != nil {
		return nil, err
	}
	if _, err := RecalcularFormacao(tx, loteID); err != nil {
		return nil, err
	}
	return &o, nil
}

func limpar(p *string) *string {
	if p == nil {
		return nil
	}
	s := strings.TrimSpace(*p)
	if s == "" {
		return nil
	}
	return &s
}

// ── Recebimento ─────────────────────────────────────────────────────────

// Limiares do recebimento: PADRAO A VALIDAR PELO VETERINARIO (D108).
const (
	LimiteTransporteMin     = 6 * 60 // transporte acima de 6 h
	LimiteQuedaPinteiraC    = 3.0    // queda da temperatura da pinteira de 3 °C ou mais
	LimiteTempAviarioMinC   = 30.0   // aviario abaixo de 30 °C no recebimento
	LimiteMortosChegadaPct  = 0.5    // mortos na chegada acima de 0,5% dos pintos recebidos
)

// LoteRecebimento e o recebimento dos pintos (um por lote).
type LoteRecebimento struct {
	ID                       uuid.UUID      `gorm:"primaryKey" json:"id"`
	LoteID                   uuid.UUID      `json:"lote_id"`
	CarregamentoEm           *time.Time     `gorm:"type:timestamptz" json:"carregamento_em,omitempty"`
	TempPinteiraCarregamento *float64       `json:"temp_pinteira_carregamento,omitempty"`
	ChegadaEm                *time.Time     `gorm:"type:timestamptz" json:"chegada_em,omitempty"`
	TempPinteiraChegada      *float64       `json:"temp_pinteira_chegada,omitempty"`
	PessoasDescarregamento   *int           `json:"pessoas_descarregamento,omitempty"`
	TempAviario              *float64       `json:"temp_aviario,omitempty"`
	PesoMedioPintoG          *float64       `gorm:"column:peso_medio_pinto_g" json:"peso_medio_pinto_g,omitempty"`
	MortosChegada            int            `json:"mortos_chegada"`
	Uniformidade             *string        `json:"uniformidade,omitempty"`
	Aspecto                  *string        `json:"aspecto,omitempty"`
	RacaoComedouro           *bool          `json:"racao_comedouro,omitempty"`
	CampanulasLigadas        *bool          `json:"campanulas_ligadas,omitempty"`
	AguaBebedouro            *bool          `json:"agua_bebedouro,omitempty"`
	Placa                    *string        `json:"placa,omitempty"`
	Motorista                *string        `json:"motorista,omitempty"`
	Observacao               *string        `json:"observacao,omitempty"`
	ResponsavelID            *uuid.UUID     `json:"responsavel_id,omitempty"`
	CreatedAt                time.Time      `json:"created_at"`
	UpdatedAt                time.Time      `json:"updated_at"`
	DeletedAt                gorm.DeletedAt `json:"-"`
	OpID                     *uuid.UUID     `json:"-"`

	// Calculados (D108)
	TempoTransporteMin *int     `gorm:"-" json:"tempo_transporte_min,omitempty"`
	QuedaPinteiraC     *float64 `gorm:"-" json:"queda_pinteira_c,omitempty"`
	Alertas            []string `gorm:"-" json:"alertas"`
}

// TableName da tabela.
func (LoteRecebimento) TableName() string { return "lote_recebimentos" }

// RecebimentoInput e o corpo de PUT /lotes/:id/recebimento e o payload do sync.
// Horarios em hora civil da granja: AAAA-MM-DDTHH:MM.
type RecebimentoInput struct {
	ID                       *uuid.UUID `json:"id"`
	CarregamentoEm           *string    `json:"carregamento_em"`
	TempPinteiraCarregamento *float64   `json:"temp_pinteira_carregamento" validate:"omitempty,gte=-10,lte=60"`
	ChegadaEm                *string    `json:"chegada_em"`
	TempPinteiraChegada      *float64   `json:"temp_pinteira_chegada" validate:"omitempty,gte=-10,lte=60"`
	PessoasDescarregamento   *int       `json:"pessoas_descarregamento" validate:"omitempty,gte=0,lte=100"`
	TempAviario              *float64   `json:"temp_aviario" validate:"omitempty,gte=-10,lte=60"`
	PesoMedioPintoG          *float64   `json:"peso_medio_pinto_g" validate:"omitempty,gt=0,lte=200"`
	MortosChegada            int        `json:"mortos_chegada" validate:"gte=0"`
	Uniformidade             *string    `json:"uniformidade" validate:"omitempty,oneof=bom regular ruim"`
	Aspecto                  *string    `json:"aspecto" validate:"omitempty,oneof=bom regular ruim"`
	RacaoComedouro           *bool      `json:"racao_comedouro"`
	CampanulasLigadas        *bool      `json:"campanulas_ligadas"`
	AguaBebedouro            *bool      `json:"agua_bebedouro"`
	Placa                    *string    `json:"placa" validate:"omitempty,max=10"`
	Motorista                *string    `json:"motorista" validate:"omitempty,max=120"`
	Observacao               *string    `json:"observacao" validate:"omitempty,max=2000"`
}

func parseHora(campo string, s *string) (*time.Time, error) {
	if s == nil || strings.TrimSpace(*s) == "" {
		return nil, nil
	}
	v := strings.TrimSpace(*s)
	for _, layout := range []string{"2006-01-02T15:04", "2006-01-02T15:04:05", "2006-01-02 15:04", time.RFC3339} {
		if t, err := time.Parse(layout, v); err == nil {
			t = time.Date(t.Year(), t.Month(), t.Day(), t.Hour(), t.Minute(), 0, 0, time.UTC)
			return &t, nil
		}
	}
	return nil, invalido(fmt.Sprintf("%s deve estar no formato AAAA-MM-DDTHH:MM.", campo))
}

// CalcularRecebimento preenche tempo de transporte, queda de temperatura da
// pinteira e os alertas (limiares a validar, D108). recebidos e a soma dos
// pintos entregues (alojadas das origens ou aves do lote + DOA).
func CalcularRecebimento(r *LoteRecebimento, recebidos int) {
	r.Alertas = []string{}
	if r.CarregamentoEm != nil && r.ChegadaEm != nil {
		m := int(r.ChegadaEm.Sub(*r.CarregamentoEm).Minutes())
		r.TempoTransporteMin = &m
		if m > LimiteTransporteMin {
			r.Alertas = append(r.Alertas, "transporte_longo")
		}
	}
	if r.TempPinteiraCarregamento != nil && r.TempPinteiraChegada != nil {
		q := math.Round((*r.TempPinteiraCarregamento-*r.TempPinteiraChegada)*10) / 10
		r.QuedaPinteiraC = &q
		if q >= LimiteQuedaPinteiraC {
			r.Alertas = append(r.Alertas, "queda_temperatura_pinteira")
		}
	}
	if r.TempAviario != nil && *r.TempAviario < LimiteTempAviarioMinC {
		r.Alertas = append(r.Alertas, "aviario_frio")
	}
	if recebidos > 0 && float64(r.MortosChegada)*100/float64(recebidos) > LimiteMortosChegadaPct {
		r.Alertas = append(r.Alertas, "mortos_chegada_alto")
	}
}

// GravarRecebimento grava o recebimento (um por lote). Se ja existe um ativo
// com outro id (dois aparelhos), o envio vence sobre o existente e o id do
// servidor e devolvido (como o checklist do dia). Os mortos na chegada (DOA)
// ficam FORA de mortalidades e descontados das aves alojadas (D104).
func GravarRecebimento(tx *gorm.DB, loteID uuid.UUID, userID *uuid.UUID, in RecebimentoInput, id uuid.UUID, opID *uuid.UUID, exists bool) (*LoteRecebimento, error) {
	if err := exigirLoteAtivo(tx, loteID); err != nil {
		return nil, err
	}
	carr, err := parseHora("carregamento_em", in.CarregamentoEm)
	if err != nil {
		return nil, err
	}
	cheg, err := parseHora("chegada_em", in.ChegadaEm)
	if err != nil {
		return nil, err
	}
	if carr != nil && cheg != nil && cheg.Before(*carr) {
		return nil, invalido("A chegada não pode ser antes do carregamento.")
	}
	placa := limpar(in.Placa)
	if placa != nil {
		p := strings.ToUpper(strings.ReplaceAll(*placa, "-", ""))
		placa = &p
	}
	r := LoteRecebimento{ID: id, LoteID: loteID, CarregamentoEm: carr, TempPinteiraCarregamento: in.TempPinteiraCarregamento,
		ChegadaEm: cheg, TempPinteiraChegada: in.TempPinteiraChegada, PessoasDescarregamento: in.PessoasDescarregamento,
		TempAviario: in.TempAviario, PesoMedioPintoG: in.PesoMedioPintoG, MortosChegada: in.MortosChegada,
		Uniformidade: in.Uniformidade, Aspecto: in.Aspecto, RacaoComedouro: in.RacaoComedouro,
		CampanulasLigadas: in.CampanulasLigadas, AguaBebedouro: in.AguaBebedouro, Placa: placa,
		Motorista: limpar(in.Motorista), Observacao: limpar(in.Observacao), ResponsavelID: userID, OpID: opID}

	if !exists {
		var existente uuid.UUID
		err := tx.Raw(`SELECT id FROM lote_recebimentos WHERE lote_id = ? AND deleted_at IS NULL FOR UPDATE`, loteID).Row().Scan(&existente)
		switch {
		case err == nil:
			r.ID, exists = existente, true
		case !errors.Is(err, sql.ErrNoRows):
			return nil, err
		}
	}
	if exists {
		err = tx.Exec(`UPDATE lote_recebimentos SET carregamento_em = ?, temp_pinteira_carregamento = ?, chegada_em = ?,
		        temp_pinteira_chegada = ?, pessoas_descarregamento = ?, temp_aviario = ?, peso_medio_pinto_g = ?,
		        mortos_chegada = ?, uniformidade = ?, aspecto = ?, racao_comedouro = ?, campanulas_ligadas = ?,
		        agua_bebedouro = ?, placa = ?, motorista = ?, observacao = ?, responsavel_id = COALESCE(?, responsavel_id), op_id = ?
		        WHERE id = ?`,
			r.CarregamentoEm, r.TempPinteiraCarregamento, r.ChegadaEm, r.TempPinteiraChegada, r.PessoasDescarregamento,
			r.TempAviario, r.PesoMedioPintoG, r.MortosChegada, r.Uniformidade, r.Aspecto, r.RacaoComedouro,
			r.CampanulasLigadas, r.AguaBebedouro, r.Placa, r.Motorista, r.Observacao, userID, opID, r.ID).Error
	} else {
		err = tx.Create(&r).Error
	}
	if err != nil {
		return nil, err
	}
	// O peso medio do pinto no recebimento e o peso inicial do lote.
	if r.PesoMedioPintoG != nil {
		if err := tx.Exec(`UPDATE lotes SET peso_inicial_g = ? WHERE id = ?`, *r.PesoMedioPintoG, loteID).Error; err != nil {
			return nil, err
		}
	}
	f, err := RecalcularFormacao(tx, loteID)
	if err != nil {
		return nil, err
	}
	recebidos := f.Alojada
	if f.Origens == 0 {
		var q int
		if err := tx.Raw(`SELECT quantidade FROM lotes WHERE id = ?`, loteID).Row().Scan(&q); err != nil {
			return nil, err
		}
		recebidos = q + r.MortosChegada
	}
	CalcularRecebimento(&r, recebidos)
	return &r, nil
}

// ── REST ────────────────────────────────────────────────────────────────

// FormacaoResposta e o retorno de GET /lotes/:id/formacao.
type FormacaoResposta struct {
	Origens     []LoteOrigem     `json:"origens"`
	Recebimento *LoteRecebimento `json:"recebimento"`
	Totais      Formacao         `json:"totais"`
}

// FormacaoHTTP: GET /lotes/:id/formacao
func (a *API) FormacaoHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	origens, err := origensAtivas(a.DB, l.ID)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	resp := FormacaoResposta{Origens: origens}
	var r LoteRecebimento
	err = a.DB.Where("lote_id = ?", l.ID).First(&r).Error
	switch {
	case err == nil:
		resp.Recebimento = &r
	case !errors.Is(err, gorm.ErrRecordNotFound):
		a.responderErro(c, err)
		return
	}
	doa := 0
	if resp.Recebimento != nil {
		doa = r.MortosChegada
	}
	resp.Totais = CalcularFormacao(origens, doa)
	if resp.Recebimento != nil {
		recebidos := resp.Totais.Alojada
		if resp.Totais.Origens == 0 {
			recebidos = l.Quantidade + doa
		}
		CalcularRecebimento(resp.Recebimento, recebidos)
	}
	if resp.Origens == nil {
		resp.Origens = []LoteOrigem{}
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}

// CriarOrigem: POST /lotes/:id/origens
func (a *API) CriarOrigem(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in OrigemInput
	if !bind(c, &in) {
		return
	}
	var o *LoteOrigem
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		o, err = GravarOrigem(tx, l.ID, in, idOuNovo(in.ID), nil, false)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, o)
}

// AtualizarOrigem: PATCH /lote-origens/:id (corpo completo)
func (a *API) AtualizarOrigem(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in OrigemInput
	if !bind(c, &in) {
		return
	}
	id, _ := uuid.Parse(c.Param("id"))
	var o *LoteOrigem
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		o, err = GravarOrigem(tx, l.ID, in, id, nil, true)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, o)
}

// ExcluirOrigem: DELETE /lote-origens/:id
func (a *API) ExcluirOrigem(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	id, _ := uuid.Parse(c.Param("id"))
	err := a.DB.Transaction(func(tx *gorm.DB) error {
		if err := exigirLoteAtivo(tx, l.ID); err != nil {
			return err
		}
		if err := tx.Exec(`UPDATE lote_origens SET deleted_at = now(), op_id = NULL WHERE id = ? AND deleted_at IS NULL`, id).Error; err != nil {
			return err
		}
		_, err := RecalcularFormacao(tx, l.ID)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"id": id})
}

// GravarRecebimentoHTTP: PUT /lotes/:id/recebimento
func (a *API) GravarRecebimentoHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in RecebimentoInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var r *LoteRecebimento
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		r, err = GravarRecebimento(tx, l.ID, &uid, in, idOuNovo(in.ID), nil, false)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}
