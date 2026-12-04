package ai

import (
	"context"
	"database/sql/driver"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Escopos de ordem.
const (
	EscopoGlobal  = "global"
	EscopoGranja  = "granja"
	EscopoCliente = "cliente"
)

// Chaves de ai_config.
const (
	ConfigLimiteDiario = "limite_diario_usuario"
	ConfigBootstrap    = "bootstrap_em"
)

// ErrProviderNotFound indica provedor inexistente ou removido.
var ErrProviderNotFound = errors.New("provedor de IA nao encontrado")

// JSONList e uma lista de strings gravada como JSONB.
type JSONList []string

// Value implementa driver.Valuer.
func (l JSONList) Value() (driver.Value, error) {
	if l == nil {
		l = JSONList{}
	}
	b, err := json.Marshal([]string(l))
	return string(b), err
}

// Scan implementa sql.Scanner.
func (l *JSONList) Scan(src interface{}) error { return scanJSON(src, l) }

// JSONMap e um objeto JSONB.
type JSONMap map[string]interface{}

// Value implementa driver.Valuer.
func (m JSONMap) Value() (driver.Value, error) {
	if m == nil {
		m = JSONMap{}
	}
	b, err := json.Marshal(map[string]interface{}(m))
	return string(b), err
}

// Scan implementa sql.Scanner.
func (m *JSONMap) Scan(src interface{}) error { return scanJSON(src, m) }

func scanJSON(src, dst interface{}) error {
	switch v := src.(type) {
	case nil:
		return nil
	case []byte:
		return json.Unmarshal(v, dst)
	case string:
		return json.Unmarshal([]byte(v), dst)
	}
	return fmt.Errorf("tipo inesperado para JSONB: %T", src)
}

// Provider e a linha de ai_providers.
type Provider struct {
	ID                  uuid.UUID  `gorm:"type:uuid;primaryKey"`
	Nome                string     `gorm:"not null"`
	TipoAdaptador       string     `gorm:"column:tipo_adaptador;not null"`
	BaseURL             *string    `gorm:"column:base_url"`
	Modelo              string     `gorm:"not null"`
	Capacidades         JSONList   `gorm:"type:jsonb;not null"`
	APIKeyCiphertext    []byte     `gorm:"column:api_key_ciphertext"`
	APIKeyLast4         *string    `gorm:"column:api_key_last4"`
	KeyVersion          int16      `gorm:"column:key_version;not null"`
	Opcoes              JSONMap    `gorm:"type:jsonb;not null"`
	TimeoutMs           int        `gorm:"column:timeout_ms;not null"`
	MaxTokens           int        `gorm:"column:max_tokens;not null"`
	PrecoEntradaPorMTok *float64   `gorm:"column:preco_entrada_por_mtok"`
	PrecoSaidaPorMTok   *float64   `gorm:"column:preco_saida_por_mtok"`
	Moeda               string     `gorm:"not null"`
	LimiteCustoMensal   *float64   `gorm:"column:limite_custo_mensal"`
	Externo             bool       `gorm:"not null"`
	Ativo               bool       `gorm:"not null"`
	CriadoPor           *uuid.UUID `gorm:"type:uuid"`
	AtualizadoPor       *uuid.UUID `gorm:"type:uuid"`
	CreatedAt           time.Time  `gorm:"not null"`
	UpdatedAt           time.Time  `gorm:"not null"`
	DeletedAt           gorm.DeletedAt
}

// TableName fixa o nome da tabela.
func (Provider) TableName() string { return "ai_providers" }

// HasCapability informa se o provedor foi cadastrado com a capacidade.
func (p Provider) HasCapability(c Capability) bool {
	for _, x := range p.Capacidades {
		if x == string(c) {
			return true
		}
	}
	return false
}

// Config monta o ProviderConfig do adaptador.
func (p Provider) Config() ProviderConfig {
	caps := make([]Capability, 0, len(p.Capacidades))
	for _, c := range p.Capacidades {
		caps = append(caps, Capability(c))
	}
	base := ""
	if p.BaseURL != nil {
		base = *p.BaseURL
	}
	return ProviderConfig{
		ID: p.ID, Nome: p.Nome, Kind: p.TipoAdaptador, BaseURL: base, Modelo: p.Modelo,
		Capabilities: caps, Opcoes: p.Opcoes, Timeout: time.Duration(p.TimeoutMs) * time.Millisecond, MaxTokens: p.MaxTokens,
	}
}

// Custo estima o custo da chamada pelo preco por 1M tokens.
func (p Provider) Custo(u Usage) float64 {
	c := 0.0
	if p.PrecoEntradaPorMTok != nil {
		c += float64(u.InputTokens) * *p.PrecoEntradaPorMTok / 1e6
	}
	if p.PrecoSaidaPorMTok != nil {
		c += float64(u.OutputTokens) * *p.PrecoSaidaPorMTok / 1e6
	}
	return c
}

// OrdemItem e a linha de ai_provider_ordem.
type OrdemItem struct {
	ID         uuid.UUID  `gorm:"type:uuid;primaryKey"`
	EscopoTipo string     `gorm:"column:escopo_tipo"`
	EscopoID   *uuid.UUID `gorm:"column:escopo_id;type:uuid"`
	Capacidade string
	ProviderID uuid.UUID `gorm:"column:provider_id;type:uuid"`
	Posicao    int16
}

// TableName fixa o nome da tabela.
func (OrdemItem) TableName() string { return "ai_provider_ordem" }

// CallLog e a linha de ai_call_log.
type CallLog struct {
	ID            int64 `gorm:"primaryKey"`
	CreatedAt     time.Time
	ProviderID    *uuid.UUID `gorm:"type:uuid"`
	ProviderNome  string
	Modelo        string
	Capacidade    string
	Finalidade    string
	PromptNome    *string
	PromptVersao  *int
	UsuarioID     *uuid.UUID `gorm:"type:uuid"`
	LoteID        *uuid.UUID `gorm:"type:uuid"`
	GranjaID      *uuid.UUID `gorm:"type:uuid"`
	Tentativa     int
	Fallback      bool
	Sucesso       bool
	ErroTipo      *string
	LatenciaMs    int
	TokensEntrada int
	TokensSaida   int
	CustoEstimado float64
}

// TableName fixa o nome da tabela.
func (CallLog) TableName() string { return "ai_call_log" }

// AuditEntry e a linha de ai_config_audit.
type AuditEntry struct {
	ID          int64      `gorm:"primaryKey" json:"id"`
	CreatedAt   time.Time  `json:"created_at"`
	UsuarioID   *uuid.UUID `gorm:"type:uuid" json:"usuario_id,omitempty"`
	UsuarioNome *string    `gorm:"->;-:migration" json:"usuario_nome,omitempty"`
	Acao        string     `json:"acao"`
	Entidade    string     `json:"entidade"`
	EntidadeID  *uuid.UUID `gorm:"type:uuid" json:"entidade_id,omitempty"`
	Antes       JSONMap    `gorm:"type:jsonb" json:"antes,omitempty"`
	Depois      JSONMap    `gorm:"type:jsonb" json:"depois,omitempty"`
}

// TableName fixa o nome da tabela.
func (AuditEntry) TableName() string { return "ai_config_audit" }

// Store e a persistencia do registro.
type Store struct{ db *gorm.DB }

// NewStore cria o store.
func NewStore(db *gorm.DB) *Store { return &Store{db: db} }

// DB expoe a conexao (testes).
func (s *Store) DB() *gorm.DB { return s.db }

// ListProviders lista os provedores nao removidos.
func (s *Store) ListProviders(ctx context.Context) ([]Provider, error) {
	var ps []Provider
	err := s.db.WithContext(ctx).Order("lower(nome)").Find(&ps).Error
	return ps, err
}

// GetProvider busca um provedor.
func (s *Store) GetProvider(ctx context.Context, id uuid.UUID) (*Provider, error) {
	var p Provider
	err := s.db.WithContext(ctx).First(&p, "id = ?", id).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrProviderNotFound
	}
	if err != nil {
		return nil, err
	}
	return &p, nil
}

