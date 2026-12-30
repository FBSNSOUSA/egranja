package operacional

import (
	"math"
	"net/http"
	"sort"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Ficha do lote, pagina 3 (Onda B2): produtos quimicos (D122), acoes de
// ambiencia por equipamento (D124), medicamentos no sync (D121), o grafico de
// ambiente sobre a faixa de conforto (D123) e o intervalo entre lotes (D125).

// Entidades da Onda B2 no protocolo de sync (docs/sync.md).
const (
	SyncMedicamento    = "medicamento"
	SyncProdutoQuimico = "produto_quimico"
	SyncAcaoAmbiente   = "acao_ambiente"
)

// ── Produtos quimicos (D122) ────────────────────────────────────────────

// ProdutoQuimico e um produto quimico usado no lote (desinfetante, detergente...).
type ProdutoQuimico struct {
	ID            uuid.UUID      `gorm:"primaryKey" json:"id"`
	LoteID        uuid.UUID      `json:"lote_id"`
	Data          time.Time      `gorm:"type:date" json:"data"`
	Produto       string         `json:"produto"`
	Quantidade    *float64       `json:"quantidade,omitempty"`
	Unidade       *string        `json:"unidade,omitempty"`
	Partida       *string        `json:"partida,omitempty"`
	Diluicao      *string        `json:"diluicao,omitempty"`
	Finalidade    string         `json:"finalidade"`
	Responsavel   *string        `json:"responsavel,omitempty"`
	ResponsavelID *uuid.UUID     `json:"responsavel_id,omitempty"`
	Observacao    *string        `json:"observacao,omitempty"`
	CreatedAt     time.Time      `json:"created_at"`
	UpdatedAt     time.Time      `json:"updated_at"`
	DeletedAt     gorm.DeletedAt `json:"-"`
	OpID          *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (ProdutoQuimico) TableName() string { return "produtos_quimicos" }

// ProdutoQuimicoInput e o corpo de POST /lotes/:id/produtos-quimicos e o payload do sync.
type ProdutoQuimicoInput struct {
	ID          *uuid.UUID `json:"id"`
	Data        string     `json:"data" validate:"required"`
	Produto     string     `json:"produto" validate:"required,max=120"`
	Quantidade  *float64   `json:"quantidade" validate:"omitempty,gt=0,lte=1000000"`
	Unidade     *string    `json:"unidade" validate:"omitempty,oneof=kg g L mL un"`
	Partida     *string    `json:"partida" validate:"omitempty,max=60"`
	Diluicao    *string    `json:"diluicao" validate:"omitempty,max=60"`
	Finalidade  string     `json:"finalidade" validate:"omitempty,oneof=desinfeccao limpeza tratamento_agua controle_pragas cama outro"`
	Responsavel *string    `json:"responsavel" validate:"omitempty,max=120"`
	Observacao  *string    `json:"observacao" validate:"omitempty,max=2000"`
}

// GravarProdutoQuimico grava (ou edita) o produto. A data vai do dia do
// alojamento menos 30 dias (preparo do galpao) ate hoje + 1.
func GravarProdutoQuimico(tx *gorm.DB, lote *model.Lote, userID *uuid.UUID, in ProdutoQuimicoInput, id uuid.UUID, opID *uuid.UUID, exists bool, agora time.Time) (*ProdutoQuimico, error) {
	data, err := parseData("data", in.Data)
	if err != nil {
		return nil, err
	}
	if !lote.IsAtivo() {
		return nil, negocio(http.StatusConflict, "LOTE_FINALIZADO", "Lote finalizado: os registros são somente leitura.")
	}
	if data.Before(diaUTC(lote.DataAlojamento).AddDate(0, 0, -30)) || data.After(diaUTC(agora).AddDate(0, 0, 1)) {
		return nil, invalido("A data deve estar entre 30 dias antes do alojamento e hoje.")
	}
	if in.Quantidade != nil && limpar(in.Unidade) == nil {
		return nil, invalido("Informe a unidade da quantidade.")
	}
	fin := in.Finalidade
	if fin == "" {
		fin = "desinfeccao"
	}
	var qtd *float64
	if in.Quantidade != nil {
		q := math.Round(*in.Quantidade*1000) / 1000
		qtd = &q
	}
	p := ProdutoQuimico{ID: id, LoteID: lote.ID, Data: data, Produto: in.Produto, Quantidade: qtd, Unidade: limpar(in.Unidade),
		Partida: limpar(in.Partida), Diluicao: limpar(in.Diluicao), Finalidade: fin, Responsavel: limpar(in.Responsavel),
		ResponsavelID: userID, Observacao: limpar(in.Observacao), OpID: opID}
	if exists {
		err = tx.Exec(`UPDATE produtos_quimicos SET data = ?, produto = ?, quantidade = ?, unidade = ?, partida = ?, diluicao = ?,
		               finalidade = ?, responsavel = ?, observacao = ?, op_id = ? WHERE id = ?`,
			data, p.Produto, p.Quantidade, p.Unidade, p.Partida, p.Diluicao, p.Finalidade, p.Responsavel, p.Observacao, opID, id).Error
	} else {
		err = tx.Create(&p).Error
	}
	return &p, err
}

// ListarProdutosQuimicos: GET /lotes/:id/produtos-quimicos
func (a *API) ListarProdutosQuimicos(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	itens := []ProdutoQuimico{}
	if err := a.DB.Where("lote_id = ?", l.ID).Order("data, created_at").Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, itens)
}

// CriarProdutoQuimico: POST /lotes/:id/produtos-quimicos (acao Registro)
func (a *API) CriarProdutoQuimico(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in ProdutoQuimicoInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var p *ProdutoQuimico
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		p, err = GravarProdutoQuimico(tx, l, &uid, in, idOuNovo(in.ID), nil, false, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, p)
}

// excluirDoLote faz a exclusao logica (como o sync) de um registro do lote.
func (a *API) excluirDoLote(c *gin.Context, tabela, nome string) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	if !l.IsAtivo() {
		a.responderErro(c, negocio(http.StatusConflict, "LOTE_FINALIZADO", "Lote finalizado: os registros são somente leitura."))
		return
	}
	res := a.DB.Exec(`UPDATE `+tabela+` SET deleted_at = now() WHERE id = ? AND lote_id = ? AND deleted_at IS NULL`, c.Param("id"), l.ID)
	if res.Error != nil {
		a.responderErro(c, res.Error)
		return
	}
	if res.RowsAffected == 0 {
		a.responderErro(c, negocio(http.StatusNotFound, dto.CodeNotFound, nome+" não encontrado."))
		return
	}
	c.Status(http.StatusNoContent)
}

