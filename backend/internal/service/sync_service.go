package service

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"gorm.io/gorm"
)

// Protocolo do sync offline-first (D30, D31). Documentacao completa e o
// passo a passo para registrar uma entidade nova: docs/sync.md.

// Limites do protocolo.
const (
	SyncMaxOpsPorPush   = 200
	SyncPullLimitPadrao = 500
	SyncPullLimitMaximo = 1000
	SyncActionUpsert    = "upsert"
	SyncActionDelete    = "delete"
	SyncStatusApplied   = "applied"
	SyncStatusDuplicate = "duplicate"
	SyncStatusRejected  = "rejected"
	SyncStatusError     = "error"
	// SyncStatusBlocked (D97): a assinatura do dono bloqueou a escrita. O
	// aparelho guarda a operacao (nao descarta) e reenvia quando a conta for
	// regularizada; leitura e pull continuam normais.
	SyncStatusBlocked    = "blocked"
	syncResolucaoLWW     = "lww"
	syncResolucaoMesmo   = "merge_mesmo_dia"
	syncDateLayout       = "2006-01-02"
	syncCodeValidation   = "VALIDATION_ERROR"
	syncCodeNotFound     = "NOT_FOUND"
	syncCodeForbidden    = "FORBIDDEN"
	syncCodeInternal     = "INTERNAL_ERROR"
	syncCodeExcluido     = "REGISTRO_EXCLUIDO"
	syncCodeReadOnly     = "ENTIDADE_SOMENTE_LEITURA"
	syncCodeNaoExcluivel = "EXCLUSAO_NAO_PERMITIDA"
)

// SyncPullSettle e a janela de assentamento do pull (ver
// SyncRepository.Pull). Variavel para os testes de integracao a zerarem.
var SyncPullSettle = 2 * time.Second

// SyncOp e uma operacao enviada pelo aparelho.
type SyncOp struct {
	OpID        uuid.UUID       `json:"op_id"`
	Entity      string          `json:"entity"`
	Action      string          `json:"action"`
	ID          uuid.UUID       `json:"id"`
	BaseVersion *time.Time      `json:"base_version,omitempty"`
	ClientTS    *time.Time      `json:"client_ts,omitempty"`
	Payload     json.RawMessage `json:"payload,omitempty"`
}

// SyncPushRequest e o corpo de POST /sync/push.
type SyncPushRequest struct {
	DeviceID *uuid.UUID `json:"device_id,omitempty"`
	Ops      []SyncOp   `json:"ops"`
}

// SyncOpError descreve uma rejeicao (permanente) ou erro (transitorio).
type SyncOpError struct {
	Code    string                 `json:"code"`
	Message string                 `json:"message"`
	Details map[string]interface{} `json:"details,omitempty"`
}

// SyncOpResult e o resultado de uma operacao, na mesma ordem do pedido.
//
//	applied    aplicada agora (conflict=true: houve edicao concorrente,
//	           resolvida por "ultimo a escrever vence" e registrada no log)
//	duplicate  op_id ja aplicado antes (reenvio); nada foi gravado de novo
//	rejected   recusa permanente (validacao, permissao, registro excluido);
//	           o aparelho nao deve reenviar
//	error      falha transitoria do servidor; o aparelho reenvia com backoff
//	blocked    escrita bloqueada pela cobranca (D97); o aparelho guarda e
//	           reenvia depois da regularizacao
type SyncOpResult struct {
	OpID          uuid.UUID       `json:"op_id"`
	Entity        string          `json:"entity"`
	ID            uuid.UUID       `json:"id"`
	Status        string          `json:"status"`
	Conflict      bool            `json:"conflict,omitempty"`
	ServerVersion *time.Time      `json:"server_version,omitempty"`
	Record        json.RawMessage `json:"record,omitempty"`
	Error         *SyncOpError    `json:"error,omitempty"`
}

// SyncPushResponse e a resposta de POST /sync/push.
type SyncPushResponse struct {
	Results    []SyncOpResult `json:"results"`
	ServerTime time.Time      `json:"server_time"`
}

// SyncChange e uma mudanca do pull.
type SyncChange struct {
	Entity    string          `json:"entity"`
	ID        uuid.UUID       `json:"id"`
	Deleted   bool            `json:"deleted"`
	UpdatedAt time.Time       `json:"updated_at"`
	Record    json.RawMessage `json:"record,omitempty"`
}

