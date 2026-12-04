package iacampo

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/google/uuid"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

// Midias e o acesso ao storage de midia (service.MidiaService).
type Midias interface {
	Buscar(ctx context.Context, id uuid.UUID) (*model.Midia, error)
	Conteudo(ctx context.Context, m *model.Midia) ([]byte, error)
	Apagar(ctx context.Context, id uuid.UUID) error
}

// Notificador entrega os alertas (notificacao.Service).
type Notificador interface {
	DestinatariosLote(ctx context.Context, loteID uuid.UUID, incluirTecnicos bool) ([]uuid.UUID, error)
	EnviarParaUsuarios(ctx context.Context, usuarios []uuid.UUID, m notificacao.Mensagem) error
}

// Erro e um erro de regra com status HTTP e codigo da API.
type Erro struct {
	Status int
	Code   string
	Msg    string
}

func (e *Erro) Error() string { return e.Msg }

func erro(status int, code, msg string) error { return &Erro{Status: status, Code: code, Msg: msg} }

// Erros conhecidos.
var (
	ErrNaoEncontrado = erro(http.StatusNotFound, "NOT_FOUND", "Captura nao encontrada.")
)

// AvisoInferenciaOff e a mensagem exibida quando o servico esta desligado.
const AvisoInferenciaOff = "Servico de analise (inference) desligado: a captura foi guardada e sera analisada quando o servico for ligado."

// Service orquestra a IA de campo.
type Service struct {
	db      *gorm.DB
	midias  Midias
	consent consentimento.Consulta
	notif   Notificador
	infer   Inferencia
	cfg     Config
	logger  *slog.Logger
	now     func() time.Time

	saudeMu   sync.Mutex
	saudeEm   time.Time
	saudeOK   bool
	saudeTTL  time.Duration
	maxPorRun int
}

// NewService cria o servico. infer nil = servico de inferencia desligado.
func NewService(db *gorm.DB, midias Midias, consent consentimento.Consulta, notif Notificador, infer Inferencia, cfg Config, logger *slog.Logger) *Service {
	return &Service{db: db, midias: midias, consent: consent, notif: notif, infer: infer, cfg: cfg, logger: logger,
		now: time.Now, saudeTTL: 30 * time.Second, maxPorRun: 20}
}

// ComSaudeTTL ajusta o cache da consulta de saude (0 = sem cache; testes).
func (s *Service) ComSaudeTTL(d time.Duration) *Service {
	s.saudeTTL = d
	return s
}

// InferenciaDisponivel consulta o /health do servico (cache de 30 s).
func (s *Service) InferenciaDisponivel(ctx context.Context) bool {
	if s.infer == nil {
		return false
	}
	s.saudeMu.Lock()
	defer s.saudeMu.Unlock()
	if !s.saudeEm.IsZero() && s.now().Sub(s.saudeEm) < s.saudeTTL {
		return s.saudeOK
	}
	c, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	s.saudeOK = s.infer.Saude(c) == nil
	s.saudeEm = s.now()
	return s.saudeOK
}

// StatusInferencia descreve o servico para a UI.
type StatusInferencia struct {
	Configurado bool   `json:"configurado"`
	Disponivel  bool   `json:"disponivel"`
	Mensagem    string `json:"mensagem"`
}

// Status devolve o estado do servico de inferencia.
func (s *Service) Status(ctx context.Context) StatusInferencia {
	st := StatusInferencia{Configurado: s.infer != nil}
	st.Disponivel = s.InferenciaDisponivel(ctx)
	switch {
	case !st.Configurado:
		st.Mensagem = "Servico de analise nao configurado (INFERENCE_URL). As capturas ficam na fila; peca ao administrador para ligar o perfil inference."
	case !st.Disponivel:
		st.Mensagem = "Servico de analise fora do ar no momento. As capturas ficam na fila e serao analisadas quando ele voltar."
	default:
		st.Mensagem = "Servico de analise ligado."
	}
	return st
}

// ── Configuracao por granja ──────────────────────────────────────────────

// Config devolve a configuracao da granja (tudo desligado se nunca salva).
func (s *Service) Config(ctx context.Context, granjaID uuid.UUID) (ConfigGranja, error) {
	c := ConfigGranja{GranjaID: granjaID}
	err := s.db.WithContext(ctx).Where("granja_id = ?", granjaID).Limit(1).Find(&c).Error
	return c, err
}

