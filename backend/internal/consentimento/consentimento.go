// Package consentimento guarda os consentimentos especificos e revogaveis do
// usuario (D60, LGPD-002, LGPD-005, LGPD-010).
//
// Outros pacotes consomem so a pergunta "este usuario consentiu?":
//
//	svc.Tem(ctx, usuarioID, consentimento.IAExterna)
//
// Sem registro, o consentimento nao existe (padrao: nao). Revogar vale na hora.
package consentimento

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

// Tipos de consentimento aceitos.
const (
	// IAExterna: enviar perguntas e indicadores a provedores de IA externos.
	IAExterna = "ia_externa"
	// AudioImagem: gravar e analisar audio e imagem (IA de campo, chat).
	AudioImagem = "audio_imagem"
	// WhatsApp: receber e enviar mensagens pelo WhatsApp.
	WhatsApp = "whatsapp"
)

// Tipos lista os tipos validos, na ordem de exibicao.
var Tipos = []string{IAExterna, AudioImagem, WhatsApp}

// Descricoes mostradas ao usuario ao pedir o consentimento.
var Descricoes = map[string]string{
	IAExterna:   "Enviar minhas perguntas e os indicadores do lote a provedores de IA externos, que podem ficar fora do Brasil.",
	AudioImagem: "Gravar e analisar áudio e imagens do galpão com inteligência artificial. Vozes humanas são descartadas.",
	WhatsApp:    "Receber e enviar mensagens e relatórios pelo WhatsApp.",
}

// ErrTipoInvalido: tipo fora da lista.
var ErrTipoInvalido = errors.New("tipo de consentimento invalido")

// Valido informa se o tipo existe.
func Valido(tipo string) bool {
	for _, t := range Tipos {
		if t == tipo {
			return true
		}
	}
	return false
}

// Consulta e a interface que P2-D, P3-B e demais consumidores usam e
// substituem por um fake nos testes.
type Consulta interface {
	Tem(ctx context.Context, usuarioID uuid.UUID, tipo string) bool
}

// Item e o estado de um consentimento.
type Item struct {
	Tipo         string     `json:"tipo"`
	Descricao    string     `json:"descricao"`
	Concedido    bool       `json:"concedido"`
	TextoVersao  string     `json:"texto_versao,omitempty"`
	AtualizadoEm *time.Time `json:"atualizado_em,omitempty"`
}

type registro struct {
	UsuarioID    uuid.UUID `gorm:"column:usuario_id"`
	Tipo         string
	Concedido    bool
	TextoVersao  string
	AtualizadoEm time.Time
}

func (registro) TableName() string { return "consentimentos" }

type evento struct {
	UsuarioID   uuid.UUID `gorm:"column:usuario_id"`
	Tipo        string
	Concedido   bool
	TextoVersao string
}

func (evento) TableName() string { return "consentimento_eventos" }

// Service le e grava consentimentos.
type Service struct {
	db *gorm.DB
}

// New cria o servico.
func New(db *gorm.DB) *Service { return &Service{db: db} }

var _ Consulta = (*Service)(nil)

// Tem informa se o usuario consentiu (e nao revogou) o tipo. Erro de banco ou
// tipo desconhecido contam como "nao": falha fechada.
func (s *Service) Tem(ctx context.Context, usuarioID uuid.UUID, tipo string) bool {
	if !Valido(tipo) {
		return false
	}
	var ok bool
	err := s.db.WithContext(ctx).Raw(
		`SELECT EXISTS (SELECT 1 FROM consentimentos WHERE usuario_id = ? AND tipo = ? AND concedido)`,
		usuarioID, tipo).Scan(&ok).Error
	return err == nil && ok
}

// Definir concede ou revoga o consentimento e registra o evento no historico.
// textoVersao e a versao do aviso de privacidade vigente.
func (s *Service) Definir(ctx context.Context, usuarioID uuid.UUID, tipo string, concedido bool, textoVersao string) error {
	if !Valido(tipo) {
		return ErrTipoInvalido
	}
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		r := registro{UsuarioID: usuarioID, Tipo: tipo, Concedido: concedido, TextoVersao: textoVersao, AtualizadoEm: time.Now().UTC()}
		err := tx.Clauses(clause.OnConflict{
			Columns:   []clause.Column{{Name: "usuario_id"}, {Name: "tipo"}},
			DoUpdates: clause.AssignmentColumns([]string{"concedido", "texto_versao", "atualizado_em"}),
		}).Create(&r).Error
		if err != nil {
			return err
		}
		return tx.Create(&evento{UsuarioID: usuarioID, Tipo: tipo, Concedido: concedido, TextoVersao: textoVersao}).Error
	})
}

// Listar devolve o estado de todos os tipos (sem registro = nao concedido).
func (s *Service) Listar(ctx context.Context, usuarioID uuid.UUID) ([]Item, error) {
	var regs []registro
	if err := s.db.WithContext(ctx).Where("usuario_id = ?", usuarioID).Find(&regs).Error; err != nil {
		return nil, err
	}
	por := map[string]registro{}
	for _, r := range regs {
		por[r.Tipo] = r
	}
	out := make([]Item, 0, len(Tipos))
	for _, t := range Tipos {
		it := Item{Tipo: t, Descricao: Descricoes[t]}
		if r, ok := por[t]; ok {
			at := r.AtualizadoEm
			it.Concedido, it.TextoVersao, it.AtualizadoEm = r.Concedido, r.TextoVersao, &at
		}
		out = append(out, it)
	}
	return out, nil
}
