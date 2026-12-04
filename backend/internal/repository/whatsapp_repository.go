package repository

import (
	"context"
	"errors"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

var (
	ErrWhatsappRecipientNotFound = errors.New("destinatario whatsapp nao encontrado")
	ErrWhatsappNumeroDuplicado   = errors.New("numero ja cadastrado neste lote")
)

// WhatsappRepository gerencia destinatarios, historico, outbox e webhook.
type WhatsappRepository struct {
	db *gorm.DB
}

// NewWhatsappRepository cria uma nova instancia de WhatsappRepository.
func NewWhatsappRepository(db *gorm.DB) *WhatsappRepository {
	return &WhatsappRepository{db: db}
}

// DB expoe a conexao (worker transacional do outbox).
func (r *WhatsappRepository) DB() *gorm.DB { return r.db }

// CreateRecipient cria um novo destinatario de WhatsApp.
func (r *WhatsappRepository) CreateRecipient(recipient *model.WhatsappRecipient) error {
	err := r.db.Create(recipient).Error
	if errors.Is(err, gorm.ErrDuplicatedKey) {
		return ErrWhatsappNumeroDuplicado
	}
	return err
}

// SaveRecipient grava as alteracoes do destinatario.
func (r *WhatsappRepository) SaveRecipient(recipient *model.WhatsappRecipient) error {
	return r.db.Save(recipient).Error
}

// FindRecipientsByLote busca destinatarios ativos de um lote.
func (r *WhatsappRepository) FindRecipientsByLote(loteID uuid.UUID) ([]model.WhatsappRecipient, error) {
	var recipients []model.WhatsappRecipient
	err := r.db.Where("lote_id = ?", loteID).Order("nome ASC, numero ASC").Find(&recipients).Error
	return recipients, err
}

// FindRecipientsByNumero devolve os destinatarios ativos com o numero.
func (r *WhatsappRepository) FindRecipientsByNumero(numero string) ([]model.WhatsappRecipient, error) {
	var out []model.WhatsappRecipient
	err := r.db.Where("numero = ? OR wa_id = ?", numero, numero).Find(&out).Error
	return out, err
}

// DeleteRecipient remove (soft delete) um destinatario do lote informado
// (WA-002, WA-004: o historico continua valido).
func (r *WhatsappRepository) DeleteRecipient(loteID, id uuid.UUID) error {
	result := r.db.Delete(&model.WhatsappRecipient{}, "id = ? AND lote_id = ?", id, loteID)
	if result.Error != nil {
		return result.Error
	}
	if result.RowsAffected == 0 {
		return ErrWhatsappRecipientNotFound
	}
	// Mensagens ainda nao enviadas para o destinatario removido sao canceladas.
	return r.db.Model(&model.WhatsappOutbox{}).
		Where("recipient_id = ? AND status IN ?", id, []string{model.WAStatusQueued, model.WAStatusRetry}).
		Update("status", model.WAStatusCancelled).Error
}

// PertenceAoLote informa se o registro (pesagens ou mortalidades) e do lote.
// ID nil e aceito (campo opcional).
func (r *WhatsappRepository) PertenceAoLote(loteID uuid.UUID, tabela string, id *uuid.UUID) bool {
	if id == nil {
		return true
	}
	if tabela != "pesagens" && tabela != "mortalidades" {
		return false
	}
	var n int64
	if err := r.db.Table(tabela).Where("id = ? AND lote_id = ?", *id, loteID).Count(&n).Error; err != nil {
		return false
	}
	return n == 1
}

// FindRecipientByID busca um destinatario do lote pelo ID.
func (r *WhatsappRepository) FindRecipientByID(loteID, id uuid.UUID) (*model.WhatsappRecipient, error) {
	var recipient model.WhatsappRecipient
	result := r.db.Where("id = ? AND lote_id = ?", id, loteID).First(&recipient)
	if result.Error != nil {
		if errors.Is(result.Error, gorm.ErrRecordNotFound) {
			return nil, ErrWhatsappRecipientNotFound
		}
		return nil, result.Error
	}
	return &recipient, nil
}

// CreateSendHistory cria um registro de compartilhamento.
func (r *WhatsappRepository) CreateSendHistory(history *model.WhatsappSendHistory) error {
	return r.db.Create(history).Error
}

// Enfileirar insere no outbox; se a chave de idempotencia ja existir,
// devolve a mensagem existente (criada=false).
func (r *WhatsappRepository) Enfileirar(ctx context.Context, o *model.WhatsappOutbox) (bool, error) {
	res := r.db.WithContext(ctx).Clauses(clause.OnConflict{Columns: []clause.Column{{Name: "idempotency_key"}}, DoNothing: true}).Create(o)
	if res.Error != nil {
		return false, res.Error
	}
	if res.RowsAffected == 1 {
		return true, nil
	}
	var existente model.WhatsappOutbox
	if err := r.db.WithContext(ctx).Where("idempotency_key = ?", o.IdempotencyKey).First(&existente).Error; err != nil {
		return false, err
	}
	*o = existente
	return false, nil
}

// HistoricoItem e uma linha do historico unificado (deep link + Cloud API).
type HistoricoItem struct {
	ID           uuid.UUID  `json:"id"`
	Canal        string     `json:"canal"` // deep_link | cloud_api
	RecipientID  uuid.UUID  `json:"recipient_id"`
	Destinatario *string    `json:"destinatario,omitempty"`
	Numero       *string    `json:"numero,omitempty"`
	TipoEnvio    string     `json:"tipo_envio"`
	Status       string     `json:"status"`
	Mensagem     *string    `json:"mensagem,omitempty"`
	ErroCodigo   *int       `json:"erro_codigo,omitempty"`
	ErroTitulo   *string    `json:"erro_titulo,omitempty"`
	CreatedAt    time.Time  `json:"created_at"`
	UpdatedAt    *time.Time `json:"updated_at,omitempty"`
}

// Historico lista os envios do lote, mais recentes primeiro.
func (r *WhatsappRepository) Historico(loteID uuid.UUID, page, pageSize int) ([]HistoricoItem, int64, error) {
	const base = `
		SELECT h.id, 'deep_link' AS canal, h.whatsapp_recipient_id AS recipient_id, w.nome AS destinatario,
		       COALESCE(h.numero, w.numero) AS numero, h.tipo_envio, h.status, h.mensagem,
		       NULL::int AS erro_codigo, NULL::text AS erro_titulo, h.created_at, NULL::timestamptz AS updated_at
		  FROM whatsapp_send_histories h JOIN whatsapp_recipients w ON w.id = h.whatsapp_recipient_id
		 WHERE w.lote_id = @lote
		UNION ALL
		SELECT o.id, 'cloud_api', o.recipient_id, w.nome, o.numero, o.tipo_envio, o.status, o.texto,
		       o.last_error_code, o.last_error_title, o.created_at, o.updated_at
		  FROM whatsapp_outbox o JOIN whatsapp_recipients w ON w.id = o.recipient_id
		 WHERE o.lote_id = @lote`
	var total int64
	if err := r.db.Raw(`SELECT count(*) FROM (`+base+`) t`, map[string]interface{}{"lote": loteID}).Scan(&total).Error; err != nil {
		return nil, 0, err
	}
	var out []HistoricoItem
	err := r.db.Raw(`SELECT * FROM (`+base+`) t ORDER BY created_at DESC LIMIT @lim OFFSET @off`,
		map[string]interface{}{"lote": loteID, "lim": pageSize, "off": (page - 1) * pageSize}).Scan(&out).Error
	return out, total, err
}

// RegistrarEvento grava o corpo cru do webhook (idempotente por id).
func (r *WhatsappRepository) RegistrarEvento(ctx context.Context, id string, payload []byte) (bool, error) {
	res := r.db.WithContext(ctx).Exec(`INSERT INTO whatsapp_webhook_events (id, payload) VALUES (?, ?::jsonb)
		ON CONFLICT (id) DO NOTHING`, id, string(payload))
	return res.RowsAffected == 1, res.Error
}

// EventoPendente e um evento do webhook ainda nao processado.
type EventoPendente struct {
	ID      string
	Payload string
}

// EventosPendentes lista eventos a processar (mais antigos primeiro).
func (r *WhatsappRepository) EventosPendentes(ctx context.Context, limite int) ([]EventoPendente, error) {
	var out []EventoPendente
	err := r.db.WithContext(ctx).Raw(`SELECT id, payload::text AS payload FROM whatsapp_webhook_events
		WHERE processed_at IS NULL ORDER BY received_at LIMIT ?`, limite).Scan(&out).Error
	return out, err
}

// MarcarEvento marca o evento como processado (com erro opcional).
func (r *WhatsappRepository) MarcarEvento(ctx context.Context, id string, erro *string) error {
	return r.db.WithContext(ctx).Exec(`UPDATE whatsapp_webhook_events SET processed_at = now(), error = ? WHERE id = ?`, erro, id).Error
}

// RegistrarInbound faz o dedupe da mensagem recebida (false = ja tratada).
func (r *WhatsappRepository) RegistrarInbound(ctx context.Context, messageID, numero, tipo string) (bool, error) {
	res := r.db.WithContext(ctx).Exec(`INSERT INTO whatsapp_inbound_messages (message_id, numero, tipo) VALUES (?, ?, ?)
		ON CONFLICT (message_id) DO NOTHING`, messageID, numero, tipo)
	return res.RowsAffected == 1, res.Error
}

// MarcarAcaoInbound grava a acao tomada (optin, optout).
func (r *WhatsappRepository) MarcarAcaoInbound(ctx context.Context, messageID, acao string) error {
	return r.db.WithContext(ctx).Exec(`UPDATE whatsapp_inbound_messages SET acao = ? WHERE message_id = ?`, acao, messageID).Error
}

// AtualizarStatusPorWAMID aplica o status do webhook de forma monotonica.
func (r *WhatsappRepository) AtualizarStatusPorWAMID(ctx context.Context, wamid, status string, rank int, erroCodigo *int, erroTitulo, pricing *string) error {
	if status == model.WAStatusFailed {
		return r.db.WithContext(ctx).Exec(`UPDATE whatsapp_outbox
			SET status = 'failed', last_error_code = ?, last_error_title = ?, pricing_category = COALESCE(?, pricing_category)
			WHERE wamid = ? AND status NOT IN ('delivered', 'read', 'failed', 'cancelled')`, erroCodigo, erroTitulo, pricing, wamid).Error
	}
	return r.db.WithContext(ctx).Exec(`UPDATE whatsapp_outbox
		SET status = ?, pricing_category = COALESCE(?, pricing_category)
		WHERE wamid = ? AND (CASE status WHEN 'sent_api' THEN 1 WHEN 'delivered' THEN 2 WHEN 'read' THEN 3 ELSE 99 END) < ?`,
		status, pricing, wamid, rank).Error
}

// ─── Dados para montar as mensagens (WA-006) ──────────────────────────

// ContextoLoteWA traz nomes usados nas mensagens.
type ContextoLoteWA struct {
	Galpao   string
	Granja   string
	Produtor string
}

// ContextoLote busca galpao, granja e dono do lote.
func (r *WhatsappRepository) ContextoLote(loteID uuid.UUID) (ContextoLoteWA, error) {
	var c ContextoLoteWA
	err := r.db.Raw(`SELECT ga.nome AS galpao, gr.nome AS granja, COALESCE(u.nome, '') AS produtor
		FROM lotes l JOIN galpaos ga ON ga.id = l.galpao_id JOIN granjas gr ON gr.id = ga.granja_id
		JOIN usuarios u ON u.id = gr.usuario_id WHERE l.id = ?`, loteID).Scan(&c).Error
	return c, err
}

// Pesagem busca a pesagem do lote com os itens (nil = a mais recente).
func (r *WhatsappRepository) Pesagem(loteID uuid.UUID, id *uuid.UUID) (*model.Pesagem, error) {
	var p model.Pesagem
	q := r.db.Preload("Items").Where("lote_id = ?", loteID)
	if id != nil {
		q = q.Where("id = ?", *id)
	}
	err := q.Order("data DESC, created_at DESC").First(&p).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	return &p, err
}

// Mortalidade busca o registro do lote (nil = o mais recente).
func (r *WhatsappRepository) Mortalidade(loteID uuid.UUID, id *uuid.UUID) (*model.Mortalidade, error) {
	var m model.Mortalidade
	q := r.db.Where("lote_id = ?", loteID)
	if id != nil {
		q = q.Where("id = ?", *id)
	}
	err := q.Order("data DESC, created_at DESC").First(&m).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	return &m, err
}

// ResumoDia agrega os registros do lote em um dia.
type ResumoDia struct {
	MortosDia      int
	MortosAteODia  int
	CausaPrincipal string
	RacaoKg        float64
	AguaL          float64
	TempMin        *float64
	TempMax        *float64
	ChecklistFeito int
	ChecklistTotal int
}

// Resumo agrega mortalidade, racao, agua, ambiencia e checklist do dia.
func (r *WhatsappRepository) Resumo(loteID uuid.UUID, dia time.Time) (ResumoDia, error) {
	d := dia.Format("2006-01-02")
	var s ResumoDia
	err := r.db.Raw(`SELECT
		COALESCE((SELECT SUM(quantidade) FROM mortalidades WHERE lote_id = @l AND data = @d AND deleted_at IS NULL), 0) AS mortos_dia,
		COALESCE((SELECT SUM(quantidade) FROM mortalidades WHERE lote_id = @l AND data <= @d AND deleted_at IS NULL), 0) AS mortos_ate_o_dia,
		COALESCE((SELECT causa FROM mortalidades WHERE lote_id = @l AND data = @d AND deleted_at IS NULL GROUP BY causa ORDER BY SUM(quantidade) DESC LIMIT 1), '') AS causa_principal,
		COALESCE((SELECT SUM(quantidade_kg) FROM feed_consumptions WHERE lote_id = @l AND data = @d AND deleted_at IS NULL), 0) AS racao_kg,
		COALESCE((SELECT SUM(quantidade_litros) FROM water_consumptions WHERE lote_id = @l AND data = @d AND deleted_at IS NULL), 0) AS agua_l,
		(SELECT MIN(temperatura_min) FROM registros_ambientais WHERE lote_id = @l AND data = @d AND deleted_at IS NULL) AS temp_min,
		(SELECT MAX(temperatura_max) FROM registros_ambientais WHERE lote_id = @l AND data = @d AND deleted_at IS NULL) AS temp_max,
		COALESCE((SELECT jsonb_array_length(itens) FROM checklists WHERE lote_id = @l AND data = @d AND jsonb_typeof(itens) = 'array'), 0) AS checklist_total,
		COALESCE((SELECT CASE WHEN c.completado THEN jsonb_array_length(c.itens) ELSE
		    (SELECT count(*) FROM jsonb_array_elements(c.itens) e
		      WHERE jsonb_typeof(e) = 'object' AND (e->>'concluido' = 'true' OR e->>'feito' = 'true' OR e->>'checked' = 'true' OR e->>'done' = 'true')) END
		    FROM checklists c WHERE c.lote_id = @l AND c.data = @d AND jsonb_typeof(c.itens) = 'array'), 0) AS checklist_feito`,
		map[string]interface{}{"l": loteID, "d": d}).Scan(&s).Error
	return s, err
}