// EntradaConfig e o PUT da configuracao.
type EntradaConfig struct {
	CamaHabilitada *bool `json:"cama_habilitada"`
	PesoHabilitada *bool `json:"peso_habilitada"`
	SomHabilitada  *bool `json:"som_habilitada"`
}

// SalvarConfig liga ou desliga os recursos da granja.
func (s *Service) SalvarConfig(ctx context.Context, granjaID, usuarioID uuid.UUID, in EntradaConfig) (ConfigGranja, error) {
	c, err := s.Config(ctx, granjaID)
	if err != nil {
		return c, err
	}
	if in.CamaHabilitada != nil {
		c.CamaHabilitada = *in.CamaHabilitada
	}
	if in.PesoHabilitada != nil {
		c.PesoHabilitada = *in.PesoHabilitada
	}
	if in.SomHabilitada != nil {
		c.SomHabilitada = *in.SomHabilitada
	}
	c.UpdatedBy, c.UpdatedAt = &usuarioID, s.now().UTC()
	err = s.db.WithContext(ctx).Clauses(clause.OnConflict{UpdateAll: true}).Create(&c).Error
	return c, err
}

// ── Capturas ─────────────────────────────────────────────────────────────

// NovaCaptura e o pedido de analise de uma midia ja enviada (POST /upload
// com contexto ia_campo).
type NovaCaptura struct {
	ID             uuid.UUID              `json:"id"`
	MidiaID        uuid.UUID              `json:"midia_id"`
	Tipo           string                 `json:"tipo"`
	Regiao         *string                `json:"regiao"`
	CapturadoEm    *time.Time             `json:"capturado_em"`
	EscoreManual   *float64               `json:"escore_manual"`
	LadoMarcadorCM *float64               `json:"lado_marcador_cm"`
	Metadados      map[string]interface{} `json:"metadados"`
}

// CapturaView e a captura com resultado, rotulos e selo Beta.
type CapturaView struct {
	Captura
	Resultado *Resultado `json:"resultado,omitempty"`
	Rotulos   []Rotulo   `json:"rotulos"`
	Selo      string     `json:"selo"`
	Aviso     string     `json:"aviso,omitempty"`
}

func (s *Service) granjaDoGalpao(ctx context.Context, galpaoID uuid.UUID) (uuid.UUID, error) {
	var r struct{ GranjaID uuid.UUID }
	err := s.db.WithContext(ctx).Raw(`SELECT granja_id FROM galpaos WHERE id = ?`, galpaoID).Scan(&r).Error
	return r.GranjaID, err
}

// GranjaDoLote devolve a granja do lote.
func (s *Service) GranjaDoLote(ctx context.Context, lote *model.Lote) (uuid.UUID, error) {
	return s.granjaDoGalpao(ctx, lote.GalpaoID)
}

func validarNova(in *NovaCaptura) error {
	inval := func(msg string) error { return erro(http.StatusUnprocessableEntity, "VALIDATION_ERROR", msg) }
	switch {
	case in.ID == uuid.Nil:
		return inval("Informe o id (UUID gerado no aparelho) da captura.")
	case in.MidiaID == uuid.Nil:
		return inval("Informe o midia_id do arquivo enviado em /upload (contexto ia_campo).")
	case !TipoValido(in.Tipo):
		return inval("Tipo invalido (use cama, peso ou som).")
	case in.EscoreManual != nil && (*in.EscoreManual < 0 || *in.EscoreManual > 4):
		return inval("O escore manual da cama vai de 0 a 4.")
	case in.EscoreManual != nil && in.Tipo != TipoCama:
		return inval("Escore manual so vale para a cama.")
	case in.LadoMarcadorCM != nil && (*in.LadoMarcadorCM < 5 || *in.LadoMarcadorCM > 100):
		return inval("O lado do marcador vai de 5 a 100 cm.")
	case in.Regiao != nil && len(*in.Regiao) > 30:
		return inval("Regiao com no maximo 30 caracteres.")
	}
	return nil
}

