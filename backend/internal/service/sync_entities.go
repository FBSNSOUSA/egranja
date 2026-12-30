package service

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"math"
	"sort"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Registro das entidades sincronizaveis. Para tornar uma entidade nova
// sincronizavel (P3-D e seguintes), siga docs/sync.md: migration com as
// colunas de sync + uma entrada em DefaultSyncRegistry + a tabela no app.

// SyncParent e o tipo do pai que decide a autorizacao (internal/authz).
type SyncParent int

const (
	// SyncParentNone: a propria entidade e a raiz (granja).
	SyncParentNone SyncParent = iota
	// SyncParentGranja: filha de granja (coluna granja_id).
	SyncParentGranja
	// SyncParentGalpao: filha de galpao (coluna galpao_id).
	SyncParentGalpao
	// SyncParentLote: filha de lote (coluna lote_id).
	SyncParentLote
)

// SyncEntity descreve uma entidade do protocolo.
type SyncEntity struct {
	// Name e o nome no protocolo (campo "entity" das operacoes e do pull).
	Name string
	// Table e a tabela; precisa de id UUID, updated_at (trigger sync_touch),
	// deleted_at e op_id UNIQUE (ver migration 000200).
	Table string
	// Parent e ParentColumn ligam a linha ao pai autorizado.
	Parent       SyncParent
	ParentColumn string
	// RecordSQL e a expressao JSONB do registro (alias x). Vazio = to_jsonb(x).
	RecordSQL string
	// Deletable permite action=delete (tombstone).
	Deletable bool
	// Registro: registro de campo, que o operador (L3) tambem pode gravar.
	Registro bool
	// Upsert grava a operacao (insert quando !Exists, update quando Exists).
	// nil = entidade so de leitura (vai no pull, recusa push).
	Upsert func(*ApplyCtx) error
	// AfterDelete roda na mesma transacao depois do tombstone (ex.: recalcular
	// o lote quando sai uma origem, D103). nil = nada.
	AfterDelete func(*ApplyCtx) error
}

func (e *SyncEntity) table() repository.SyncTable {
	rec := e.RecordSQL
	if rec == "" {
		rec = "to_jsonb(x)"
	}
	return repository.SyncTable{
		Entity:       e.Name,
		Table:        e.Table,
		ParentColumn: e.ParentColumn,
		RecordSQL:    rec,
		ScopeSQL:     scopeSQL(e),
	}
}

// scopeSQL restringe a tabela as granjas visiveis (CTE vis).
func scopeSQL(e *SyncEntity) string {
	const vis = "IN (SELECT id FROM vis)"
	switch e.Parent {
	case SyncParentNone:
		return fmt.Sprintf("FROM %s x WHERE x.id %s", e.Table, vis)
	case SyncParentGranja:
		return fmt.Sprintf("FROM %s x WHERE x.%s %s", e.Table, e.ParentColumn, vis)
	case SyncParentGalpao:
		return fmt.Sprintf("FROM %s x JOIN galpaos sg ON sg.id = x.%s WHERE sg.granja_id %s", e.Table, e.ParentColumn, vis)
	default:
		return fmt.Sprintf("FROM %s x JOIN lotes sl ON sl.id = x.%s JOIN galpaos sg ON sg.id = sl.galpao_id WHERE sg.granja_id %s",
			e.Table, e.ParentColumn, vis)
	}
}

// SyncRegistry guarda as entidades por nome.
type SyncRegistry struct {
	byName map[string]*SyncEntity
}

// NewSyncRegistry cria um registro vazio.
func NewSyncRegistry() *SyncRegistry { return &SyncRegistry{byName: map[string]*SyncEntity{}} }

// Register adiciona uma entidade. Nome repetido e erro de programacao.
func (r *SyncRegistry) Register(e SyncEntity) {
	if _, dup := r.byName[e.Name]; dup {
		panic("sync: entidade registrada duas vezes: " + e.Name)
	}
	if e.ParentColumn == "" {
		panic("sync: entidade sem ParentColumn: " + e.Name)
	}
	r.byName[e.Name] = &e
}

// Get devolve a entidade pelo nome.
func (r *SyncRegistry) Get(name string) (*SyncEntity, bool) {
	e, ok := r.byName[name]
	return e, ok
}

