package service

import (
	"fmt"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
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
	return s.ValidarMortalidadeEm(s.db, lote, data, quantidade, uuid.Nil)
}

// ValidarMortalidadeEm e ValidarMortalidade dentro de uma transacao (sync
// push, P2-B). ignorar e o registro em edicao, que sai da soma das baixas.
// Registros excluidos (tombstones, D30) nao contam.
func (s *IndicadoresService) ValidarMortalidadeEm(db *gorm.DB, lote *model.Lote, data time.Time, quantidade int, ignorar uuid.UUID) error {
	if err := s.ValidarRegistro(lote, data); err != nil {
		return err
	}
	vivas, err := AvesVivasEm(db, lote, ignorar)
	if err != nil {
		return err
	}
	if quantidade > vivas {
		return erroDominio(http.StatusUnprocessableEntity, CodeMortalidadeExcede,
			fmt.Sprintf("Quantidade maior que as aves vivas do lote (%d).", vivas),
			map[string]interface{}{"aves_vivas": vivas})
	}
	return nil
}

// AvesVivasEm: alojadas menos mortalidade/eliminacao e retiradas para
// consumo proprio (D113), sem o registro ignorar (edicao). Tombstones nao contam.
func AvesVivasEm(db *gorm.DB, lote *model.Lote, ignorar uuid.UUID) (int, error) {
	var saidas int64
	if err := db.Raw(`SELECT (SELECT COALESCE(SUM(quantidade), 0) FROM mortalidades WHERE lote_id = ? AND deleted_at IS NULL AND id <> ?)
		+ (SELECT COALESCE(SUM(quantidade), 0) FROM retiradas_aves WHERE lote_id = ? AND deleted_at IS NULL AND id <> ?)`,
		lote.ID, ignorar, lote.ID, ignorar).Row().Scan(&saidas); err != nil {
		return 0, err
	}
	return lote.Quantidade - int(saidas), nil
}

// ValidarRetiradaEm aplica a uma retirada de aves (D113) as regras do registro
// diario e "retiradas nao passam das aves vivas".
func (s *IndicadoresService) ValidarRetiradaEm(db *gorm.DB, lote *model.Lote, data time.Time, quantidade int, ignorar uuid.UUID) error {
	if err := s.ValidarRegistro(lote, data); err != nil {
		return err
	}
	vivas, err := AvesVivasEm(db, lote, ignorar)
	if err != nil {
		return err
	}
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
			COALESCE(SUM(quantidade) FILTER (WHERE data < ?), 0)
			  + (SELECT COALESCE(SUM(quantidade), 0) FROM retiradas_aves WHERE lote_id = ? AND data < ? AND deleted_at IS NULL) AS antes
		FROM mortalidades WHERE lote_id = ? AND deleted_at IS NULL`, dia, dia, lote.ID, dia, lote.ID).Scan(&r).Error; err != nil {
		return nil, err
	}
	vivas := lote.Quantidade - r.Antes
	if vivas <= 0 {
		return nil, nil
	}
	return ptr(roundTo(float64(r.NoDia)/float64(vivas)*100, 3)), nil
}