// ExcluirProdutoQuimico: DELETE /produtos-quimicos/:id
func (a *API) ExcluirProdutoQuimico(c *gin.Context) {
	a.excluirDoLote(c, "produtos_quimicos", "Produto químico")
}

// ── Acoes de ambiencia (D124) ───────────────────────────────────────────

// AcaoAmbiente e o "X" da grade dia x equipamento da ficha.
type AcaoAmbiente struct {
	ID            uuid.UUID      `gorm:"primaryKey" json:"id"`
	LoteID        uuid.UUID      `json:"lote_id"`
	Data          time.Time      `gorm:"type:date" json:"data"`
	Equipamento   string         `json:"equipamento"`
	Motivo        *string        `json:"motivo,omitempty"`
	Observacao    *string        `json:"observacao,omitempty"`
	ResponsavelID *uuid.UUID     `json:"responsavel_id,omitempty"`
	CreatedAt     time.Time      `json:"created_at"`
	UpdatedAt     time.Time      `json:"updated_at"`
	DeletedAt     gorm.DeletedAt `json:"-"`
	OpID          *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (AcaoAmbiente) TableName() string { return "acoes_ambiente" }

// AcaoAmbienteInput e o corpo de POST /lotes/:id/ambiente/acoes e o payload do sync.
type AcaoAmbienteInput struct {
	ID          *uuid.UUID `json:"id"`
	Data        string     `json:"data" validate:"required"`
	Equipamento string     `json:"equipamento" validate:"required,oneof=exaustor nebulizador ventilador cortina aquecedor"`
	Motivo      *string    `json:"motivo" validate:"omitempty,oneof=temperatura_alta temperatura_baixa umidade_alta umidade_baixa outro"`
	Observacao  *string    `json:"observacao" validate:"omitempty,max=2000"`
}

// GravarAcaoAmbiente grava (ou edita) a acao. A data valida e a do lote.
func GravarAcaoAmbiente(tx *gorm.DB, lote *model.Lote, userID *uuid.UUID, in AcaoAmbienteInput, data time.Time, id uuid.UUID, opID *uuid.UUID, exists bool) (*AcaoAmbiente, error) {
	ac := AcaoAmbiente{ID: id, LoteID: lote.ID, Data: data, Equipamento: in.Equipamento, Motivo: in.Motivo,
		Observacao: limpar(in.Observacao), ResponsavelID: userID, OpID: opID}
	var err error
	if exists {
		err = tx.Exec(`UPDATE acoes_ambiente SET data = ?, equipamento = ?, motivo = ?, observacao = ?, op_id = ? WHERE id = ?`,
			data, ac.Equipamento, ac.Motivo, ac.Observacao, opID, id).Error
	} else {
		err = tx.Create(&ac).Error
	}
	return &ac, err
}

// CriarAcaoAmbiente: POST /lotes/:id/ambiente/acoes (acao Registro)
func (a *API) CriarAcaoAmbiente(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in AcaoAmbienteInput
	if !bind(c, &in) {
		return
	}
	data, err := parseData("data", in.Data)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	if a.Indicadores != nil {
		if err := a.Indicadores.ValidarRegistro(l, data); err != nil {
			a.responderErro(c, dominioParaNegocio(err))
			return
		}
	}
	uid := usuario(c)
	var ac *AcaoAmbiente
	err = a.DB.Transaction(func(tx *gorm.DB) (err error) {
		ac, err = GravarAcaoAmbiente(tx, l, &uid, in, data, idOuNovo(in.ID), nil, false)
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, ac)
}

// ExcluirAcaoAmbiente: DELETE /acoes-ambiente/:id
func (a *API) ExcluirAcaoAmbiente(c *gin.Context) {
	a.excluirDoLote(c, "acoes_ambiente", "Ação")
}

// ── Grafico de ambiente sobre a faixa de conforto (D123) ────────────────

// DiaAmbiente e um dia do grafico (0 = alojamento).
type DiaAmbiente struct {
	Dia       int       `json:"dia"`
	Data      string    `json:"data"`
	FaixaMin  float64   `json:"faixa_min"`
	FaixaMax  float64   `json:"faixa_max"`
	TempMin   *float64  `json:"temp_min"`
	TempMax   *float64  `json:"temp_max"`
	UmidMin   *float64  `json:"umid_min"`
	UmidMax   *float64  `json:"umid_max"`
	Fonte     string    `json:"fonte,omitempty"`    // manual | iot
	IoTTemp   []float64 `json:"iot_temp,omitempty"` // [min, max] do IoT no dia
	IoTUmid   []float64 `json:"iot_umid,omitempty"`
	Desvio    string    `json:"desvio_temperatura,omitempty"` // acima | abaixo
	DesvioUR  string    `json:"desvio_umidade,omitempty"`     // alta | baixa
	Acoes     []string  `json:"acoes"`
	Sugestoes []string  `json:"sugestoes"`
}

// Ambiente e a resposta de GET /lotes/:id/ambiente.
type Ambiente struct {
	Versao        string        `json:"faixa_versao"`
	AValidar      bool          `json:"limiares_a_validar_pelo_veterinario"`
	URReferencia  float64       `json:"ur_referencia"`
	URMin         float64       `json:"ur_min_aceitavel"`
	URMax         float64       `json:"ur_max_aceitavel"`
	Equipamentos  []string      `json:"equipamentos"`
	Dias          []DiaAmbiente `json:"dias"`
	DiasForaFaixa int           `json:"dias_fora_da_faixa"`
}

func arred1(v float64) float64 { return math.Round(v*10) / 10 }

// MontarAmbiente monta os dias 0..56 (ou ate a idade atual, se maior) com o
// registro manual do dia; sem registro manual, usa o minimo e o maximo do
// IoT do galpao no dia (fuso da granja).
func MontarAmbiente(db *gorm.DB, lote *model.Lote) (*Ambiente, error) {
	var tz string
	if err := db.Raw(`SELECT gr.timezone FROM galpaos ga JOIN granjas gr ON gr.id = ga.granja_id WHERE ga.id = ?`, lote.GalpaoID).Row().Scan(&tz); err != nil {
		return nil, err
	}
	loc := model.LocationOrDefault(tz)
	aloj := diaUTC(lote.DataAlojamento)
	ultimo := 56
	var manual []struct {
		Data                   time.Time
		TMin, TMax, UMin, UMax *float64
	}
	if err := db.Raw(`SELECT data, min(temperatura_min) AS t_min, max(temperatura_max) AS t_max,
	                         min(umidade_min) AS u_min, max(umidade_max) AS u_max
	                    FROM registros_ambientais WHERE lote_id = ? AND deleted_at IS NULL GROUP BY data`, lote.ID).Scan(&manual).Error; err != nil {
		return nil, err
	}
	var iot []struct {
		Dia        time.Time
		SensorTipo string
		Minimo     float64
		Maximo     float64
	}
	if err := db.Raw(`SELECT (hora AT TIME ZONE ?)::date AS dia, sensor_tipo, min(minimo) AS minimo, max(maximo) AS maximo
	                    FROM iot_agregados_hora
	                   WHERE galpao_id = ? AND sensor_tipo IN ('temperatura', 'umidade')
	                     AND hora >= ? AND hora < ?
	                   GROUP BY 1, 2`, loc.String(), lote.GalpaoID, aloj.Add(-24*time.Hour), aloj.AddDate(0, 0, 90)).Scan(&iot).Error; err != nil {
		return nil, err
	}
	var acoes []struct {
		Data        time.Time
		Equipamento string
	}
	if err := db.Raw(`SELECT DISTINCT data, equipamento FROM acoes_ambiente WHERE lote_id = ? AND deleted_at IS NULL`, lote.ID).Scan(&acoes).Error; err != nil {
		return nil, err
	}
	idade := func(d time.Time) int { return int(diaUTC(d).Sub(aloj).Hours() / 24) }
	for _, m := range manual {
		if i := idade(m.Data); i > ultimo && i <= 90 {
			ultimo = i
		}
	}
	dias := make([]DiaAmbiente, ultimo+1)
	for i := range dias {
		fmin, fmax := service.FaixaConforto(i)
		dias[i] = DiaAmbiente{Dia: i, Data: aloj.AddDate(0, 0, i).Format(layoutData), FaixaMin: fmin, FaixaMax: fmax,
			Acoes: []string{}, Sugestoes: []string{}}
	}
	for _, m := range manual {
		i := idade(m.Data)
		if i < 0 || i > ultimo {
			continue
		}
		d := &dias[i]
		d.TempMin, d.TempMax, d.UmidMin, d.UmidMax, d.Fonte = m.TMin, m.TMax, m.UMin, m.UMax, "manual"
	}
	for _, r := range iot {
		i := idade(r.Dia)
		if i < 0 || i > ultimo {
			continue
		}
		d := &dias[i]
		par := []float64{arred1(r.Minimo), arred1(r.Maximo)}
		if r.SensorTipo == "temperatura" {
			d.IoTTemp = par
		} else {
			d.IoTUmid = par
		}
	}
	for _, ac := range acoes {
		if i := idade(ac.Data); i >= 0 && i <= ultimo {
			dias[i].Acoes = append(dias[i].Acoes, ac.Equipamento)
		}
	}
	out := &Ambiente{Versao: service.ConfortoVersao, AValidar: true, URReferencia: service.URReferencia,
		URMin: service.URMinAceitavel, URMax: service.URMaxAceitavel, Equipamentos: service.EquipamentosAmbiente}
	for i := range dias {
		d := &dias[i]
		if d.Fonte == "" && (d.IoTTemp != nil || d.IoTUmid != nil) {
			d.Fonte = "iot"
			if d.IoTTemp != nil {
				d.TempMin, d.TempMax = &d.IoTTemp[0], &d.IoTTemp[1]
			}
			if d.IoTUmid != nil {
				d.UmidMin, d.UmidMax = &d.IoTUmid[0], &d.IoTUmid[1]
			}
		}
		sort.Strings(d.Acoes)
		d.Desvio = service.DesvioAmbiente(d.Dia, d.TempMin, d.TempMax)
		d.DesvioUR = service.DesvioUmidade(d.UmidMin, d.UmidMax)
		d.Sugestoes = service.SugerirAcoes(d.Desvio, d.DesvioUR)
		if d.Desvio != "" {
			out.DiasForaFaixa++
		}
	}
	out.Dias = dias
	return out, nil
}

// AmbienteHTTP: GET /lotes/:id/ambiente
func (a *API) AmbienteHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	amb, err := MontarAmbiente(a.DB, l)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, amb)
}