// Names lista as entidades em ordem alfabetica.
func (r *SyncRegistry) Names() []string {
	out := make([]string, 0, len(r.byName))
	for n := range r.byName {
		out = append(out, n)
	}
	sort.Strings(out)
	return out
}

func (r *SyncRegistry) tables() []repository.SyncTable {
	out := make([]repository.SyncTable, 0, len(r.byName))
	for _, n := range r.Names() {
		out = append(out, r.byName[n].table())
	}
	return out
}

// Nomes das entidades do protocolo.
const (
	SyncEntityGranja           = "granja"
	SyncEntityGalpao           = "galpao"
	SyncEntityLote             = "lote"
	SyncEntityPesagem          = "pesagem"
	SyncEntityMortalidade      = "mortalidade"
	SyncEntityRecebimentoRacao = "recebimento_racao"
	SyncEntityConsumoRacao     = "consumo_racao"
	SyncEntityConsumoAgua      = "consumo_agua"
	SyncEntityAmbiencia        = "ambiencia"
	SyncEntityChecklist        = "checklist"
)

// DefaultSyncRegistry registra as entidades do Granjex.
func DefaultSyncRegistry() *SyncRegistry {
	r := NewSyncRegistry()
	r.Register(SyncEntity{Name: SyncEntityGranja, Table: "granjas", Parent: SyncParentNone, ParentColumn: "id"})
	r.Register(SyncEntity{Name: SyncEntityGalpao, Table: "galpaos", Parent: SyncParentGranja, ParentColumn: "granja_id"})
	r.Register(SyncEntity{
		Name: SyncEntityLote, Table: "lotes", Parent: SyncParentGalpao, ParentColumn: "galpao_id",
		RecordSQL: `to_jsonb(x) || jsonb_build_object('galpao_nome', (SELECT g.nome FROM galpaos g WHERE g.id = x.galpao_id),
		              'tecnico_nome', (SELECT u.nome FROM usuarios u WHERE u.id = x.tecnico_id),
		              'intervalo_dias', ` + SQLIntervaloDias + `)`,
		Upsert:    upsertLote,
	})
	r.Register(SyncEntity{
		Name: SyncEntityPesagem, Table: "pesagens", Parent: SyncParentLote, ParentColumn: "lote_id", Deletable: true,
		RecordSQL: `to_jsonb(x) || jsonb_build_object('items', COALESCE((SELECT jsonb_agg(jsonb_build_object(
		              'id', i.id, 'quantidade', i.quantidade, 'peso_g', i.peso_g, 'peso_medio_g', i.peso_medio_g) ORDER BY i.created_at, i.id)
		              FROM pesagem_items i WHERE i.pesagem_id = x.id), '[]'::jsonb))`,
		Upsert: upsertPesagem,
	})
	r.Register(SyncEntity{Name: SyncEntityMortalidade, Table: "mortalidades", Parent: SyncParentLote, ParentColumn: "lote_id", Deletable: true, Upsert: upsertMortalidade})
	r.Register(SyncEntity{
		Name: SyncEntityRecebimentoRacao, Table: "feed_receipts", Parent: SyncParentLote, ParentColumn: "lote_id", Deletable: true,
		RecordSQL: `to_jsonb(x) || jsonb_build_object('tipo_racao_nome', (SELECT t.nome FROM tipos_racao t WHERE t.id = x.tipo_racao_id))`,
		Upsert:    upsertRecebimentoRacao,
	})
	r.Register(SyncEntity{Name: SyncEntityConsumoRacao, Table: "feed_consumptions", Parent: SyncParentLote, ParentColumn: "lote_id", Deletable: true, Upsert: upsertConsumoRacao})
	r.Register(SyncEntity{Name: SyncEntityConsumoAgua, Table: "water_consumptions", Parent: SyncParentLote, ParentColumn: "lote_id", Deletable: true, Upsert: upsertConsumoAgua})
	r.Register(SyncEntity{Name: SyncEntityAmbiencia, Table: "registros_ambientais", Parent: SyncParentLote, ParentColumn: "lote_id", Deletable: true, Upsert: upsertAmbiencia})
	r.Register(SyncEntity{
		Name: SyncEntityChecklist, Table: "checklists", Parent: SyncParentLote, ParentColumn: "lote_id",
		RecordSQL: `to_jsonb(x) || jsonb_build_object('porcentagem_conclusao', COALESCE((SELECT round(100.0 * count(*) FILTER (WHERE (it->>'completado')::boolean) / NULLIF(count(*), 0), 2)
		              FROM jsonb_array_elements(x.itens) it), 0))`,
		Upsert: upsertChecklist,
	})
	return r
}