// CriarCaptura registra a captura e a coloca na fila. Idempotente pelo id.
func (s *Service) CriarCaptura(ctx context.Context, usuarioID uuid.UUID, papel string, lote *model.Lote, in NovaCaptura) (*CapturaView, bool, error) {
	if err := validarNova(&in); err != nil {
		return nil, false, err
	}
	var existente Captura
	res := s.db.WithContext(ctx).Where("id = ?", in.ID).Limit(1).Find(&existente)
	if res.Error != nil {
		return nil, false, res.Error
	}
	if res.RowsAffected > 0 {
		if existente.LoteID != lote.ID {
			return nil, false, erro(http.StatusConflict, "CONFLICT", "Este id de captura ja foi usado em outro lote.")
		}
		v, err := s.view(ctx, existente)
		return v, false, err
	}

	granjaID, err := s.GranjaDoLote(ctx, lote)
	if err != nil {
		return nil, false, err
	}
	cfg, err := s.Config(ctx, granjaID)
	if err != nil {
		return nil, false, err
	}
	if !cfg.Habilitado(in.Tipo) {
		return nil, false, erro(http.StatusConflict, "IA_CAMPO_DESLIGADO",
			"Este recurso da IA de campo esta desligado nesta granja. O proprietario pode liga-lo em Granja > IA de campo (Beta).")
	}
	if !s.consent.Tem(ctx, usuarioID, consentimento.AudioImagem) {
		return nil, false, erro(http.StatusForbidden, "CONSENTIMENTO_NECESSARIO",
			"Para gravar audio e imagem do galpao, aceite o consentimento de audio e imagem (Privacidade).")
	}
	if err := s.validarMidia(ctx, in, lote.ID); err != nil {
		return nil, false, err
	}

	meta := map[string]interface{}{}
	for k, v := range in.Metadados {
		meta[k] = v
	}
	if in.EscoreManual != nil {
		meta["escore_manual"] = *in.EscoreManual
	}
	if in.Tipo == TipoPeso {
		lado := s.cfg.LadoMarcadorCM
		if in.LadoMarcadorCM != nil {
			lado = *in.LadoMarcadorCM
		}
		meta["lado_marcador_cm"] = lado
	}
	rawMeta, err := json.Marshal(meta)
	if err != nil {
		return nil, false, erro(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "Metadados invalidos.")
	}
	agora := s.now().UTC()
	quando := agora
	if in.CapturadoEm != nil && !in.CapturadoEm.IsZero() && in.CapturadoEm.Before(agora.Add(5*time.Minute)) {
		quando = in.CapturadoEm.UTC()
	}
	midiaID := in.MidiaID
	c := Captura{ID: in.ID, LoteID: lote.ID, GalpaoID: lote.GalpaoID, GranjaID: granjaID, UsuarioID: &usuarioID,
		MidiaID: &midiaID, Tipo: in.Tipo, Regiao: in.Regiao, Metadados: rawMeta, Status: StatusPendente,
		CapturadoEm: quando, CreatedAt: agora, UpdatedAt: agora}
	err = s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Create(&c).Error; err != nil {
			return err
		}
		if err := tx.Create(&Job{CapturaID: c.ID, Status: "pendente", ProximoEm: agora}).Error; err != nil {
			return err
		}
		if in.EscoreManual != nil {
			classe := "entrada_manual"
			return tx.Create(&Rotulo{CapturaID: c.ID, RotuladorID: &usuarioID, Papel: papel, Confirmado: false,
				Valor: in.EscoreManual, Classe: &classe, CreatedAt: agora, UpdatedAt: agora}).Error
		}
		return nil
	})
	if err != nil {
		return nil, false, err
	}
	v, err := s.view(ctx, c)
	return v, true, err
}

func (s *Service) validarMidia(ctx context.Context, in NovaCaptura, loteID uuid.UUID) error {
	inval := func(msg string) error { return erro(http.StatusUnprocessableEntity, "MIDIA_INVALIDA", msg) }
	m, err := s.midias.Buscar(ctx, in.MidiaID)
	if errors.Is(err, service.ErrMidiaNaoExiste) {
		return inval("Midia nao encontrada: envie o arquivo em /upload com contexto ia_campo.")
	}
	if err != nil {
		return err
	}
	switch {
	case m.LoteID == nil || *m.LoteID != loteID:
		return inval("A midia nao pertence a este lote.")
	case m.Contexto != service.ContextoIACampo:
		return inval("A midia precisa ser enviada com contexto ia_campo.")
	case m.Status != "ativo":
		return inval("A midia ainda nao foi confirmada.")
	case in.Tipo == TipoSom && !strings.HasPrefix(m.ContentType, "audio/"):
		return inval("A analise de som precisa de um arquivo de audio (WAV).")
	case in.Tipo != TipoSom && !strings.HasPrefix(m.ContentType, "image/"):
		return inval("A analise de cama e de peso precisa de uma foto.")
	}
	return nil
}