// SyncPullResponse e a resposta de GET /sync/pull.
type SyncPullResponse struct {
	Changes    []SyncChange `json:"changes"`
	Cursor     string       `json:"cursor"`
	HasMore    bool         `json:"has_more"`
	Granjas    []uuid.UUID  `json:"granjas"`
	ServerTime time.Time    `json:"server_time"`
}

// ErrSyncCursorInvalido: cursor do pull ilegivel.
var ErrSyncCursorInvalido = errors.New("cursor de sync invalido")

// SyncEventRecorder registra eventos de rastreabilidade (BlockchainService).
type SyncEventRecorder interface {
	RegistrarEvento(loteID uuid.UUID, evento string, dados interface{}) error
}

// SyncService aplica o push e monta o pull.
type SyncService struct {
	repo     *repository.SyncRepository
	az       *authz.Authorizer
	events   SyncEventRecorder
	logger   *slog.Logger
	validate *validator.Validate
	registry *SyncRegistry
	dominio  *IndicadoresService // regras do P2-A (sync_dominio.go)
}

// NewSyncService cria o service com as entidades padrao (DefaultSyncRegistry).
func NewSyncService(repo *repository.SyncRepository, az *authz.Authorizer, events SyncEventRecorder, logger *slog.Logger) *SyncService {
	return &SyncService{
		repo:     repo,
		az:       az,
		events:   events,
		logger:   logger,
		validate: validator.New(),
		registry: DefaultSyncRegistry(),
	}
}

// opRejected e uma recusa permanente de uma operacao.
type opRejected struct {
	code    string
	message string
	details map[string]interface{}
	record  json.RawMessage
}

func (e *opRejected) Error() string { return e.code + ": " + e.message }

func reject(code, msg string) *opRejected { return &opRejected{code: code, message: msg} }

var errOpDuplicada = errors.New("op_id ja aplicado")

// Push aplica as operacoes em ordem, cada uma na sua transacao.
func (s *SyncService) Push(ctx context.Context, userID uuid.UUID, req SyncPushRequest) (*SyncPushResponse, error) {
	results := make([]SyncOpResult, 0, len(req.Ops))
	for _, op := range req.Ops {
		results = append(results, s.applyOp(ctx, userID, req.DeviceID, op))
	}
	now, err := s.repo.ServerNow(ctx)
	if err != nil {
		now = time.Now().UTC()
	}
	return &SyncPushResponse{Results: results, ServerTime: now}, nil
}

// syncEvent e um evento de rastreabilidade a registrar depois do commit.
type syncEvent struct {
	loteID uuid.UUID
	evento string
	dados  map[string]interface{}
}

// ApplyCtx e o contexto que o service entrega ao Upsert de uma entidade.
type ApplyCtx struct {
	Tx       *gorm.DB
	OpID     uuid.UUID
	ID       uuid.UUID
	Exists   bool // a linha ja existe (e nao e tombstone): e uma edicao
	ParentID uuid.UUID
	Galpao   *model.Galpao // pai autorizado, quando a entidade e filha de galpao
	Lote     *model.Lote   // pai autorizado, quando a entidade e filha de lote
	Payload  json.RawMessage
	UserID   uuid.UUID      // usuario que enviou a operacao
	Decision authz.Decision // papel do usuario na granja (preenchido pela autorizacao)

	validate *validator.Validate
	repo     *repository.SyncRepository
	dominio  *IndicadoresService
	table    repository.SyncTable

	// Saidas opcionais.
	ResultID    uuid.UUID       // id final, quando difere do pedido (merge do mesmo dia)
	Resolution  string          // resolucao de conflito feita pela propria entidade
	Overwritten json.RawMessage // versao sobrescrita nessa resolucao
	event       *syncEvent
	depois      []func(context.Context)
}

// Decode le o payload na struct e valida as tags `validate`.
func (a *ApplyCtx) Decode(dst interface{}) error {
	if len(a.Payload) == 0 {
		return reject(syncCodeValidation, "Payload ausente.")
	}
	if err := json.Unmarshal(a.Payload, dst); err != nil {
		return reject(syncCodeValidation, "Payload invalido: "+err.Error())
	}
	if err := a.validate.Struct(dst); err != nil {
		var ve validator.ValidationErrors
		if errors.As(err, &ve) {
			details := map[string]interface{}{}
			for _, fe := range ve {
				details[fe.Field()] = fe.Tag()
			}
			return &opRejected{code: syncCodeValidation, message: "Dados invalidos.", details: details}
		}
		return reject(syncCodeValidation, "Dados invalidos.")
	}
	return nil
}