// ── Lote ────────────────────────────────────────────────────────────────

type lotePayload struct {
	DataAlojamento    string   `json:"data_alojamento" validate:"required"`
	DataPrevistaAbate string   `json:"data_prevista_abate" validate:"required"`
	Quantidade        int      `json:"quantidade" validate:"required,gt=0"`
	Tipo              string   `json:"tipo" validate:"required,oneof=Femea Macho Misto"`
	Linhagem          *string  `json:"linhagem" validate:"omitempty,max=50"`
	PesoInicialG      *float64 `json:"peso_inicial_g" validate:"omitempty,gt=0"`
	// VazioJustificativa libera o alojamento antes do fim do vazio sanitario (I1).
	VazioJustificativa *string `json:"vazio_justificativa" validate:"omitempty,max=2000"`
	// Identificacao na integradora (D102). Sem cama_ciclo, usa a anterior + 1.
	CodigoIntegradora *string    `json:"codigo_integradora" validate:"omitempty,max=40"`
	TecnicoID         *uuid.UUID `json:"tecnico_id"`
	CamaCiclo         *int       `json:"cama_ciclo" validate:"omitempty,gte=1,lte=99"`
}

// HookAlojamento e a regra de vazio sanitario (I1) aplicada na criacao de lote
// pelo sync. E injetada pelo pacote operacional (RegistrarSync) para evitar
// ciclo de importacao; nil = sem a regra.
var HookAlojamento func(a *ApplyCtx, alojamento time.Time, justificativa *string) error

// HookFormacaoLote recalcula quantidade, tipo e linhagem do lote a partir das
// origens (D103) depois de uma edicao do lote. Injetado pelo operacional.
var HookFormacaoLote func(tx *gorm.DB, loteID uuid.UUID) error