func (s *Service) aviso(ctx context.Context, c Captura) string {
	if c.Status == StatusPendente && !s.InferenciaDisponivel(ctx) {
		return AvisoInferenciaOff
	}
	return ""
}

func (s *Service) view(ctx context.Context, c Captura) (*CapturaView, error) {
	vs, err := s.views(ctx, []Captura{c})
	if err != nil || len(vs) == 0 {
		return nil, err
	}
	return &vs[0], nil
}

func (s *Service) views(ctx context.Context, cs []Captura) ([]CapturaView, error) {
	out := make([]CapturaView, 0, len(cs))
	if len(cs) == 0 {
		return out, nil
	}
	ids := make([]uuid.UUID, len(cs))
	for i, c := range cs {
		ids[i] = c.ID
	}
	var rs []Resultado
	if err := s.db.WithContext(ctx).Where("captura_id IN ?", ids).Find(&rs).Error; err != nil {
		return nil, err
	}
	var rots []Rotulo
	if err := s.db.WithContext(ctx).Where("captura_id IN ?", ids).Order("created_at").Find(&rots).Error; err != nil {
		return nil, err
	}
	porRes := map[uuid.UUID]*Resultado{}
	for i := range rs {
		porRes[rs[i].CapturaID] = &rs[i]
	}
	porRot := map[uuid.UUID][]Rotulo{}
	for _, r := range rots {
		porRot[r.CapturaID] = append(porRot[r.CapturaID], r)
	}
	for _, c := range cs {
		v := CapturaView{Captura: c, Resultado: porRes[c.ID], Rotulos: porRot[c.ID], Selo: SeloBeta, Aviso: s.aviso(ctx, c)}
		if v.Rotulos == nil {
			v.Rotulos = []Rotulo{}
		}
		out = append(out, v)
	}
	return out, nil
}

// ListarCapturas devolve as capturas do lote (mais recentes primeiro).
func (s *Service) ListarCapturas(ctx context.Context, loteID uuid.UUID, tipo string, limite int) ([]CapturaView, error) {
	if limite <= 0 || limite > 200 {
		limite = 50
	}
	q := s.db.WithContext(ctx).Where("lote_id = ?", loteID)
	if tipo != "" {
		q = q.Where("tipo = ?", tipo)
	}
	var cs []Captura
	if err := q.Order("capturado_em DESC").Limit(limite).Find(&cs).Error; err != nil {
		return nil, err
	}
	return s.views(ctx, cs)
}

// BuscarCaptura devolve uma captura do lote.
func (s *Service) BuscarCaptura(ctx context.Context, loteID, capturaID uuid.UUID) (*CapturaView, error) {
	var c Captura
	res := s.db.WithContext(ctx).Where("id = ? AND lote_id = ?", capturaID, loteID).Limit(1).Find(&c)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, ErrNaoEncontrado
	}
	return s.view(ctx, c)
}

// ── Rotulagem ────────────────────────────────────────────────────────────

// PapelDe define o papel do rotulador: veterinario (habilitacao no
// cadastro), produtor (dono ou colaborador) ou tecnico vinculado.
func (s *Service) PapelDe(ctx context.Context, usuarioID uuid.UUID, d authz.Decision) string {
	var hab *string
	_ = s.db.WithContext(ctx).Raw(`SELECT habilitacao FROM usuarios WHERE id = ?`, usuarioID).Scan(&hab).Error
	if hab != nil && *hab == PapelVeterinario {
		return PapelVeterinario
	}
	if d.Owner || d.Colaborador != "" {
		return PapelProdutor
	}
	return PapelTecnico
}

// NovoRotulo confirma ou corrige a estimativa.
type NovoRotulo struct {
	Confirmado bool     `json:"confirmado"`
	Valor      *float64 `json:"valor"`
	Classe     *string  `json:"classe"`
	Observacao *string  `json:"observacao"`
}

func faixaValor(tipo string) (float64, float64, string) {
	switch tipo {
	case TipoCama:
		return 0, 4, "O escore da cama vai de 0 a 4."
	case TipoPeso:
		return float64(service.PesoAveMinG), float64(service.PesoAveMaxG), "O peso real vai de 20 a 6000 g (em gramas)."
	default:
		return 0, 100, "O indice vai de 0 a 100."
	}
}