// Reject devolve uma recusa permanente para a entidade usar.
func (a *ApplyCtx) Reject(code, msg string) error { return reject(code, msg) }

// Event agenda um evento de rastreabilidade para depois do commit.
func (a *ApplyCtx) Event(loteID uuid.UUID, evento string, dados map[string]interface{}) {
	a.event = &syncEvent{loteID: loteID, evento: evento, dados: dados}
}

// DepoisDoCommit agenda f para depois que a operacao for gravada (ex.: avisar
// o chat ao vivo e notificar, D128). Nao roda se a operacao for recusada.
func (a *ApplyCtx) DepoisDoCommit(f func(context.Context)) {
	a.depois = append(a.depois, f)
}

// Record le a versao atual de uma linha desta entidade.
func (a *ApplyCtx) Record(id uuid.UUID) (json.RawMessage, error) {
	return a.repo.Record(a.Tx, a.table, id)
}

func (s *SyncService) applyOp(ctx context.Context, userID uuid.UUID, deviceID *uuid.UUID, op SyncOp) SyncOpResult {
	res := SyncOpResult{OpID: op.OpID, Entity: op.Entity, ID: op.ID}
	fail := func(err error) SyncOpResult {
		var eb *authz.EscritaBloqueadaError
		if errors.As(err, &eb) {
			res.Status = SyncStatusBlocked
			res.Error = &SyncOpError{Code: authz.CodeEscritaBloqueada, Message: eb.Mensagem,
				Details: map[string]interface{}{"situacao": eb.Situacao}}
			return res
		}
		var rj *opRejected
		if errors.As(err, &rj) {
			res.Status = SyncStatusRejected
			res.Error = &SyncOpError{Code: rj.code, Message: rj.message, Details: rj.details}
			res.Record = rj.record
			return res
		}
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && (strings.HasPrefix(pgErr.Code, "23") || strings.HasPrefix(pgErr.Code, "22")) {
			// Restricao do banco (CHECK, FK, UNIQUE) ou dado fora do tipo:
			// reenviar nao resolve.
			res.Status = SyncStatusRejected
			res.Error = &SyncOpError{Code: syncCodeValidation, Message: "Dados recusados pelo banco.",
				Details: map[string]interface{}{"constraint": pgErr.ConstraintName}}
			return res
		}
		s.logger.Error("sync: erro ao aplicar operacao", slog.String("entity", op.Entity), slog.Any("error", err))
		res.Status = SyncStatusError
		res.Error = &SyncOpError{Code: syncCodeInternal, Message: "Erro temporario no servidor. A operação será reenviada."}
		return res
	}

	if op.OpID == uuid.Nil || op.ID == uuid.Nil {
		return fail(reject(syncCodeValidation, "op_id e id sao obrigatorios (UUID gerado no aparelho)."))
	}
	spec, ok := s.registry.Get(op.Entity)
	if !ok {
		return fail(reject("ENTIDADE_DESCONHECIDA", "Entidade desconhecida: "+op.Entity))
	}
	if op.Action != SyncActionUpsert && op.Action != SyncActionDelete {
		return fail(reject(syncCodeValidation, "action deve ser upsert ou delete."))
	}
	if spec.Upsert == nil {
		return fail(reject(syncCodeReadOnly, "Esta entidade so e lida pelo aparelho."))
	}
	table := spec.table()

	var (
		conflict  bool
		resultID  = op.ID
		record    json.RawMessage
		version   *time.Time
		event     *syncEvent
		rejection *opRejected
		depois    []func(context.Context)
	)
	err := s.repo.DB().WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		inserted, err := s.repo.InsertOp(tx, op.OpID, userID, deviceID, spec.Name, op.ID, op.Action)
		if err != nil {
			return err
		}
		if !inserted {
			return errOpDuplicada
		}

		state, err := s.repo.RowState(tx, table, op.ID, true)
		if err != nil {
			return err
		}
		payloadParent, err := parentFromPayload(op.Payload, spec.ParentColumn)
		if err != nil {
			return err
		}
		parentID := payloadParent
		if state.Found {
			parentID = state.ParentID
		} else if op.Action == SyncActionDelete {
			return reject(syncCodeNotFound, "Registro nao encontrado.")
		}
		if parentID == uuid.Nil {
			return &opRejected{code: syncCodeValidation, message: "Campo obrigatorio ausente.",
				details: map[string]interface{}{spec.ParentColumn: "required"}}
		}

		actx := &ApplyCtx{UserID: userID, Tx: tx, OpID: op.OpID, ID: op.ID, Exists: state.Found && state.DeletedAt == nil,
			ParentID: parentID, Payload: op.Payload, validate: s.validate, repo: s.repo, table: table, dominio: s.dominio}
		// Autoriza no pai ATUAL da linha antes de qualquer outra resposta, para
		// nao revelar a existencia de registros alheios.
		if err := s.authorize(ctx, userID, spec, parentID, actx); err != nil {
			return err
		}
		if state.Found && payloadParent != uuid.Nil && payloadParent != state.ParentID {
			return reject("PAI_IMUTAVEL", "O registro nao pode mudar de "+spec.ParentColumn+".")
		}

		if state.Found && state.DeletedAt != nil {
			rec, _ := s.repo.Record(tx, table, op.ID)
			if op.Action == SyncActionDelete {
				// Excluir de novo e idempotente.
				record, version = rec, &state.UpdatedAt
				return s.repo.FinishOp(tx, op.OpID, op.ID, false)
			}
			// Tombstone e definitivo: edicao de registro excluido nao o ressuscita.
			return &opRejected{code: syncCodeExcluido, message: "O registro foi excluido em outro aparelho.", record: rec}
		}

		// Edicao sobre versao que o aparelho nao viu: LWW pelo relogio do servidor (D31).
		var overwritten json.RawMessage
		if state.Found && (op.BaseVersion == nil || state.UpdatedAt.After(*op.BaseVersion)) {
			conflict = true
			if overwritten, err = s.repo.Record(tx, table, op.ID); err != nil {
				return err
			}
		}

		switch op.Action {
		case SyncActionDelete:
			if !spec.Deletable {
				return reject(syncCodeNaoExcluivel, "Este registro nao pode ser excluido pelo aparelho.")
			}
			if s.dominio != nil && actx.Lote != nil && !actx.Lote.IsAtivo() {
				return reject(CodeLoteFinalizado, "Lote finalizado: os registros sao somente leitura.")
			}
			if err := s.repo.SoftDelete(tx, table, op.ID, op.OpID); err != nil {
				return err
			}
			if spec.AfterDelete != nil {
				if err := spec.AfterDelete(actx); err != nil {
					return err
				}
			}
		default:
			if err := spec.Upsert(actx); err != nil {
				return err
			}
			if actx.ResultID != uuid.Nil {
				resultID = actx.ResultID
			}
			if actx.Resolution != "" {
				conflict, overwritten = true, actx.Overwritten
			}
			event = actx.event
			depois = actx.depois
		}

		rec, err := s.repo.Record(tx, table, resultID)
		if err != nil {
			return err
		}
		after, err := s.repo.RowState(tx, table, resultID, false)
		if err != nil {
			return err
		}
		record, version = rec, &after.UpdatedAt

		if conflict {
			resolution := syncResolucaoLWW
			if actx.Resolution != "" {
				resolution = actx.Resolution
			}
			var incoming json.RawMessage
			if len(op.Payload) > 0 && json.Valid(op.Payload) {
				incoming = op.Payload
			}
			serverVersion := state.UpdatedAt
			if !state.Found {
				serverVersion = after.UpdatedAt
			}
			if err := s.repo.InsertConflict(tx, repository.SyncConflict{
				OpID: op.OpID, UsuarioID: userID, DeviceID: deviceID, Entity: spec.Name, EntityID: resultID,
				BaseVersion: op.BaseVersion, ServerVersion: serverVersion, Resolution: resolution,
				Overwritten: overwritten, Incoming: incoming,
			}); err != nil {
				return err
			}
		}
		return s.repo.FinishOp(tx, op.OpID, resultID, conflict)
	})

	switch {
	case errors.Is(err, errOpDuplicada):
		return s.duplicate(ctx, userID, op, res)
	case errors.As(err, &rejection):
		return fail(rejection)
	case err != nil:
		return fail(err)
	}

	if event != nil && s.events != nil {
		if err := s.events.RegistrarEvento(event.loteID, event.evento, event.dados); err != nil {
			s.logger.Warn("sync: falha ao registrar evento de rastreabilidade", slog.Any("error", err))
		}
	}
	for _, f := range depois {
		f(context.WithoutCancel(ctx))
	}
	res.Status = SyncStatusApplied
	res.ID = resultID
	res.Conflict = conflict
	res.Record = record
	res.ServerVersion = version
	return res
}