// CreateProvider insere o provedor (ID ja definido pelo chamador).
func (s *Store) CreateProvider(ctx context.Context, p *Provider) error {
	return s.db.WithContext(ctx).Create(p).Error
}

// SaveProvider atualiza todas as colunas.
func (s *Store) SaveProvider(ctx context.Context, p *Provider) error {
	return s.db.WithContext(ctx).Save(p).Error
}

// DeleteProvider remove (soft delete) e tira o provedor de todas as ordens.
func (s *Store) DeleteProvider(ctx context.Context, id uuid.UUID) error {
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Where("provider_id = ?", id).Delete(&OrdemItem{}).Error; err != nil {
			return err
		}
		return tx.Delete(&Provider{}, "id = ?", id).Error
	})
}

// ProviderEmOrdens devolve as listas (escopo/capacidade) em que o provedor
// e o unico ativo.
func (s *Store) ListasOndeUnico(ctx context.Context, id uuid.UUID) ([]string, error) {
	var rows []struct {
		EscopoTipo string
		Capacidade string
	}
	err := s.db.WithContext(ctx).Raw(`
		SELECT o.escopo_tipo, o.capacidade
		  FROM ai_provider_ordem o
		 WHERE o.provider_id = ?
		   AND NOT EXISTS (
		       SELECT 1 FROM ai_provider_ordem o2 JOIN ai_providers p ON p.id = o2.provider_id
		        WHERE o2.escopo_tipo = o.escopo_tipo
		          AND o2.escopo_id IS NOT DISTINCT FROM o.escopo_id
		          AND o2.capacidade = o.capacidade
		          AND o2.provider_id <> o.provider_id
		          AND p.ativo AND p.deleted_at IS NULL)`, id).Scan(&rows).Error
	out := make([]string, 0, len(rows))
	for _, r := range rows {
		out = append(out, r.EscopoTipo+"/"+r.Capacidade)
	}
	return out, err
}