// Rotular grava (ou atualiza) o rotulo do usuario para a captura.
func (s *Service) Rotular(ctx context.Context, usuarioID uuid.UUID, papel string, loteID, capturaID uuid.UUID, in NovoRotulo) (*CapturaView, error) {
	v, err := s.BuscarCaptura(ctx, loteID, capturaID)
	if err != nil {
		return nil, err
	}
	inval := func(msg string) error { return erro(http.StatusUnprocessableEntity, "VALIDATION_ERROR", msg) }
	valor := in.Valor
	if in.Confirmado && valor == nil {
		if v.Resultado == nil || v.Resultado.Valor == nil {
			return nil, inval("Nao ha estimativa para confirmar: informe o valor correto.")
		}
		valor = v.Resultado.Valor
	}
	if !in.Confirmado && valor == nil && in.Classe == nil {
		return nil, inval("Para corrigir, informe o valor correto ou a classe.")
	}
	if valor != nil {
		lo, hi, msg := faixaValor(v.Tipo)
		if *valor < lo || *valor > hi {
			return nil, inval(msg)
		}
	}
	if in.Classe != nil && len(*in.Classe) > 40 {
		return nil, inval("Classe com no maximo 40 caracteres.")
	}
	agora := s.now().UTC()
	r := Rotulo{CapturaID: capturaID, RotuladorID: &usuarioID, Papel: papel, Confirmado: in.Confirmado, Valor: valor,
		Classe: in.Classe, Observacao: in.Observacao, CreatedAt: agora, UpdatedAt: agora}
	err = s.db.WithContext(ctx).Clauses(clause.OnConflict{
		Columns:   []clause.Column{{Name: "captura_id"}, {Name: "rotulador_id"}},
		DoUpdates: clause.AssignmentColumns([]string{"papel", "confirmado", "valor", "classe", "observacao", "updated_at"}),
	}).Create(&r).Error
	if err != nil {
		return nil, err
	}
	return s.BuscarCaptura(ctx, loteID, capturaID)
}

// FilaRotulagem devolve as capturas analisadas que o usuario ainda nao
// rotulou, das menos confiaveis para as mais confiaveis.
func (s *Service) FilaRotulagem(ctx context.Context, usuarioID, loteID uuid.UUID, tipo string) ([]CapturaView, error) {
	q := s.db.WithContext(ctx).Table("ia_campo_capturas c").Select("c.*").
		Joins("JOIN ia_campo_resultados r ON r.captura_id = c.id").
		Where("c.lote_id = ? AND c.status = ?", loteID, StatusProcessada).
		Where("NOT EXISTS (SELECT 1 FROM ia_campo_rotulos x WHERE x.captura_id = c.id AND x.rotulador_id = ?)", usuarioID)
	if tipo != "" {
		q = q.Where("c.tipo = ?", tipo)
	}
	var cs []Captura
	if err := q.Order("r.confianca ASC NULLS FIRST, c.capturado_em DESC").Limit(50).Find(&cs).Error; err != nil {
		return nil, err
	}
	return s.views(ctx, cs)
}

// ── Alertas ──────────────────────────────────────────────────────────────

// Alertas devolve os alertas do lote.
func (s *Service) Alertas(ctx context.Context, loteID uuid.UUID, limite int) ([]Alerta, error) {
	var as []Alerta
	err := s.db.WithContext(ctx).Where("lote_id = ?", loteID).Order("created_at DESC").Limit(limite).Find(&as).Error
	return as, err
}

// FeedbackAlerta marca o alerta como reconhecido ou falso positivo.
func (s *Service) FeedbackAlerta(ctx context.Context, usuarioID, loteID, alertaID uuid.UUID, estado string) (*Alerta, error) {
	if estado != "reconhecido" && estado != "falso_positivo" {
		return nil, erro(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "Estado invalido (use reconhecido ou falso_positivo).")
	}
	res := s.db.WithContext(ctx).Model(&Alerta{}).Where("id = ? AND lote_id = ?", alertaID, loteID).
		Updates(map[string]interface{}{"estado": estado, "feedback_por": usuarioID})
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, erro(http.StatusNotFound, "NOT_FOUND", "Alerta nao encontrado.")
	}
	var a Alerta
	err := s.db.WithContext(ctx).First(&a, "id = ?", alertaID).Error
	return &a, err
}