// ── Intervalo entre lotes (D125) ────────────────────────────────────────

// IntervaloLotes e o bloco "Limpeza e desinfeccao durante o intervalo" da ficha.
type IntervaloLotes struct {
	LoteAnteriorID       *uuid.UUID `json:"lote_anterior_id,omitempty"`
	Inicio               *string    `json:"inicio,omitempty"` // saida do lote anterior
	Fim                  string     `json:"fim"`              // alojamento deste lote
	Dias                 *int       `json:"dias,omitempty"`
	LimpezaGalpao        *string    `json:"limpeza_galpao,omitempty"`
	DesinfeccaoGalpao    *string    `json:"desinfeccao_galpao,omitempty"`
	DesinfeccaoSilo      *string    `json:"desinfeccao_silo,omitempty"`
	DesinfeccaoCaixaAgua *string    `json:"desinfeccao_caixa_agua,omitempty"`
	// CaixaAguaFonte: ciclo (etapa do galpao) ou higienizacao (limpeza da caixa).
	CaixaAguaFonte string   `json:"caixa_agua_fonte,omitempty"`
	Pendentes      []string `json:"pendentes"`
	Produtos       []string `json:"produtos"`
}

// JanelaSemLoteAnterior: sem lote anterior no galpao, o intervalo olha os
// 60 dias antes do alojamento.
const JanelaSemLoteAnterior = 60