// duplicate responde o reenvio de um op_id ja aplicado, com a versao atual.
func (s *SyncService) duplicate(ctx context.Context, userID uuid.UUID, op SyncOp, res SyncOpResult) SyncOpResult {
	prev, err := s.repo.GetOp(ctx, op.OpID)
	if err != nil {
		s.logger.Error("sync: erro ao ler operacao duplicada", slog.Any("error", err))
		res.Status = SyncStatusError
		res.Error = &SyncOpError{Code: syncCodeInternal, Message: "Erro temporario no servidor."}
		return res
	}
	if prev.UsuarioID != userID {
		// op_id de outro usuario: nao revela nada sobre a operacao alheia.
		res.Status = SyncStatusRejected
		res.Error = &SyncOpError{Code: "OP_ID_REUTILIZADO", Message: "op_id já usado. Gere um novo UUID para a operação."}
		return res
	}
	res.Status = SyncStatusDuplicate
	res.Entity = prev.Entity
	res.ID = prev.EntityID
	res.Conflict = prev.Conflict
	spec, ok := s.registry.Get(prev.Entity)
	if !ok {
		return res
	}
	table := spec.table()
	db := s.repo.DB().WithContext(ctx)
	state, err := s.repo.RowState(db, table, prev.EntityID, false)
	if err != nil || !state.Found {
		return res
	}
	// A versao atual so volta se o usuario ainda le o registro.
	if err := s.authorizeRead(ctx, userID, spec, state.ParentID); err != nil {
		return res
	}
	if rec, err := s.repo.Record(db, table, prev.EntityID); err == nil {
		res.Record = rec
		res.ServerVersion = &state.UpdatedAt
	}
	return res
}