// upsertLote: lote criado offline (SYNC-007) ou edicao dos dados basicos de
// um lote ativo. A finalizacao continua na rota REST (P2-A). Com origens
// (formacao do lote, D103), quantidade, tipo e linhagem vem delas.
func upsertLote(a *ApplyCtx) error {
	var p lotePayload
	if err := a.Decode(&p); err != nil {
		return err
	}
	aloj, err := parseSyncDate("data_alojamento", p.DataAlojamento)
	if err != nil {
		return err
	}
	abate, err := parseSyncDate("data_prevista_abate", p.DataPrevistaAbate)
	if err != nil {
		return err
	}
	if !abate.After(aloj) {
		return a.Reject(syncCodeValidation, "A data prevista de abate deve ser depois do alojamento.")
	}
	if err := ValidarTecnico(a.Tx, p.TecnicoID); err != nil {
		if errors.Is(err, ErrTecnicoInvalido) {
			return &opRejected{code: syncCodeValidation, message: "O técnico informado não existe.",
				details: map[string]interface{}{"tecnico_id": "tecnico"}}
		}
		return err
	}
	codigo := p.CodigoIntegradora
	if codigo != nil {
		s := strings.TrimSpace(*codigo)
		codigo = &s
		if s == "" {
			codigo = nil
		}
	}
	peso := 42.0
	if p.PesoInicialG != nil {
		peso = *p.PesoInicialG
	}
	if a.Exists {
		var status string
		if err := a.Tx.Raw(`SELECT status FROM lotes WHERE id = ?`, a.ID).Row().Scan(&status); err != nil {
			return err
		}
		if status != "ativo" {
			return a.Reject("LOTE_FINALIZADO", "Lote finalizado nao pode ser alterado.")
		}
		if err := a.Tx.Exec(`UPDATE lotes SET data_alojamento = ?, data_prevista_abate = ?, quantidade = ?, tipo = ?,
		                  linhagem = ?, peso_inicial_g = ?, codigo_integradora = ?, tecnico_id = ?,
		                  cama_ciclo = COALESCE(?, cama_ciclo), op_id = ? WHERE id = ?`,
			aloj, abate, p.Quantidade, p.Tipo, p.Linhagem, peso, codigo, p.TecnicoID, p.CamaCiclo, a.OpID, a.ID).Error; err != nil {
			return err
		}
		if HookFormacaoLote != nil {
			return HookFormacaoLote(a.Tx, a.ID)
		}
		return nil
	}
	if HookAlojamento != nil {
		if err := HookAlojamento(a, aloj, p.VazioJustificativa); err != nil {
			return err
		}
	}
	cama := p.CamaCiclo
	if cama == nil {
		n, err := CamaPadrao(a.Tx, a.ParentID, a.ID, aloj)
		if err != nil {
			return err
		}
		cama = &n
	}
	if err := a.Tx.Exec(`INSERT INTO lotes (id, usuario_id, galpao_id, data_alojamento, data_prevista_abate,
	                     quantidade, tipo, linhagem, peso_inicial_g, codigo_integradora, tecnico_id, cama_ciclo, op_id)
	                     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		a.ID, a.Galpao.UsuarioID, a.ParentID, aloj, abate, p.Quantidade, p.Tipo, p.Linhagem, peso, codigo, p.TecnicoID, cama, a.OpID).Error; err != nil {
		return err
	}
	a.Event(a.ID, "alojamento", map[string]interface{}{
		"quantidade": p.Quantidade, "tipo": p.Tipo, "linhagem": p.Linhagem,
		"data_alojamento": aloj.Format(syncDateLayout), "peso_inicial_g": peso,
	})
	return nil
}

// ── Pesagem ─────────────────────────────────────────────────────────────

// upsertPesagem grava a pesagem e substitui os itens (a pesagem e um todo).
// O payload e o mesmo do POST /lotes/:id/pesagens (D24, gramas): pesos_g
// (ave a ave) ou items com quantidade e peso_g (em grupo), mais metodo
// opcional. Totais, CV e uniformidade saem de MontarPesagem (P2-A).
func upsertPesagem(a *ApplyCtx) error {
	var req dto.CreatePesagemRequest
	if err := a.Decode(&req); err != nil {
		return err
	}
	data, err := parseSyncDate("data", req.Data)
	if err != nil {
		return err
	}
	if err := a.ValidarRegistro(data); err != nil {
		return err
	}
	p, err := MontarPesagem(a.ParentID, data, req)
	if err != nil {
		return dominioParaRejeicao(err)
	}
	if a.Exists {
		if err := a.Tx.Exec(`UPDATE pesagens SET data = ?, quantidade_total = ?, peso_total_g = ?, peso_medio_g = ?,
		                     metodo = ?, cv_pct = ?, uniformidade_pct = ?, op_id = ? WHERE id = ?`,
			data, p.QuantidadeTotal, int64(math.Round(p.PesoTotal)), p.PesoMedio, p.Metodo, p.CVPct, p.UniformidadePct, a.OpID, a.ID).Error; err != nil {
			return err
		}
		if err := a.Tx.Exec(`DELETE FROM pesagem_items WHERE pesagem_id = ?`, a.ID).Error; err != nil {
			return err
		}
	} else {
		if err := a.Tx.Exec(`INSERT INTO pesagens (id, lote_id, data, quantidade_total, peso_total_g, peso_medio_g,
		                     metodo, cv_pct, uniformidade_pct, op_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
			a.ID, a.ParentID, data, p.QuantidadeTotal, int64(math.Round(p.PesoTotal)), p.PesoMedio,
			p.Metodo, p.CVPct, p.UniformidadePct, a.OpID).Error; err != nil {
			return err
		}
		a.Event(a.ParentID, "pesagem", map[string]interface{}{
			"data": data.Format(syncDateLayout), "quantidade": p.QuantidadeTotal, "metodo": p.Metodo,
			"peso_total_g": p.PesoTotal, "peso_medio_g": p.PesoMedio,
		})
	}
	for i, it := range p.Items {
		// created_at crescente preserva a ordem das amostras.
		if err := a.Tx.Exec(`INSERT INTO pesagem_items (id, pesagem_id, quantidade, peso_g, peso_medio_g, created_at)
		                     VALUES (?, ?, ?, ?, ?, clock_timestamp() + (? * interval '1 microsecond'))`,
			uuid.New(), a.ID, it.Quantidade, int64(math.Round(it.Peso)), roundTo(it.PesoMedio, 2), i).Error; err != nil {
			return err
		}
	}
	return nil
}