// MontarIntervalo junta o que foi feito no galpao entre a saida do lote
// anterior e o alojamento deste: limpeza, desinfeccao do galpao, do silo e da
// caixa d'agua (etapa do ciclo ou higienizacao da caixa, a mais recente).
func MontarIntervalo(db *gorm.DB, lote *model.Lote) (*IntervaloLotes, error) {
	aloj := diaUTC(lote.DataAlojamento)
	out := &IntervaloLotes{Fim: aloj.Format(layoutData), Pendentes: []string{}, Produtos: []string{}}
	var ant []struct {
		ID              uuid.UUID
		DataFinalizacao time.Time
	}
	if err := db.Raw(`SELECT id, data_finalizacao FROM lotes WHERE galpao_id = ? AND id <> ? AND deleted_at IS NULL
	                     AND data_finalizacao IS NOT NULL AND data_finalizacao <= ?
	                   ORDER BY data_finalizacao DESC LIMIT 1`, lote.GalpaoID, lote.ID, aloj).Scan(&ant).Error; err != nil {
		return nil, err
	}
	inicio := aloj.AddDate(0, 0, -JanelaSemLoteAnterior)
	if len(ant) == 1 {
		inicio = diaUTC(ant[0].DataFinalizacao)
		id := ant[0].ID
		s := inicio.Format(layoutData)
		dias := int(aloj.Sub(inicio).Hours() / 24)
		out.LoteAnteriorID, out.Inicio, out.Dias = &id, &s, &dias
	}
	var etapas []struct {
		Etapa   string
		Alvo    string
		Data    time.Time
		Produto *string
	}
	if err := db.Raw(`SELECT etapa, alvo, data, produto FROM galpao_ciclo_etapas
	                   WHERE galpao_id = ? AND deleted_at IS NULL AND etapa IN ('limpeza', 'desinfeccao')
	                     AND data >= ? AND data <= ? ORDER BY data, created_at`, lote.GalpaoID, inicio, aloj).Scan(&etapas).Error; err != nil {
		return nil, err
	}
	fmtp := func(t time.Time) *string { s := t.Format(layoutData); return &s }
	produtos := map[string]bool{}
	for _, e := range etapas {
		switch {
		case e.Etapa == "limpeza":
			out.LimpezaGalpao = fmtp(e.Data)
		case e.Alvo == "silo":
			out.DesinfeccaoSilo = fmtp(e.Data)
		case e.Alvo == "caixa_agua":
			out.DesinfeccaoCaixaAgua, out.CaixaAguaFonte = fmtp(e.Data), "ciclo"
		default:
			out.DesinfeccaoGalpao = fmtp(e.Data)
		}
		if e.Produto != nil && *e.Produto != "" {
			produtos[*e.Produto] = true
		}
	}
	var hig []struct {
		Data    time.Time
		Produto string
	}
	if err := db.Raw(`SELECT data, produto FROM higienizacoes_caixa WHERE galpao_id = ? AND deleted_at IS NULL
	                     AND data >= ? AND data <= ? ORDER BY data DESC, created_at DESC LIMIT 1`, lote.GalpaoID, inicio, aloj).Scan(&hig).Error; err != nil {
		return nil, err
	}
	if len(hig) == 1 && (out.DesinfeccaoCaixaAgua == nil || hig[0].Data.Format(layoutData) > *out.DesinfeccaoCaixaAgua) {
		out.DesinfeccaoCaixaAgua, out.CaixaAguaFonte = fmtp(hig[0].Data), "higienizacao"
		produtos[hig[0].Produto] = true
	}
	for p := range produtos {
		out.Produtos = append(out.Produtos, p)
	}
	sort.Strings(out.Produtos)
	for _, x := range []struct {
		v    *string
		nome string
	}{{out.DesinfeccaoGalpao, "galpao"}, {out.DesinfeccaoSilo, "silo"}, {out.DesinfeccaoCaixaAgua, "caixa_agua"}} {
		if x.v == nil {
			out.Pendentes = append(out.Pendentes, x.nome)
		}
	}
	return out, nil
}

