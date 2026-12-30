package sanidade

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Auditor grava eventos na trilha de auditoria dentro da transacao do chamador
// (implementado por trilha.Service).
type Auditor interface {
	RegistrarEventoTx(tx *gorm.DB, loteID uuid.UUID, evento string, dados interface{}) error
}

// Service concentra as operacoes de sanidade que tocam o banco.
type Service struct {
	db     *gorm.DB
	audit  Auditor
	notif  Notificador
	logger *slog.Logger
	now    func() time.Time
}

// New cria o servico. notif pode ser nil (usa NotificadorLog).
func New(db *gorm.DB, audit Auditor, notif Notificador, logger *slog.Logger) *Service {
	if notif == nil {
		notif = NotificadorLog{Logger: logger}
	}
	return &Service{db: db, audit: audit, notif: notif, logger: logger, now: time.Now}
}

// Fuso padrao (D27). Sem tzdata no sistema, cai para UTC-3 fixo.
func fusoPadrao() *time.Location {
	if loc, err := time.LoadLocation("America/Sao_Paulo"); err == nil {
		return loc
	}
	return time.FixedZone("BRT", -3*3600)
}

// Hoje devolve a data de hoje no fuso padrao, como meia-noite UTC.
func Hoje(agora time.Time) time.Time {
	y, m, d := agora.In(fusoPadrao()).Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
}

// ── Vacinacao e medicamento (com trilha na mesma transacao) ──────────────

// RegistrarVacinacao grava a vacinacao, o evento da trilha e a baixa da vacina
// programada correspondente numa unica transacao: se a trilha falhar, nada
// e gravado (SEC-019 e: nunca ignorar erro).
func (s *Service) RegistrarVacinacao(ctx context.Context, v *model.Vacinacao) error {
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		// Grava e baixa a programada pendente mais proxima com o mesmo nome.
		if err := GravarVacinacao(tx, v, false); err != nil {
			return err
		}
		return s.audit.RegistrarEventoTx(tx, v.LoteID, "vacinacao", EventoVacinacao(v))
	})
}

// RegistrarMedicamento valida, grava o medicamento e o evento da trilha numa
// transacao (D121). Erros de validacao sao *ValidacaoError.
func (s *Service) RegistrarMedicamento(ctx context.Context, loteID uuid.UUID, in MedicamentoInput, userID *uuid.UUID) (*model.Medicamento, error) {
	var m *model.Medicamento
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var err error
		if m, err = NormalizarMedicamento(tx, loteID, in); err != nil {
			return err
		}
		if err := GravarMedicamento(tx, m, uuid.New(), nil, userID, false); err != nil {
			return err
		}
		return s.audit.RegistrarEventoTx(tx, m.LoteID, "medicamento", EventoMedicamento(m))
	})
	return m, err
}

// ErrNaoEncontrado: registro inexistente (ou de outro lote/granja).
var ErrNaoEncontrado = errors.New("registro nao encontrado")

// ── Biosseguridade ───────────────────────────────────────────────────────

// ChecklistBiosseguranca e uma aplicacao do checklist em uma granja.
type ChecklistBiosseguranca struct {
	ID            uuid.UUID       `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	GranjaID      uuid.UUID       `gorm:"type:uuid" json:"granja_id"`
	Data          time.Time       `gorm:"type:date" json:"data"`
	Itens         json.RawMessage `gorm:"type:jsonb" json:"itens"`
	Conformes     int             `json:"conformes"`
	Total         int             `json:"total"`
	Score         float64         `json:"score"`
	ResponsavelID uuid.UUID       `gorm:"type:uuid" json:"responsavel_id"`
	Observacao    *string         `json:"observacao,omitempty"`
	CreatedAt     time.Time       `json:"created_at"`
}

// TableName do checklist.
func (ChecklistBiosseguranca) TableName() string { return "biosseguranca_checklists" }