// authorize verifica escrita no pai (SEC-022) e guarda o pai autorizado.
func (s *SyncService) authorize(ctx context.Context, userID uuid.UUID, spec *SyncEntity, parentID uuid.UUID, actx *ApplyCtx) error {
	var err error
	switch spec.Parent {
	case SyncParentLote:
		actx.Lote, actx.Decision, err = s.az.Lote(ctx, userID, parentID, spec.acaoLote())
	case SyncParentGalpao:
		actx.Galpao, actx.Decision, err = s.az.Galpao(ctx, userID, parentID, spec.acao())
	case SyncParentGranja, SyncParentNone:
		_, actx.Decision, err = s.az.Granja(ctx, userID, parentID, spec.acao())
	default:
		err = fmt.Errorf("pai desconhecido para %s", spec.Name)
	}
	return mapAuthzErr(err)
}

func (s *SyncService) authorizeRead(ctx context.Context, userID uuid.UUID, spec *SyncEntity, parentID uuid.UUID) error {
	var err error
	switch spec.Parent {
	case SyncParentLote:
		_, _, err = s.az.Lote(ctx, userID, parentID, authz.Read)
	case SyncParentGalpao:
		_, _, err = s.az.Galpao(ctx, userID, parentID, authz.Read)
	default:
		_, _, err = s.az.Granja(ctx, userID, parentID, authz.Read)
	}
	return err
}

func mapAuthzErr(err error) error {
	switch {
	case err == nil:
		return nil
	case errors.Is(err, authz.ErrEscritaBloqueada):
		return err // fail() responde "blocked" (D97)
	case errors.Is(err, authz.ErrNotFound):
		return reject(syncCodeNotFound, "Registro pai nao encontrado.")
	case errors.Is(err, authz.ErrForbidden):
		return reject(syncCodeForbidden, "Voce nao tem permissao para alterar este registro.")
	}
	return err
}