// GetOrdem devolve a ordem por capacidade do escopo.
func (s *Store) GetOrdem(ctx context.Context, escopoTipo string, escopoID *uuid.UUID) (map[Capability][]uuid.UUID, error) {
	var items []OrdemItem
	q := s.db.WithContext(ctx).Where("escopo_tipo = ?", escopoTipo)
	if escopoID == nil {
		q = q.Where("escopo_id IS NULL")
	} else {
		q = q.Where("escopo_id = ?", *escopoID)
	}
	if err := q.Order("capacidade, posicao").Find(&items).Error; err != nil {
		return nil, err
	}
	out := map[Capability][]uuid.UUID{}
	for _, c := range AllCapabilities {
		out[c] = []uuid.UUID{}
	}
	for _, it := range items {
		c := Capability(it.Capacidade)
		out[c] = append(out[c], it.ProviderID)
	}
	return out, nil
}

// SetOrdem substitui atomicamente a lista de uma capacidade no escopo.
func (s *Store) SetOrdem(ctx context.Context, escopoTipo string, escopoID *uuid.UUID, c Capability, ids []uuid.UUID) error {
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		q := tx.Where("escopo_tipo = ? AND capacidade = ?", escopoTipo, string(c))
		if escopoID == nil {
			q = q.Where("escopo_id IS NULL")
		} else {
			q = q.Where("escopo_id = ?", *escopoID)
		}
		if err := q.Delete(&OrdemItem{}).Error; err != nil {
			return err
		}
		for i, id := range ids {
			it := OrdemItem{ID: uuid.New(), EscopoTipo: escopoTipo, EscopoID: escopoID, Capacidade: string(c), ProviderID: id, Posicao: int16(i + 1)}
			if err := tx.Create(&it).Error; err != nil {
				return err
			}
		}
		return nil
	})
}

// Chain resolve a cadeia ordenada da capacidade: o escopo granja tem
// prioridade quando tiver lista nao vazia; senao, o global.
func (s *Store) Chain(ctx context.Context, granjaID *uuid.UUID, c Capability) ([]Provider, error) {
	load := func(escopo string, id *uuid.UUID) ([]Provider, error) {
		var ps []Provider
		q := s.db.WithContext(ctx).Model(&Provider{}).
			Joins("JOIN ai_provider_ordem o ON o.provider_id = ai_providers.id").
			Where("o.escopo_tipo = ? AND o.capacidade = ?", escopo, string(c))
		if id == nil {
			q = q.Where("o.escopo_id IS NULL")
		} else {
			q = q.Where("o.escopo_id = ?", *id)
		}
		err := q.Order("o.posicao").Find(&ps).Error
		return ps, err
	}
	if granjaID != nil {
		ps, err := load(EscopoGranja, granjaID)
		if err != nil || len(ps) > 0 {
			return ps, err
		}
	}
	return load(EscopoGlobal, nil)
}

