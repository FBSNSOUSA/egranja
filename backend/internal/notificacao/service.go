package notificacao

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

// Realtime empurra eventos para as conexoes WebSocket do usuario.
type Realtime interface {
	EnviarParaUsuario(userID, msgType string, data interface{})
}

// Mensagem e o conteudo de uma notificacao.
type Mensagem struct {
	Tipo   Tipo
	Titulo string
	Corpo  string
	// Dados vai junto no JSON (ex.: lote_id, galpao_id, rota). Sem dado pessoal.
	Dados map[string]interface{}
	// Prioridade opcional; vazio usa o padrao do tipo.
	Prioridade string
}

// ErrNaoEncontrada indica notificacao inexistente ou de outro usuario.
var ErrNaoEncontrada = errors.New("notificação não encontrada")

// Options configura o Service.
type Options struct {
	Pusher   Pusher   // nil = push desligado
	Mailer   Mailer   // nil = e-mail desligado
	Realtime Realtime // nil = sem WebSocket
	Logger   *slog.Logger
	// AppURL e a base dos links (ex.: https://app.egranja.com.br).
	AppURL string
	// Sync faz push e e-mail no mesmo goroutine (testes).
	Sync bool
}

// Service implementa o envio e a central de notificacoes.
type Service struct {
	db   *gorm.DB
	opt  Options
	wg   sync.WaitGroup
	log  *slog.Logger
	stop chan struct{}
	once sync.Once
}

// NewService cria o servico.
func NewService(db *gorm.DB, opt Options) *Service {
	if opt.Logger == nil {
		opt.Logger = slog.Default()
	}
	return &Service{db: db, opt: opt, log: opt.Logger, stop: make(chan struct{})}
}

// PushHabilitado informa se ha servidor ntfy configurado.
func (s *Service) PushHabilitado() bool { return s.opt.Pusher != nil }

// EmailHabilitado informa se ha SMTP configurado.
func (s *Service) EmailHabilitado() bool { return s.opt.Mailer != nil }

// Close espera os envios em andamento (graceful shutdown).
func (s *Service) Close() {
	s.once.Do(func() { close(s.stop) })
	s.wg.Wait()
}

// Enviar e o atalho da interface publica: grava, empurra e entrega.
func (s *Service) Enviar(ctx context.Context, usuarioID uuid.UUID, tipo Tipo, titulo, corpo string, dados map[string]interface{}) (*model.Notificacao, error) {
	return s.EnviarMensagem(ctx, usuarioID, Mensagem{Tipo: tipo, Titulo: titulo, Corpo: corpo, Dados: dados})
}

// EnviarMensagem grava a notificacao e dispara os canais.
func (s *Service) EnviarMensagem(ctx context.Context, usuarioID uuid.UUID, m Mensagem) (*model.Notificacao, error) {
	if strings.TrimSpace(m.Titulo) == "" {
		return nil, errors.New("título obrigatório")
	}
	if m.Tipo == "" {
		m.Tipo = TipoSistema
	}
	padrao := PadraoDe(m.Tipo)
	if !prioridadeValida(m.Prioridade) {
		m.Prioridade = padrao.Prioridade
	}
	if m.Dados == nil {
		m.Dados = map[string]interface{}{}
	}
	dados, err := json.Marshal(m.Dados)
	if err != nil {
		return nil, fmt.Errorf("dados inválidos: %w", err)
	}

	pref, err := s.preferencia(ctx, usuarioID, m.Tipo)
	if err != nil {
		return nil, err
	}
	var topico, email string
	if pref.Push && s.opt.Pusher != nil {
		var a model.NtfyAssinatura
		if err := s.db.WithContext(ctx).Where("usuario_id = ?", usuarioID).Limit(1).Find(&a).Error; err != nil {
			return nil, err
		}
		topico = a.Topico
	}
	if pref.Email && s.opt.Mailer != nil {
		var u model.Usuario
		if err := s.db.WithContext(ctx).Select("email", "ativo").Where("id = ?", usuarioID).Limit(1).Find(&u).Error; err != nil {
			return nil, err
		}
		if u.Ativo {
			email = strings.TrimSpace(u.Email)
		}
	}

	n := &model.Notificacao{
		ID:          uuid.New(),
		UsuarioID:   usuarioID,
		Tipo:        string(m.Tipo),
		Prioridade:  m.Prioridade,
		Titulo:      truncar(m.Titulo, 200),
		Corpo:       m.Corpo,
		Dados:       dados,
		PushStatus:  "desligado",
		EmailStatus: "desligado",
		CreatedAt:   time.Now().UTC(),
	}
	if topico != "" {
		n.PushStatus = "pendente"
	}
	if email != "" {
		n.EmailStatus = "pendente"
	}
	if err := s.db.WithContext(ctx).Create(n).Error; err != nil {
		return nil, fmt.Errorf("gravar notificação: %w", err)
	}

	if s.opt.Realtime != nil {
		s.opt.Realtime.EnviarParaUsuario(usuarioID.String(), "notificacao", n)
	}
	if topico != "" || email != "" {
		s.entregar(n, topico, email)
	}
	return n, nil
}