// parentFromPayload le o id do pai no payload (uuid.Nil quando ausente).
func parentFromPayload(payload json.RawMessage, column string) (uuid.UUID, error) {
	if len(payload) == 0 || column == "" {
		return uuid.Nil, nil
	}
	var m map[string]json.RawMessage
	if err := json.Unmarshal(payload, &m); err != nil {
		return uuid.Nil, reject(syncCodeValidation, "Payload deve ser um objeto JSON.")
	}
	raw, ok := m[column]
	if !ok || string(raw) == "null" {
		return uuid.Nil, nil
	}
	var s string
	if err := json.Unmarshal(raw, &s); err != nil {
		return uuid.Nil, reject(syncCodeValidation, column+" invalido.")
	}
	id, err := uuid.Parse(s)
	if err != nil {
		return uuid.Nil, reject(syncCodeValidation, column+" invalido.")
	}
	return id, nil
}

// Pull devolve as mudancas posteriores ao cursor ("" = carga completa).
func (s *SyncService) Pull(ctx context.Context, userID uuid.UUID, cursor string, limit int) (*SyncPullResponse, error) {
	if limit <= 0 {
		limit = SyncPullLimitPadrao
	}
	if limit > SyncPullLimitMaximo {
		limit = SyncPullLimitMaximo
	}
	var cur *repository.PullCursor
	if cursor != "" {
		c, err := DecodeSyncCursor(cursor)
		if err != nil {
			return nil, err
		}
		cur = &c
	}
	rows, err := s.repo.Pull(ctx, userID, s.registry.tables(), cur, limit+1, SyncPullSettle)
	if err != nil {
		return nil, err
	}
	hasMore := len(rows) > limit
	if hasMore {
		rows = rows[:limit]
	}
	out := &SyncPullResponse{Changes: make([]SyncChange, 0, len(rows)), Cursor: cursor, HasMore: hasMore}
	for _, r := range rows {
		out.Changes = append(out.Changes, SyncChange{Entity: r.Entity, ID: r.ID, Deleted: r.Deleted, UpdatedAt: r.UpdatedAt, Record: r.Record})
	}
	if n := len(rows); n > 0 {
		last := rows[n-1]
		out.Cursor = EncodeSyncCursor(repository.PullCursor{UpdatedAt: last.UpdatedAt, Entity: last.Entity, ID: last.ID})
	}
	if out.Granjas, err = s.repo.VisibleGranjas(ctx, userID); err != nil {
		return nil, err
	}
	if out.ServerTime, err = s.repo.ServerNow(ctx); err != nil {
		return nil, err
	}
	return out, nil
}

// EncodeSyncCursor serializa o cursor (opaco para o aparelho).
func EncodeSyncCursor(c repository.PullCursor) string {
	raw := c.UpdatedAt.UTC().Format(time.RFC3339Nano) + "|" + c.Entity + "|" + c.ID.String()
	return base64.RawURLEncoding.EncodeToString([]byte(raw))
}

// DecodeSyncCursor le o cursor.
func DecodeSyncCursor(s string) (repository.PullCursor, error) {
	raw, err := base64.RawURLEncoding.DecodeString(s)
	if err != nil {
		return repository.PullCursor{}, ErrSyncCursorInvalido
	}
	parts := strings.SplitN(string(raw), "|", 3)
	if len(parts) != 3 {
		return repository.PullCursor{}, ErrSyncCursorInvalido
	}
	ts, err := time.Parse(time.RFC3339Nano, parts[0])
	if err != nil {
		return repository.PullCursor{}, ErrSyncCursorInvalido
	}
	id, err := uuid.Parse(parts[2])
	if err != nil {
		return repository.PullCursor{}, ErrSyncCursorInvalido
	}
	return repository.PullCursor{UpdatedAt: ts, Entity: parts[1], ID: id}, nil
}

// parseSyncDate aceita "AAAA-MM-DD" (ou um timestamp, do qual usa a data).
func parseSyncDate(field, v string) (time.Time, error) {
	if len(v) >= 10 {
		if d, err := time.Parse(syncDateLayout, v[:10]); err == nil {
			return d, nil
		}
	}
	return time.Time{}, &opRejected{code: syncCodeValidation, message: "Data invalida. Use AAAA-MM-DD.",
		details: map[string]interface{}{field: "date"}}
}

// Register acrescenta uma entidade ao protocolo depois da criacao (P3-D: as
// entidades do pacote vivem em internal/operacional e se registram na
// montagem do servidor, sem ciclo de importacao com este pacote).
func (s *SyncService) Register(e SyncEntity) { s.registry.Register(e) }