// LogCall grava a chamada.
func (s *Store) LogCall(ctx context.Context, l *CallLog) error {
	return s.db.WithContext(ctx).Create(l).Error
}

// CustoMes soma o custo estimado do provedor no mes de ref (UTC).
func (s *Store) CustoMes(ctx context.Context, providerID uuid.UUID, ref time.Time) (float64, error) {
	ini := time.Date(ref.Year(), ref.Month(), 1, 0, 0, 0, 0, time.UTC)
	var total float64
	err := s.db.WithContext(ctx).Raw(`SELECT COALESCE(SUM(custo_estimado), 0) FROM ai_call_log
		WHERE provider_id = ? AND created_at >= ? AND created_at < ?`, providerID, ini, ini.AddDate(0, 1, 0)).Scan(&total).Error
	return total, err
}

// UsoRow e uma linha do painel de uso e custo.
type UsoRow struct {
	ProviderID    *uuid.UUID `json:"provider_id"`
	ProviderNome  string     `json:"provider_nome"`
	Chamadas      int64      `json:"chamadas"`
	Falhas        int64      `json:"falhas"`
	Fallbacks     int64      `json:"fallbacks"`
	TokensEntrada int64      `json:"tokens_entrada"`
	TokensSaida   int64      `json:"tokens_saida"`
	Custo         float64    `json:"custo"`
	LatenciaP50   float64    `json:"latencia_p50_ms"`
	LatenciaP95   float64    `json:"latencia_p95_ms"`
}

// UsoDiaRow e o custo e as chamadas por dia (grafico do painel).
type UsoDiaRow struct {
	Dia      string  `json:"dia"`
	Chamadas int64   `json:"chamadas"`
	Custo    float64 `json:"custo"`
}

// Uso agrega ai_call_log do mes (YYYY-MM, UTC) por provedor.
func (s *Store) Uso(ctx context.Context, mes time.Time, providerID *uuid.UUID) ([]UsoRow, []UsoDiaRow, error) {
	ini := time.Date(mes.Year(), mes.Month(), 1, 0, 0, 0, 0, time.UTC)
	fim := ini.AddDate(0, 1, 0)
	filtro, args := "", []interface{}{ini, fim}
	if providerID != nil {
		filtro = " AND provider_id = ?"
		args = append(args, *providerID)
	}
	var rows []UsoRow
	err := s.db.WithContext(ctx).Raw(`
		SELECT provider_id, MAX(provider_nome) AS provider_nome,
		       COUNT(*) AS chamadas,
		       COUNT(*) FILTER (WHERE NOT sucesso) AS falhas,
		       COUNT(*) FILTER (WHERE fallback) AS fallbacks,
		       COALESCE(SUM(tokens_entrada), 0) AS tokens_entrada,
		       COALESCE(SUM(tokens_saida), 0) AS tokens_saida,
		       COALESCE(SUM(custo_estimado), 0) AS custo,
		       COALESCE(percentile_cont(0.5) WITHIN GROUP (ORDER BY latencia_ms), 0) AS latencia_p50,
		       COALESCE(percentile_cont(0.95) WITHIN GROUP (ORDER BY latencia_ms), 0) AS latencia_p95
		  FROM ai_call_log
		 WHERE created_at >= ? AND created_at < ?`+filtro+`
		 GROUP BY provider_id
		 ORDER BY custo DESC, chamadas DESC`, args...).Scan(&rows).Error
	if err != nil {
		return nil, nil, err
	}
	var dias []UsoDiaRow
	err = s.db.WithContext(ctx).Raw(`
		SELECT to_char(date_trunc('day', created_at AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS dia,
		       COUNT(*) AS chamadas, COALESCE(SUM(custo_estimado), 0) AS custo
		  FROM ai_call_log
		 WHERE created_at >= ? AND created_at < ?`+filtro+`
		 GROUP BY 1 ORDER BY 1`, args...).Scan(&dias).Error
	return rows, dias, err
}