// ── Mortalidade ─────────────────────────────────────────────────────────

type mortalidadePayload struct {
	Data       string  `json:"data" validate:"required"`
	Quantidade int     `json:"quantidade" validate:"required,gt=0"`
	Causa      string  `json:"causa" validate:"omitempty,max=60"`
	Observacao *string `json:"observacao" validate:"omitempty,max=2000"`
	FotoURL    *string `json:"foto_url" validate:"omitempty,max=1000"`
}

func upsertMortalidade(a *ApplyCtx) error {
	var p mortalidadePayload
	if err := a.Decode(&p); err != nil {
		return err
	}
	data, err := parseSyncDate("data", p.Data)
	if err != nil {
		return err
	}
	if p.Causa == "" {
		p.Causa = model.CausaIndefinida
	}
	if err := a.validarCausa(p.Causa); err != nil {
		return err
	}
	if err := a.ValidarMortalidade(data, p.Quantidade); err != nil {
		return err
	}
	if a.Exists {
		return a.Tx.Exec(`UPDATE mortalidades SET data = ?, quantidade = ?, causa = ?, observacao = ?, foto_url = ?, op_id = ? WHERE id = ?`,
			data, p.Quantidade, p.Causa, p.Observacao, p.FotoURL, a.OpID, a.ID).Error
	}
	if err := a.Tx.Exec(`INSERT INTO mortalidades (id, lote_id, data, quantidade, causa, observacao, foto_url, op_id)
	                     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`, a.ID, a.ParentID, data, p.Quantidade, p.Causa, p.Observacao, p.FotoURL, a.OpID).Error; err != nil {
		return err
	}
	a.Event(a.ParentID, "mortalidade", map[string]interface{}{
		"data": data.Format(syncDateLayout), "quantidade": p.Quantidade, "causa": p.Causa,
	})
	return nil
}

// ── Racao ───────────────────────────────────────────────────────────────

type recebimentoRacaoPayload struct {
	TipoRacaoID     *uuid.UUID `json:"tipo_racao_id"`
	TipoRacaoNome   *string    `json:"tipo_racao_nome" validate:"omitempty,max=100"`
	QuantidadeKg    float64    `json:"quantidade_kg" validate:"required,gt=0"`
	DataRecebimento string     `json:"data_recebimento" validate:"required"`
	Fornecedor      *string    `json:"fornecedor" validate:"omitempty,max=200"`
	LoteRacao       *string    `json:"lote_racao" validate:"omitempty,max=100"`
	Origem          string     `json:"origem" validate:"omitempty,oneof=compra remanescente_anterior"`
}

