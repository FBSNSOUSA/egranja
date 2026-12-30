package operacional

import (
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Estados do ciclo do galpao (I1).
const (
	CicloAlojado = "alojado"
	CicloSaida   = "saida"
	CicloLimpeza = "limpeza"
	CicloVazio   = "vazio"
	CicloPronto  = "pronto"
)

// VazioPadraoDias e o padrao do vazio sanitario. A VALIDAR PELO VETERINARIO:
// e ponto de partida configuravel por granja, nunca recomendacao sanitaria.
const VazioPadraoDias = 14

// CodeVazioEmAndamento: criar lote antes do fim do vazio sem justificativa.
const CodeVazioEmAndamento = "VAZIO_SANITARIO_EM_ANDAMENTO"

// CicloEntrada sao os fatos de que o estado depende.
type CicloEntrada struct {
	HaLoteAtivo   bool
	SaidaEm       *time.Time // data de finalizacao do ultimo lote
	LimpezaEm     *time.Time // ultima limpeza depois da saida
	DesinfeccaoEm *time.Time // ultima desinfeccao depois da saida
	VazioDias     int
	Referencia    time.Time // "hoje", ou a data de alojamento pretendida
}

// Ciclo e o estado calculado do galpao.
type Ciclo struct {
	Estado         string       `json:"estado"`
	SaidaEm        *string      `json:"saida_em,omitempty"`
	LimpezaEm      *string      `json:"limpeza_em,omitempty"`
	DesinfeccaoEm  *string      `json:"desinfeccao_em,omitempty"`
	VazioDiasMin   int          `json:"vazio_dias_minimos"`
	VazioFimPrev   *string      `json:"vazio_fim_previsto,omitempty"`
	DiasRestantes  int          `json:"dias_restantes"`
	PodeAlojar     bool         `json:"pode_alojar"`
	Iniciado       bool         `json:"ciclo_iniciado"`
	Motivo         string       `json:"motivo,omitempty"`
	AValidar       bool         `json:"limiares_a_validar_pelo_veterinario"`
	LimiaresVersao string       `json:"limiares_versao"`
	Etapas         []CicloEtapa `json:"etapas,omitempty"`
}

func fmtDia(t *time.Time) *string {
	if t == nil {
		return nil
	}
	s := t.UTC().Format(layoutData)
	return &s
}

// CalcularCiclo e a regra pura do estado do galpao.
func CalcularCiclo(in CicloEntrada) Ciclo {
	c := Ciclo{VazioDiasMin: in.VazioDias, AValidar: true, LimiaresVersao: LimiaresVersao,
		SaidaEm: fmtDia(in.SaidaEm), LimpezaEm: fmtDia(in.LimpezaEm), DesinfeccaoEm: fmtDia(in.DesinfeccaoEm)}
	ref := diaUTC(in.Referencia)
	switch {
	case in.HaLoteAtivo:
		c.Estado = CicloAlojado
		c.Motivo = "O galpão está com lote alojado. O próximo só depois da saída, da limpeza e do vazio sanitário."
	case in.SaidaEm == nil:
		c.Estado, c.PodeAlojar = CicloPronto, true // galpao novo, sem lote anterior
	case in.DesinfeccaoEm != nil:
		c.Iniciado = true
		fim := diaUTC(*in.DesinfeccaoEm).AddDate(0, 0, in.VazioDias)
		c.VazioFimPrev = fmtDia(&fim)
		if ref.Before(fim) {
			c.Estado = CicloVazio
			c.DiasRestantes = int(fim.Sub(ref).Hours() / 24)
			c.Motivo = "Vazio sanitário em andamento até " + fim.Format("02/01/2006") + " (mínimo a validar pelo veterinário)."
		} else {
			c.Estado, c.PodeAlojar = CicloPronto, true
		}
	case in.LimpezaEm != nil:
		c.Estado, c.Iniciado = CicloLimpeza, true
		c.Motivo = "Falta registrar a desinfecção depois da limpeza."
	default:
		c.Estado = CicloSaida
		c.Motivo = "O lote saiu e a limpeza e a desinfecção do galpão ainda não foram registradas."
	}
	return c
}

// CicloEtapa e uma etapa registrada (limpeza, desinfeccao ou override).
type CicloEtapa struct {
	ID            uuid.UUID  `gorm:"primaryKey" json:"id"`
	GalpaoID      uuid.UUID  `json:"galpao_id"`
	LoteID        *uuid.UUID `json:"lote_id,omitempty"`
	Etapa         string     `json:"etapa"`
	Alvo          string     `json:"alvo"` // galpao, silo ou caixa_agua (D125)
	Data          time.Time  `gorm:"type:date" json:"data"`
	Produto       *string    `json:"produto,omitempty"`
	Observacao    *string    `json:"observacao,omitempty"`
	ResponsavelID *uuid.UUID `json:"responsavel_id,omitempty"`
	CreatedAt     time.Time  `json:"created_at"`
}

// TableName da etapa.
func (CicloEtapa) TableName() string { return "galpao_ciclo_etapas" }

// EstadoDoGalpao carrega os fatos do banco e calcula o ciclo para a data de referencia.
func EstadoDoGalpao(db *gorm.DB, galpaoID uuid.UUID, referencia time.Time) (*Ciclo, error) {
	var f struct {
		Dias int
		N    int
	}
	if err := db.Raw(`SELECT g.vazio_sanitario_dias AS dias,
	        (SELECT count(*) FROM lotes l WHERE l.galpao_id = p.id AND l.status = 'ativo' AND l.deleted_at IS NULL) AS n
	   FROM galpaos p JOIN granjas g ON g.id = p.granja_id WHERE p.id = ?`, galpaoID).Scan(&f).Error; err != nil {
		return nil, err
	}
	in := CicloEntrada{HaLoteAtivo: f.N > 0, VazioDias: f.Dias, Referencia: referencia}
	var saida []time.Time
	var loteSaida []uuid.UUID
	rows, err := db.Raw(`SELECT data_finalizacao, id FROM lotes WHERE galpao_id = ? AND status = 'finalizado' AND data_finalizacao IS NOT NULL
	   AND deleted_at IS NULL ORDER BY data_finalizacao DESC, updated_at DESC LIMIT 1`, galpaoID).Rows()
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		var d time.Time
		var id uuid.UUID
		if err := rows.Scan(&d, &id); err != nil {
			rows.Close()
			return nil, err
		}
		saida, loteSaida = append(saida, d), append(loteSaida, id)
	}
	rows.Close()
	var etapas []CicloEtapa
	if len(saida) > 0 {
		d := diaUTC(saida[0])
		in.SaidaEm = &d
		if err := db.Where("galpao_id = ? AND data >= ? AND deleted_at IS NULL", galpaoID, d).
			Order("data DESC, created_at DESC").Find(&etapas).Error; err != nil {
			return nil, err
		}
		for _, e := range etapas {
			dd := diaUTC(e.Data)
			if e.Etapa == "limpeza" && in.LimpezaEm == nil {
				in.LimpezaEm = &dd
			}
			if e.Etapa == "desinfeccao" && (e.Alvo == "" || e.Alvo == "galpao") && in.DesinfeccaoEm == nil {
				in.DesinfeccaoEm = &dd
			}
		}
	}
	_ = loteSaida
	c := CalcularCiclo(in)
	c.Etapas = etapas
	return &c, nil
}

