package sanidade

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"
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
		if err := tx.Create(v).Error; err != nil {
			return err
		}
		// Baixa a programada pendente mais proxima com o mesmo nome.
		err := tx.Exec(`UPDATE vacinas_programadas SET status = 'aplicada', vacinacao_id = ?
		    WHERE id = (SELECT id FROM vacinas_programadas
		                 WHERE lote_id = ? AND status = 'pendente' AND lower(vacina) = lower(?)
		                 ORDER BY abs(data_prevista - ?::date) LIMIT 1)`,
			v.ID, v.LoteID, v.Vacina, v.Data).Error
		if err != nil {
			return err
		}
		return s.audit.RegistrarEventoTx(tx, v.LoteID, "vacinacao", map[string]interface{}{
			"vacinacao_id": v.ID.String(), "vacina": v.Vacina, "data": v.Data.Format("2006-01-02"),
		})
	})
}

// RegistrarMedicamento grava o medicamento e o evento da trilha numa transacao.
func (s *Service) RegistrarMedicamento(ctx context.Context, m *model.Medicamento) error {
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Create(m).Error; err != nil {
			return err
		}
		carencia := 0
		if m.PeriodoCarenciaDias != nil {
			carencia = *m.PeriodoCarenciaDias
		}
		return s.audit.RegistrarEventoTx(tx, m.LoteID, "medicamento", map[string]interface{}{
			"medicamento_id": m.ID.String(), "medicamento": m.Medicamento,
			"data_inicio": m.DataInicio.Format("2006-01-02"), "carencia_dias": carencia,
		})
	})
}

// ── GTA ──────────────────────────────────────────────────────────────────

// GTA e a guia de transito emitida para o lote.
type GTA struct {
	ID                    uuid.UUID `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID                uuid.UUID `gorm:"type:uuid;not null" json:"lote_id"`
	Numero                *string   `json:"numero,omitempty"`
	Origem                string    `json:"origem"`
	Destino               string    `json:"destino"`
	Finalidade            string    `json:"finalidade"`
	Especie               string    `json:"especie"`
	Quantidade            int       `json:"quantidade"`
	DataEmissao           time.Time `gorm:"type:date" json:"data_emissao"`
	DataAbate             time.Time `gorm:"type:date" json:"data_abate"`
	CertificadoSanitario  *string   `json:"certificado_sanitario,omitempty"`
	JustificativaCarencia *string   `json:"justificativa_carencia,omitempty"`
	EmitidoPor            uuid.UUID `gorm:"type:uuid" json:"emitido_por"`
	CreatedAt             time.Time `json:"created_at"`
}

// TableName da GTA.
func (GTA) TableName() string { return "gtas" }

// EmitirGTAInput sao os dados informados na emissao.
type EmitirGTAInput struct {
	Numero                *string
	Origem, Destino       string
	Finalidade, Especie   string
	Quantidade            int
	DataAbate             time.Time
	CertificadoSanitario  *string
	JustificativaCarencia *string
}

// Erros da emissao de GTA.
var ErrQuantidadeExcede = errors.New("quantidade maior que as aves vivas do lote")

// CarenciaError: lote em carencia na data de abate e sem justificativa (D26).
type CarenciaError struct{ Medicamentos []Medicamento }

func (e *CarenciaError) Error() string {
	nomes := make([]string, 0, len(e.Medicamentos))
	for _, m := range e.Medicamentos {
		nomes = append(nomes, m.Nome)
	}
	return "lote em carencia de medicamento na data de abate: " + strings.Join(nomes, ", ")
}

// AvesVivas devolve alojadas menos mortalidade/eliminacao registradas.
func (s *Service) AvesVivas(ctx context.Context, lote *model.Lote) (int, error) {
	var mortas int
	err := s.db.WithContext(ctx).Raw(`SELECT COALESCE(SUM(quantidade), 0) FROM mortalidades WHERE lote_id = ? AND deleted_at IS NULL`, lote.ID).Scan(&mortas).Error
	return lote.Quantidade - mortas, err
}

// EmitirGTA registra a GTA do lote. Em carencia na data de abate, a emissao e
// bloqueada, a menos que haja justificativa (D26). O evento vai para a trilha
// na mesma transacao, inclusive o fato de a carencia ter sido justificada.
func (s *Service) EmitirGTA(ctx context.Context, userID uuid.UUID, lote *model.Lote, in EmitirGTAInput) (*GTA, error) {
	vivas, err := s.AvesVivas(ctx, lote)
	if err != nil {
		return nil, err
	}
	if in.Quantidade > vivas {
		return nil, ErrQuantidadeExcede
	}
	em, meds, err := s.LoteEmCarencia(ctx, lote.ID, in.DataAbate)
	if err != nil {
		return nil, err
	}
	justificativa := ""
	if in.JustificativaCarencia != nil {
		justificativa = strings.TrimSpace(*in.JustificativaCarencia)
	}
	if em && justificativa == "" {
		return nil, &CarenciaError{Medicamentos: meds}
	}
	g := &GTA{
		LoteID: lote.ID, Numero: in.Numero, Origem: in.Origem, Destino: in.Destino,
		Finalidade: in.Finalidade, Especie: in.Especie, Quantidade: in.Quantidade,
		DataEmissao: Hoje(s.now()), DataAbate: dia(in.DataAbate),
		CertificadoSanitario: in.CertificadoSanitario, EmitidoPor: userID,
	}
	if g.Especie == "" {
		g.Especie = "Gallus gallus domesticus"
	}
	if em {
		g.JustificativaCarencia = &justificativa
	}
	err = s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Create(g).Error; err != nil {
			return err
		}
		return s.audit.RegistrarEventoTx(tx, lote.ID, "gta", map[string]interface{}{
			"gta_id": g.ID.String(), "destino": g.Destino, "quantidade": g.Quantidade,
			"data_abate": g.DataAbate.Format("2006-01-02"), "carencia_justificada": em,
		})
	})
	if err != nil {
		return nil, err
	}
	return g, nil
}

// ListarGTAs devolve as GTAs do lote, da mais recente para a mais antiga.
func (s *Service) ListarGTAs(ctx context.Context, loteID uuid.UUID) ([]GTA, error) {
	var out []GTA
	err := s.db.WithContext(ctx).Where("lote_id = ?", loteID).Order("created_at DESC").Find(&out).Error
	return out, err
}

// BuscarGTA devolve a GTA, desde que seja do lote informado.
func (s *Service) BuscarGTA(ctx context.Context, loteID, gtaID uuid.UUID) (*GTA, error) {
	var g GTA
	err := s.db.WithContext(ctx).Where("id = ? AND lote_id = ?", gtaID, loteID).First(&g).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrNaoEncontrado
	}
	return &g, err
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