func upsertRecebimentoRacao(a *ApplyCtx) error {
	var p recebimentoRacaoPayload
	if err := a.Decode(&p); err != nil {
		return err
	}
	data, err := parseSyncDate("data_recebimento", p.DataRecebimento)
	if err != nil {
		return err
	}
	// A sobra final e lancada pelo fechamento do lote (D22), nunca avulsa.
	if err := a.ValidarRegistro(data); err != nil {
		return err
	}
	if p.Origem == "" {
		p.Origem = "compra"
	}
	tipo := p.TipoRacaoID
	if tipo == nil && p.TipoRacaoNome != nil && strings.TrimSpace(*p.TipoRacaoNome) != "" {
		// Row().Scan: o Scan do GORM trata uuid.UUID ([16]byte) como array de uint8 e falha.
		var id uuid.UUID
		err := a.Tx.Raw(`SELECT id FROM tipos_racao WHERE lower(nome) = lower(?)`, strings.TrimSpace(*p.TipoRacaoNome)).Row().Scan(&id)
		if errors.Is(err, sql.ErrNoRows) {
			return &opRejected{code: syncCodeValidation, message: "Tipo de racao desconhecido.",
				details: map[string]interface{}{"tipo_racao_nome": "oneof"}}
		}
		if err != nil {
			return err
		}
		tipo = &id
	}
	if a.Exists {
		return a.Tx.Exec(`UPDATE feed_receipts SET tipo_racao_id = ?, quantidade_kg = ?, data_recebimento = ?, fornecedor = ?,
		                  lote_racao = ?, origem = ?, op_id = ? WHERE id = ?`,
			tipo, p.QuantidadeKg, data, p.Fornecedor, p.LoteRacao, p.Origem, a.OpID, a.ID).Error
	}
	return a.Tx.Exec(`INSERT INTO feed_receipts (id, lote_id, tipo_racao_id, quantidade_kg, data_recebimento, fornecedor, lote_racao, origem, op_id)
	                  VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		a.ID, a.ParentID, tipo, p.QuantidadeKg, data, p.Fornecedor, p.LoteRacao, p.Origem, a.OpID).Error
}

type consumoRacaoPayload struct {
	Data         string  `json:"data" validate:"required"`
	QuantidadeKg float64 `json:"quantidade_kg" validate:"required,gt=0"`
}

func upsertConsumoRacao(a *ApplyCtx) error {
	var p consumoRacaoPayload
	if err := a.Decode(&p); err != nil {
		return err
	}
	data, err := parseSyncDate("data", p.Data)
	if err != nil {
		return err
	}
	if err := a.ValidarRegistro(data); err != nil {
		return err
	}
	if a.Exists {
		return a.Tx.Exec(`UPDATE feed_consumptions SET data = ?, quantidade_kg = ?, op_id = ? WHERE id = ?`,
			data, p.QuantidadeKg, a.OpID, a.ID).Error
	}
	return a.Tx.Exec(`INSERT INTO feed_consumptions (id, lote_id, data, quantidade_kg, op_id) VALUES (?, ?, ?, ?, ?)`,
		a.ID, a.ParentID, data, p.QuantidadeKg, a.OpID).Error
}

// ── Agua ────────────────────────────────────────────────────────────────

type consumoAguaPayload struct {
	Data             string  `json:"data" validate:"required"`
	QuantidadeLitros float64 `json:"quantidade_litros" validate:"required,gt=0"`
}

func upsertConsumoAgua(a *ApplyCtx) error {
	var p consumoAguaPayload
	if err := a.Decode(&p); err != nil {
		return err
	}
	data, err := parseSyncDate("data", p.Data)
	if err != nil {
		return err
	}
	if err := a.ValidarRegistro(data); err != nil {
		return err
	}
	if a.Exists {
		return a.Tx.Exec(`UPDATE water_consumptions SET data = ?, quantidade_litros = ?, op_id = ? WHERE id = ?`,
			data, p.QuantidadeLitros, a.OpID, a.ID).Error
	}
	return a.Tx.Exec(`INSERT INTO water_consumptions (id, lote_id, data, quantidade_litros, op_id) VALUES (?, ?, ?, ?, ?)`,
		a.ID, a.ParentID, data, p.QuantidadeLitros, a.OpID).Error
}

// ── Ambiencia ───────────────────────────────────────────────────────────

type ambienciaPayload struct {
	Data           string   `json:"data" validate:"required"`
	TemperaturaMin *float64 `json:"temperatura_min" validate:"omitempty,gte=-20,lte=60"`
	TemperaturaMax *float64 `json:"temperatura_max" validate:"omitempty,gte=-20,lte=60"`
	UmidadeMin     *float64 `json:"umidade_min" validate:"omitempty,gte=0,lte=100"`
	UmidadeMax     *float64 `json:"umidade_max" validate:"omitempty,gte=0,lte=100"`
}

func upsertAmbiencia(a *ApplyCtx) error {
	var p ambienciaPayload
	if err := a.Decode(&p); err != nil {
		return err
	}
	data, err := parseSyncDate("data", p.Data)
	if err != nil {
		return err
	}
	if a.Exists {
		return a.Tx.Exec(`UPDATE registros_ambientais SET data = ?, temperatura_min = ?, temperatura_max = ?, umidade_min = ?,
		                  umidade_max = ?, op_id = ? WHERE id = ?`,
			data, p.TemperaturaMin, p.TemperaturaMax, p.UmidadeMin, p.UmidadeMax, a.OpID, a.ID).Error
	}
	return a.Tx.Exec(`INSERT INTO registros_ambientais (id, lote_id, data, temperatura_min, temperatura_max, umidade_min, umidade_max, origem, op_id)
	                  VALUES (?, ?, ?, ?, ?, ?, ?, 'manual', ?)`,
		a.ID, a.ParentID, data, p.TemperaturaMin, p.TemperaturaMax, p.UmidadeMin, p.UmidadeMax, a.OpID).Error
}

// ── Checklist ───────────────────────────────────────────────────────────

type checklistItemPayload struct {
	Descricao  string  `json:"descricao" validate:"required,max=300"`
	Completado bool    `json:"completado"`
	Observacao *string `json:"observacao,omitempty" validate:"omitempty,max=2000"`
	// MidiaID e a foto (midia contexto checklist do mesmo lote, 000301).
	MidiaID *uuid.UUID `json:"midia_id,omitempty"`
}

type checklistPayload struct {
	Data  string                 `json:"data" validate:"required"`
	Itens []checklistItemPayload `json:"itens" validate:"required,min=1,max=100,dive"`
}

// upsertChecklist: um checklist por lote e dia (UNIQUE). Se outro aparelho ja
// criou o do dia com outro id, os itens deste envio vencem (LWW, D31), o
// conflito vai para o log e a resposta devolve o id do servidor para o
// aparelho trocar o seu. A data de um checklist existente nao muda.
func upsertChecklist(a *ApplyCtx) error {
	var p checklistPayload
	if err := a.Decode(&p); err != nil {
		return err
	}
	var fotos []uuid.UUID
	for _, it := range p.Itens {
		if it.MidiaID != nil {
			fotos = append(fotos, *it.MidiaID)
		}
	}
	if err := ValidarMidias(context.Background(), a.Tx, fotos, AlvoMidia{LoteID: &a.ParentID}, uuid.Nil, ContextoChecklist); err != nil {
		if errors.Is(err, ErrMidiaReferencia) {
			return &opRejected{code: syncCodeValidation, message: "Foto invalida: envie a foto com contexto checklist neste lote.",
				details: map[string]interface{}{"itens.midia_id": "midia"}}
		}
		return err
	}
	data, err := parseSyncDate("data", p.Data)
	if err != nil {
		return err
	}
	completo := true
	for _, it := range p.Itens {
		completo = completo && it.Completado
	}
	itens, err := json.Marshal(p.Itens)
	if err != nil {
		return err
	}
	if a.Exists {
		return a.Tx.Exec(`UPDATE checklists SET itens = ?::jsonb, completado = ?, op_id = ? WHERE id = ?`,
			string(itens), completo, a.OpID, a.ID).Error
	}
	res := a.Tx.Exec(`INSERT INTO checklists (id, lote_id, data, itens, completado, op_id) VALUES (?, ?, ?, ?::jsonb, ?, ?)
	                  ON CONFLICT (lote_id, data) DO NOTHING`, a.ID, a.ParentID, data, string(itens), completo, a.OpID)
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 1 {
		return nil
	}
	var existente uuid.UUID
	if err := a.Tx.Raw(`SELECT id FROM checklists WHERE lote_id = ? AND data = ? FOR UPDATE`, a.ParentID, data).Row().Scan(&existente); err != nil {
		return err
	}
	old, err := a.Record(existente)
	if err != nil {
		return err
	}
	if err := a.Tx.Exec(`UPDATE checklists SET itens = ?::jsonb, completado = ?, op_id = ? WHERE id = ?`,
		string(itens), completo, a.OpID, existente).Error; err != nil {
		return err
	}
	a.ResultID, a.Resolution, a.Overwritten = existente, syncResolucaoMesmo, old
	return nil
}

// acao e a acao de authz exigida para escrever na entidade: Registro (editor,
// dono e operador) para registros de campo, Write nos demais.
func (e *SyncEntity) acao() authz.Action {
	if e.Registro {
		return authz.Registro
	}
	return authz.Write
}