// VerificarVazio e a regra de criacao de lote (I1): bloqueia alojar antes do
// fim do vazio quando o ciclo foi iniciado, exceto com justificativa (>= 10
// caracteres), que fica registrada como etapa override_vazio.
func VerificarVazio(db *gorm.DB, galpaoID uuid.UUID, dataAlojamento time.Time, justificativa *string, userID uuid.UUID) error {
	c, err := EstadoDoGalpao(db, galpaoID, dataAlojamento)
	if err != nil {
		return err
	}
	if c.PodeAlojar || !c.Iniciado {
		return nil
	}
	j := ""
	if justificativa != nil {
		j = strings.TrimSpace(*justificativa)
	}
	if len([]rune(j)) < 10 {
		en := negocio(http.StatusConflict, CodeVazioEmAndamento, c.Motivo+" Informe a justificativa (minimo 10 caracteres) para alojar mesmo assim.")
		en.Details = map[string]interface{}{"estado": c.Estado, "vazio_fim_previsto": c.VazioFimPrev, "dias_restantes": c.DiasRestantes}
		return en
	}
	return db.Create(&CicloEtapa{ID: uuid.New(), GalpaoID: galpaoID, Etapa: "override_vazio", Alvo: "galpao",
		Data: diaUTC(dataAlojamento), Observacao: &j, ResponsavelID: &userID}).Error
}

