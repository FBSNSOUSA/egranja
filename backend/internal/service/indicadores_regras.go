package service

import (
	"fmt"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"gorm.io/gorm"
)

// ErroDominio e uma violacao de regra de negocio, ja com o status HTTP e o
// codigo do formato de erro padrao.
type ErroDominio struct {
	Status  int
	Code    string
	Message string
	Details map[string]interface{}
}

func (e *ErroDominio) Error() string { return e.Code + ": " + e.Message }

// Codigos de erro de dominio.
const (
	CodeLoteFinalizado     = "LOTE_FINALIZADO"
	CodeDataForaDoLote     = "DATA_FORA_DO_LOTE"
	CodeMortalidadeExcede  = "MORTALIDADE_EXCEDE_AVES_VIVAS"
	CodeEntreguesExcede    = "AVES_ENTREGUES_EXCEDE_VIVAS"
	CodeLoteEmCarencia     = "LOTE_EM_CARENCIA"
	CodePesagemInvalida    = "PESAGEM_INVALIDA"
	CodeCausaInvalida      = "CAUSA_MORTALIDADE_INVALIDA"
	CodeFusoInvalido       = "FUSO_INVALIDO"
	CodeDataFormatoInvalid = "DATA_INVALIDA"
)

func erroDominio(status int, code, msg string, details map[string]interface{}) *ErroDominio {
	return &ErroDominio{Status: status, Code: code, Message: msg, Details: details}
}

// ValidarRegistro aplica as regras comuns a todo registro diario (DOM-016):
// lote ativo (finalizado e somente leitura, §4.6) e data entre o alojamento e
// hoje no fuso da granja (D27).
func (s *IndicadoresService) ValidarRegistro(lote *model.Lote, data time.Time) error {
	if !lote.IsAtivo() {
		return erroDominio(http.StatusConflict, CodeLoteFinalizado,
			"Lote finalizado: os registros sao somente leitura.", nil)
	}
	hoje, _ := s.HojeDoLote(lote)
	if data.Before(lote.DataAlojamento) || data.After(hoje) {
		return erroDominio(http.StatusUnprocessableEntity, CodeDataForaDoLote,
			fmt.Sprintf("A data deve estar entre o alojamento (%s) e hoje (%s).",
				lote.DataAlojamento.Format("02/01/2006"), hoje.Format("02/01/2006")),
			map[string]interface{}{"data_minima": lote.DataAlojamento.Format("2006-01-02"), "data_maxima": hoje.Format("2006-01-02")})
	}
	return nil
}

// ValidarMortalidade acrescenta a regra "baixas nao passam das aves vivas".
func (s *IndicadoresService) ValidarMortalidade(lote *model.Lote, data time.Time, quantidade int) error {
	if err := s.ValidarRegistro(lote, data); err != nil {
		return err
	}
	var baixas int64
	if err := s.db.Raw(`SELECT COALESCE(SUM(quantidade), 0) FROM mortalidades WHERE lote_id = ?`, lote.ID).Scan(&baixas).Error; err != nil {
		return err
	}
	vivas := lote.Quantidade - int(baixas)
	if quantidade > vivas {
		return erroDominio(http.StatusUnprocessableEntity, CodeMortalidadeExcede,
			fmt.Sprintf("Quantidade maior que as aves vivas do lote (%d).", vivas),
			map[string]interface{}{"aves_vivas": vivas})
	}
	return nil
}

// PercentualBaixasDia devolve as baixas do dia sobre as aves vivas no inicio
// do dia (%), a mesma base do alerta de mortalidade diaria.
func (s *IndicadoresService) PercentualBaixasDia(lote *model.Lote, dia time.Time) (*float64, error) {
	var r struct {
		NoDia int
		Antes int
	}
	if err := s.db.Raw(`SELECT
			COALESCE(SUM(quantidade) FILTER (WHERE data = ?), 0) AS no_dia,
			COALESCE(SUM(quantidade) FILTER (WHERE data < ?), 0) AS antes
		FROM mortalidades WHERE lote_id = ?`, dia, dia, lote.ID).Scan(&r).Error; err != nil {
		return nil, err
	}
	vivas := lote.Quantidade - r.Antes
	if vivas <= 0 {
		return nil, nil
	}
	return ptr(roundTo(float64(r.NoDia)/float64(vivas)*100, 3)), nil
}

// ── Carencia de medicamentos (D26, DOM-013) ────────────────────────────

// MedicamentoCarencia e um tratamento com periodo de carencia.
type MedicamentoCarencia struct {
	Medicamento  string     `json:"medicamento"`
	DataInicio   time.Time  `json:"data_inicio"`
	DataFim      *time.Time `json:"data_fim,omitempty"`
	CarenciaDias int        `json:"periodo_carencia_dias"`
	// Liberacao = data_fim + carencia. Nil enquanto o tratamento nao terminou.
	Liberacao *time.Time `json:"liberacao,omitempty"`
}

// EmCarenciaEm diz se o tratamento ainda impede o abate na data: em
// tratamento (sem data de fim) com carencia, ou liberacao depois da data.
func (m MedicamentoCarencia) EmCarenciaEm(data time.Time) bool {
	if m.DataFim == nil {
		return m.CarenciaDias > 0
	}
	return m.Liberacao != nil && m.Liberacao.After(data)
}

// MedicamentosEmCarencia filtra os tratamentos em carencia na data.
func MedicamentosEmCarencia(meds []MedicamentoCarencia, data time.Time) []MedicamentoCarencia {
	var out []MedicamentoCarencia
	for _, m := range meds {
		if m.EmCarenciaEm(data) {
			out = append(out, m)
		}
	}
	return out
}

// medicamentos le os tratamentos do lote (somente leitura; a tabela e do
// modulo de sanidade).
func medicamentosDoLote(db *gorm.DB, loteID interface{}) ([]MedicamentoCarencia, error) {
	var rows []struct {
		Medicamento         string
		DataInicio          time.Time
		DataFim             *time.Time
		PeriodoCarenciaDias *int
	}
	if err := db.Raw(`SELECT medicamento, data_inicio, data_fim, periodo_carencia_dias
		FROM medicamentos WHERE lote_id = ? ORDER BY data_inicio`, loteID).Scan(&rows).Error; err != nil {
		return nil, err
	}
	out := make([]MedicamentoCarencia, 0, len(rows))
	for _, r := range rows {
		m := MedicamentoCarencia{Medicamento: r.Medicamento, DataInicio: r.DataInicio, DataFim: r.DataFim}
		if r.PeriodoCarenciaDias != nil {
			m.CarenciaDias = *r.PeriodoCarenciaDias
		}
		if r.DataFim != nil {
			lib := r.DataFim.AddDate(0, 0, m.CarenciaDias)
			m.Liberacao = &lib
		}
		out = append(out, m)
	}
	return out, nil
}