func (s *Service) entregar(n *model.Notificacao, topico, email string) {
	run := func() {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		if topico != "" {
			st := "enviado"
			msg := PushMsg{Titulo: n.Titulo, Corpo: n.Corpo, Prioridade: n.Prioridade, Tags: tagsDe(n), Click: s.link(n)}
			if err := s.opt.Pusher.Publicar(ctx, topico, msg); err != nil {
				st = "falha"
				s.log.Warn("falha ao enviar push", slog.String("notificacao_id", n.ID.String()), slog.Any("error", err))
			}
			s.db.Model(&model.Notificacao{}).Where("id = ?", n.ID).Update("push_status", st)
		}
		if email != "" {
			st := "enviado"
			corpo := n.Corpo
			if l := s.link(n); l != "" {
				corpo += "\n\nAbrir no Granjex: " + l
			}
			corpo += "\n\nVocê recebe este e-mail pelas suas preferências de notificação no Granjex."
			if err := s.opt.Mailer.EnviarEmail(ctx, email, "[Granjex] "+n.Titulo, corpo); err != nil {
				st = "falha"
				s.log.Warn("falha ao enviar e-mail de notificacao", slog.String("notificacao_id", n.ID.String()), slog.Any("error", err))
			}
			s.db.Model(&model.Notificacao{}).Where("id = ?", n.ID).Update("email_status", st)
		}
	}
	if s.opt.Sync {
		run()
		return
	}
	s.wg.Add(1)
	go func() {
		defer s.wg.Done()
		run()
	}()
}

func (s *Service) link(n *model.Notificacao) string {
	if s.opt.AppURL == "" {
		return ""
	}
	var d map[string]interface{}
	_ = json.Unmarshal(n.Dados, &d)
	if r, ok := d["rota"].(string); ok && strings.HasPrefix(r, "/") {
		return strings.TrimRight(s.opt.AppURL, "/") + r
	}
	return strings.TrimRight(s.opt.AppURL, "/") + "/notificacoes"
}

func tagsDe(n *model.Notificacao) []string {
	switch n.Prioridade {
	case PrioridadeCritica:
		return []string{"rotating_light"}
	case PrioridadeAlta:
		return []string{"warning"}
	}
	return nil
}

// EnviarParaUsuarios envia a mesma mensagem a varios usuarios (sem repetir).
func (s *Service) EnviarParaUsuarios(ctx context.Context, usuarios []uuid.UUID, m Mensagem) error {
	vistos := map[uuid.UUID]bool{}
	var errs []error
	for _, u := range usuarios {
		if u == uuid.Nil || vistos[u] {
			continue
		}
		vistos[u] = true
		if _, err := s.EnviarMensagem(ctx, u, m); err != nil {
			errs = append(errs, err)
		}
	}
	return errors.Join(errs...)
}

// DestinatariosGranja devolve dono, colaboradores e tecnicos vinculados ativos.
func (s *Service) DestinatariosGranja(ctx context.Context, granjaID uuid.UUID) ([]uuid.UUID, error) {
	var rows []struct{ ID uuid.UUID }
	err := s.db.WithContext(ctx).Raw(`
		SELECT g.usuario_id AS id FROM granjas g WHERE g.id = @g
		UNION
		SELECT gc.usuario_id AS id FROM granja_colaboradores gc
		  JOIN usuarios u ON u.id = gc.usuario_id AND u.ativo WHERE gc.granja_id = @g
		UNION
		SELECT tp.tecnico_id AS id FROM granjas g
		  JOIN tecnico_produtores tp ON tp.produtor_id = g.usuario_id
		  JOIN usuarios t ON t.id = tp.tecnico_id AND t.ativo AND t.tipo = 'tecnico'
		 WHERE g.id = @g`, map[string]interface{}{"g": granjaID}).Scan(&rows).Error
	ids := make([]uuid.UUID, 0, len(rows))
	for _, r := range rows {
		ids = append(ids, r.ID)
	}
	return ids, err
}