// ErroParaResposta devolve o erro de negocio (status, codigo, mensagem) para
// handlers fora do pacote.
func ErroParaResposta(err error) (status int, code, msg string, details map[string]interface{}, ok bool) {
	if en, isEn := err.(*erroNegocio); isEn {
		return en.Status, en.Code, en.Message, en.Details, true
	}
	return 0, "", "", nil, false
}

// CicloGalpao: GET /galpoes/:id/ciclo
func (a *API) CicloGalpao(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	ciclo, err := EstadoDoGalpao(a.DB, g.ID, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, ciclo)
}

// EtapaInput e o corpo de POST /galpoes/:id/ciclo/etapas.
type EtapaInput struct {
	ID    *uuid.UUID `json:"id"`
	Etapa string     `json:"etapa" validate:"required,oneof=limpeza desinfeccao"`
	// Alvo da desinfeccao (D125): galpao (padrao), silo ou caixa_agua. So o
	// galpao conta para o vazio sanitario.
	Alvo       string  `json:"alvo" validate:"omitempty,oneof=galpao silo caixa_agua"`
	Data       string  `json:"data"`
	Produto    *string `json:"produto" validate:"omitempty,max=120"`
	Observacao *string `json:"observacao" validate:"omitempty,max=2000"`
}

// RegistrarEtapa: POST /galpoes/:id/ciclo/etapas
func (a *API) RegistrarEtapa(c *gin.Context) {
	g, ok := authz.GalpaoFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in EtapaInput
	if !bind(c, &in) {
		return
	}
	hoje := diaUTC(a.Now())
	data := hoje
	if in.Data != "" {
		d, err := parseData("data", in.Data)
		if err != nil {
			a.responderErro(c, err)
			return
		}
		data = d
	}
	if data.After(hoje.AddDate(0, 0, 1)) {
		a.responderErro(c, invalido("A data da etapa nao pode estar no futuro."))
		return
	}
	ciclo, err := EstadoDoGalpao(a.DB, g.ID, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	if ciclo.Estado == CicloAlojado {
		a.responderErro(c, negocio(http.StatusConflict, "GALPAO_ALOJADO", "O galpao tem lote ativo: a limpeza e a desinfeccao so entram depois da saida do lote."))
		return
	}
	if ciclo.SaidaEm == nil {
		a.responderErro(c, negocio(http.StatusConflict, "SEM_LOTE_ANTERIOR", "O galpao ainda nao teve lote finalizado."))
		return
	}
	if saida, _ := time.Parse(layoutData, *ciclo.SaidaEm); data.Before(saida) {
		a.responderErro(c, invalido("A etapa nao pode ser anterior a saida do lote ("+*ciclo.SaidaEm+")."))
		return
	}
	uid := usuario(c)
	alvo := in.Alvo
	if alvo == "" || in.Etapa == "limpeza" {
		alvo = "galpao"
	}
	e := CicloEtapa{ID: idOuNovo(in.ID), GalpaoID: g.ID, Etapa: in.Etapa, Alvo: alvo, Data: data, Produto: in.Produto,
		Observacao: in.Observacao, ResponsavelID: &uid}
	if err := a.DB.Create(&e).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	novo, err := EstadoDoGalpao(a.DB, g.ID, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, gin.H{"etapa": e, "ciclo": novo})
}

// ConfigVazio: PATCH /granjas/:id/vazio-sanitario
func (a *API) ConfigVazio(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in struct {
		Dias int `json:"dias" validate:"gte=0,lte=60"`
	}
	if !bind(c, &in) {
		return
	}
	if err := a.DB.Exec(`UPDATE granjas SET vazio_sanitario_dias = ? WHERE id = ?`, in.Dias, g.ID).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"vazio_sanitario_dias": in.Dias, "limiares_a_validar_pelo_veterinario": true})
}