// Audit grava uma entrada de auditoria.
func (s *Store) Audit(ctx context.Context, e *AuditEntry) error {
	return s.db.WithContext(ctx).Omit("UsuarioNome").Create(e).Error
}

// ListAudit lista a auditoria paginada (mais recente primeiro).
func (s *Store) ListAudit(ctx context.Context, page, pageSize int) ([]AuditEntry, int64, error) {
	var total int64
	if err := s.db.WithContext(ctx).Model(&AuditEntry{}).Count(&total).Error; err != nil {
		return nil, 0, err
	}
	var out []AuditEntry
	err := s.db.WithContext(ctx).Table("ai_config_audit a").
		Select("a.*, u.nome AS usuario_nome").
		Joins("LEFT JOIN usuarios u ON u.id = a.usuario_id").
		Order("a.created_at DESC, a.id DESC").Offset((page - 1) * pageSize).Limit(pageSize).
		Scan(&out).Error
	return out, total, err
}

// GetConfig le uma chave de ai_config ("" se ausente).
func (s *Store) GetConfig(ctx context.Context, chave string) (string, error) {
	var v []string
	err := s.db.WithContext(ctx).Raw(`SELECT valor FROM ai_config WHERE chave = ?`, chave).Scan(&v).Error
	if err != nil || len(v) == 0 {
		return "", err
	}
	return v[0], nil
}

// SetConfig grava uma chave de ai_config.
func (s *Store) SetConfig(ctx context.Context, chave, valor string) error {
	return s.db.WithContext(ctx).Exec(`INSERT INTO ai_config (chave, valor) VALUES (?, ?)
		ON CONFLICT (chave) DO UPDATE SET valor = EXCLUDED.valor, updated_at = now()`, chave, valor).Error
}

// GetConfigInt le uma chave inteira, com padrao.
func (s *Store) GetConfigInt(ctx context.Context, chave string, padrao int) int {
	v, err := s.GetConfig(ctx, chave)
	if err != nil || v == "" {
		return padrao
	}
	n, err := strconv.Atoi(v)
	if err != nil {
		return padrao
	}
	return n
}

// ReservarCota incrementa o contador do dia so se estiver abaixo do maximo
// (reserva atomica, INT-004). max <= 0 desliga o limite.
func (s *Store) ReservarCota(ctx context.Context, usuarioID uuid.UUID, dia time.Time, max int) (bool, error) {
	if max <= 0 {
		return true, nil
	}
	d := dia.UTC().Format("2006-01-02")
	var ns []int
	err := s.db.WithContext(ctx).Raw(`
		INSERT INTO ai_uso_diario (usuario_id, dia, chamadas) VALUES (?, ?, 1)
		ON CONFLICT (usuario_id, dia) DO UPDATE SET chamadas = ai_uso_diario.chamadas + 1
		WHERE ai_uso_diario.chamadas < ?
		RETURNING chamadas`, usuarioID, d, max).Scan(&ns).Error
	if err != nil {
		return false, err
	}
	return len(ns) == 1, nil
}

// LiberarCota devolve uma reserva (chamada que falhou em todos os provedores).
func (s *Store) LiberarCota(ctx context.Context, usuarioID uuid.UUID, dia time.Time) error {
	return s.db.WithContext(ctx).Exec(`UPDATE ai_uso_diario SET chamadas = chamadas - 1
		WHERE usuario_id = ? AND dia = ? AND chamadas > 0`, usuarioID, dia.UTC().Format("2006-01-02")).Error
}

// UsoHoje devolve quantas chamadas o usuario reservou hoje.
func (s *Store) UsoHoje(ctx context.Context, usuarioID uuid.UUID, dia time.Time) (int, error) {
	var ns []int
	err := s.db.WithContext(ctx).Raw(`SELECT chamadas FROM ai_uso_diario WHERE usuario_id = ? AND dia = ?`,
		usuarioID, dia.UTC().Format("2006-01-02")).Scan(&ns).Error
	if err != nil || len(ns) == 0 {
		return 0, err
	}
	return ns[0], nil
}