// EnviarParaGranja notifica todos que acompanham a granja.
func (s *Service) EnviarParaGranja(ctx context.Context, granjaID uuid.UUID, m Mensagem) error {
	ids, err := s.DestinatariosGranja(ctx, granjaID)
	if err != nil {
		return err
	}
	return s.EnviarParaUsuarios(ctx, ids, m)
}

// EnviarParaLote notifica quem acompanha a granja do lote, exceto um usuario
// (ex.: o remetente da mensagem do chat).
func (s *Service) EnviarParaLote(ctx context.Context, loteID uuid.UUID, exceto uuid.UUID, m Mensagem) error {
	var row struct{ GranjaID uuid.UUID }
	if err := s.db.WithContext(ctx).Raw(`SELECT g.granja_id FROM lotes l JOIN galpaos g ON g.id = l.galpao_id WHERE l.id = ?`, loteID).
		Scan(&row).Error; err != nil {
		return err
	}
	granjaID := row.GranjaID
	if granjaID == uuid.Nil {
		return ErrNaoEncontrada
	}
	ids, err := s.DestinatariosGranja(ctx, granjaID)
	if err != nil {
		return err
	}
	out := ids[:0]
	for _, id := range ids {
		if id != exceto {
			out = append(out, id)
		}
	}
	return s.EnviarParaUsuarios(ctx, out, m)
}

// ── Central in-app ─────────────────────────────────────────────────────

// Listar devolve as notificacoes do usuario (mais recentes primeiro).
func (s *Service) Listar(ctx context.Context, usuarioID uuid.UUID, soNaoLidas bool, page, pageSize int) ([]model.Notificacao, int64, error) {
	q := s.db.WithContext(ctx).Model(&model.Notificacao{}).Where("usuario_id = ?", usuarioID)
	if soNaoLidas {
		q = q.Where("lida_em IS NULL")
	}
	var total int64
	if err := q.Count(&total).Error; err != nil {
		return nil, 0, err
	}
	var out []model.Notificacao
	err := q.Order("created_at DESC").Offset((page - 1) * pageSize).Limit(pageSize).Find(&out).Error
	return out, total, err
}

// ContarNaoLidas devolve o numero de nao lidas.
func (s *Service) ContarNaoLidas(ctx context.Context, usuarioID uuid.UUID) (int64, error) {
	var n int64
	err := s.db.WithContext(ctx).Model(&model.Notificacao{}).
		Where("usuario_id = ? AND lida_em IS NULL", usuarioID).Count(&n).Error
	return n, err
}

// MarcarLida marca uma notificacao do proprio usuario.
func (s *Service) MarcarLida(ctx context.Context, usuarioID, id uuid.UUID) error {
	res := s.db.WithContext(ctx).Model(&model.Notificacao{}).
		Where("id = ? AND usuario_id = ?", id, usuarioID).
		Update("lida_em", gorm.Expr("COALESCE(lida_em, now())"))
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		return ErrNaoEncontrada
	}
	return nil
}

// MarcarTodasLidas marca todas como lidas e devolve quantas mudaram.
func (s *Service) MarcarTodasLidas(ctx context.Context, usuarioID uuid.UUID) (int64, error) {
	res := s.db.WithContext(ctx).Model(&model.Notificacao{}).
		Where("usuario_id = ? AND lida_em IS NULL", usuarioID).Update("lida_em", gorm.Expr("now()"))
	return res.RowsAffected, res.Error
}

// ── Preferencias ───────────────────────────────────────────────────────

// Preferencia e a escolha efetiva de canais para um tipo.
type Preferencia struct {
	Tipo   Tipo   `json:"tipo"`
	Rotulo string `json:"rotulo"`
	Push   bool   `json:"push"`
	Email  bool   `json:"email"`
	Padrao bool   `json:"padrao"` // true = nao personalizado
}