// IntervaloHTTP: GET /lotes/:id/intervalo
func (a *API) IntervaloHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	iv, err := MontarIntervalo(a.DB, l)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, iv)
}

// ── Sync ────────────────────────────────────────────────────────────────

// registrarSyncFichaB2 liga medicamentos, produtos quimicos e acoes de
// ambiencia ao sync. Todos sao registro de campo (o operador tambem grava).
func registrarSyncFichaB2(reg func(service.SyncEntity)) {
	reg(service.SyncEntity{
		Name: SyncMedicamento, Table: "medicamentos", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in sanidade.MedicamentoInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			if a.Lote != nil && !a.Lote.IsAtivo() {
				return a.Reject("LOTE_FINALIZADO", "Lote finalizado: os registros são somente leitura.")
			}
			m, err := sanidade.NormalizarMedicamento(a.Tx, a.ParentID, in)
			if err != nil {
				if ve, ok := err.(*sanidade.ValidacaoError); ok {
					return a.Reject("VALIDATION_ERROR", ve.Mensagem)
				}
				return err
			}
			uid := a.UserID
			if err := sanidade.GravarMedicamento(a.Tx, m, a.ID, &a.OpID, &uid, a.Exists); err != nil {
				return err
			}
			if !a.Exists {
				a.Event(a.ParentID, "medicamento", sanidade.EventoMedicamento(m))
			}
			return nil
		},
	})
	reg(service.SyncEntity{
		Name: SyncProdutoQuimico, Table: "produtos_quimicos", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in ProdutoQuimicoInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			uid := a.UserID
			_, err := GravarProdutoQuimico(a.Tx, a.Lote, &uid, in, a.ID, &a.OpID, a.Exists, time.Now())
			return paraRejeicao(a, err)
		},
	})
	reg(service.SyncEntity{
		Name: SyncAcaoAmbiente, Table: "acoes_ambiente", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in AcaoAmbienteInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			data, err := parseData("data", in.Data)
			if err != nil {
				return paraRejeicao(a, err)
			}
			if err := a.ValidarRegistro(data); err != nil {
				return err
			}
			uid := a.UserID
			_, err = GravarAcaoAmbiente(a.Tx, a.Lote, &uid, in, data, a.ID, &a.OpID, a.Exists)
			return err
		},
	})
}