func (s *Service) preferencia(ctx context.Context, usuarioID uuid.UUID, t Tipo) (Preferencia, error) {
	p := PadraoDe(t)
	pref := Preferencia{Tipo: t, Rotulo: p.Rotulo, Push: p.Push, Email: p.Email, Padrao: true}
	var row model.NotificacaoPreferencia
	res := s.db.WithContext(ctx).Where("usuario_id = ? AND tipo = ?", usuarioID, string(t)).Limit(1).Find(&row)
	if res.Error != nil {
		return pref, res.Error
	}
	if res.RowsAffected > 0 {
		pref.Push, pref.Email, pref.Padrao = row.Push, row.Email, false
	}
	return pref, nil
}

// Preferencias devolve a escolha efetiva de todos os tipos.
func (s *Service) Preferencias(ctx context.Context, usuarioID uuid.UUID) ([]Preferencia, error) {
	var rows []model.NotificacaoPreferencia
	if err := s.db.WithContext(ctx).Where("usuario_id = ?", usuarioID).Find(&rows).Error; err != nil {
		return nil, err
	}
	custom := map[string]model.NotificacaoPreferencia{}
	for _, r := range rows {
		custom[r.Tipo] = r
	}
	out := make([]Preferencia, 0, len(TiposOrdenados))
	for _, t := range TiposOrdenados {
		p := PadraoDe(t)
		pref := Preferencia{Tipo: t, Rotulo: p.Rotulo, Push: p.Push, Email: p.Email, Padrao: true}
		if r, ok := custom[string(t)]; ok {
			pref.Push, pref.Email, pref.Padrao = r.Push, r.Email, false
		}
		out = append(out, pref)
	}
	return out, nil
}

// ErrTipoInvalido indica tipo de notificacao desconhecido.
var ErrTipoInvalido = errors.New("tipo de notificação desconhecido")

// SalvarPreferencias grava as escolhas (upsert por tipo).
func (s *Service) SalvarPreferencias(ctx context.Context, usuarioID uuid.UUID, prefs []Preferencia) error {
	if len(prefs) == 0 {
		return nil
	}
	rows := make([]model.NotificacaoPreferencia, 0, len(prefs))
	for _, p := range prefs {
		if _, ok := Padroes[p.Tipo]; !ok {
			return fmt.Errorf("%w: %s", ErrTipoInvalido, p.Tipo)
		}
		rows = append(rows, model.NotificacaoPreferencia{
			UsuarioID: usuarioID, Tipo: string(p.Tipo), Push: p.Push, Email: p.Email, UpdatedAt: time.Now().UTC(),
		})
	}
	return s.db.WithContext(ctx).Clauses(clause.OnConflict{
		Columns:   []clause.Column{{Name: "usuario_id"}, {Name: "tipo"}},
		DoUpdates: clause.AssignmentColumns([]string{"push", "email", "updated_at"}),
	}).Create(&rows).Error
}

func truncar(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n-1]) + "…"
}

// DestinatariosLote devolve quem acompanha a granja do lote: dono e
// colaboradores ativos e, se incluirTecnicos, os tecnicos vinculados.
func (s *Service) DestinatariosLote(ctx context.Context, loteID uuid.UUID, incluirTecnicos bool) ([]uuid.UUID, error) {
	var rows []struct{ ID uuid.UUID }
	err := s.db.WithContext(ctx).Raw(`
		WITH g AS (SELECT gp.granja_id AS id FROM lotes l JOIN galpaos gp ON gp.id = l.galpao_id WHERE l.id = @l)
		SELECT gr.usuario_id AS id FROM granjas gr JOIN g ON g.id = gr.id
		UNION
		SELECT gc.usuario_id AS id FROM granja_colaboradores gc
		  JOIN g ON g.id = gc.granja_id JOIN usuarios u ON u.id = gc.usuario_id AND u.ativo
		UNION
		SELECT tp.tecnico_id AS id FROM granjas gr JOIN g ON g.id = gr.id
		  JOIN tecnico_produtores tp ON tp.produtor_id = gr.usuario_id
		  JOIN usuarios t ON t.id = tp.tecnico_id AND t.ativo AND t.tipo = 'tecnico'
		 WHERE @tec`, map[string]interface{}{"l": loteID, "tec": incluirTecnicos}).Scan(&rows).Error
	ids := make([]uuid.UUID, 0, len(rows))
	for _, r := range rows {
		ids = append(ids, r.ID)
	}
	return ids, err
}
