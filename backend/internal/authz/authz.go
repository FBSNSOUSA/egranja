// Package authz e o ponto unico de autorizacao por objeto (D11, ADR-002).
//
// Toda rota com recurso (granja, galpao, lote e filhos do lote) passa por aqui.
// A cadeia e sempre: filho -> lote -> galpao -> granja -> dono. Sobre a granja,
// o usuario pode ser:
//
//	dono          le, escreve, conversa e administra
//	editor        le, escreve e conversa       (granja_colaboradores)
//	visualizador  so le                        (granja_colaboradores)
//	tecnico       le, conversa e registra visita (tecnico_produtores, acesso "leitura"; D129)
//	tecnico gestor le, escreve, registra e conversa (tecnico_produtores, acesso
//	              "gestao": cooperado criado pelo tecnico, D82). Enquanto o
//	              produtor nao aceita o convite (situacao "convidado"), tambem
//	              administra a granja.
//
// A escrita (Write e Registro) tambem depende da cobranca do dono (D88): com a
// assinatura bloqueada, a escrita responde 402 e a leitura continua livre.
//
// Papeis acumulam: um tecnico vinculado que tambem e editor pode escrever.
// O admin da plataforma (D10) administra usuarios e vinculos, mas nao recebe
// acesso implicito aos dados das granjas (minimizacao, LGPD).
//
// Sem nenhum acesso de leitura, a resposta e 404 (nao confirma que o recurso
// existe). Com leitura mas sem a acao pedida, 403.
package authz

import (
	"context"
	"database/sql"
	"errors"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Action e a operacao pretendida sobre o recurso.
type Action int

const (
	// Read le dados da granja, galpoes, lotes e registros.
	Read Action = iota
	// Write cria ou altera registros (pesagem, racao, custos, finalizar...).
	Write
	// Chat envia mensagens no chat do lote e solicita visitas.
	Chat
	// Manage administra a granja (colaboradores). So o dono.
	Manage
	// Registro grava os registros diarios do galpao (pesagem, mortalidade,
	// racao, agua, checklist, tarefas...). Inclui o operador (P3-D, L3).
	Registro
	// ReadGestao le dados de gestao (financeiro, IA, configuracao): tudo o
	// que Read permite, menos o operador.
	ReadGestao
	// Visita registra a visita tecnica, as orientacoes e o visto do tecnico
	// (D129): o tecnico vinculado, mesmo com acesso "leitura", e o dono. Como
	// o Chat, nao depende da cobranca do dono.
	Visita
)

func (a Action) String() string {
	switch a {
	case Read:
		return "read"
	case Write:
		return "write"
	case Chat:
		return "chat"
	case Manage:
		return "manage"
	case Registro:
		return "registro"
	case ReadGestao:
		return "read_gestao"
	case Visita:
		return "visita"
	}
	return "unknown"
}

var (
	// ErrNotFound: recurso inexistente ou sem nenhum acesso do usuario.
	ErrNotFound = errors.New("recurso nao encontrado")
	// ErrForbidden: o usuario le o recurso, mas nao pode executar a acao.
	ErrForbidden = errors.New("acao nao permitida")
)

// Permissoes de colaborador.
const (
	PermEditor       = "editor"
	PermVisualizador = "visualizador"
	// PermOperador (P3-D, L3): escreve registros diarios e conclui tarefas,
	// sem acesso a financeiro, IA ou configuracao.
	PermOperador = "operador"
)

// Decision descreve a relacao do usuario com uma granja.
type Decision struct {
	GranjaID     uuid.UUID
	OwnerID      uuid.UUID
	Owner        bool
	Colaborador  string // "", "editor" ou "visualizador"
	TecnicoAtivo bool   // tecnico vinculado ao dono da granja
	// TecnicoGestao: o vinculo do tecnico tem acesso de gestao (D82).
	TecnicoGestao bool
	// DonoConvidado: o dono ainda nao aceitou o convite do tecnico (D81).
	DonoConvidado bool
}

// Can informa se a relacao permite a acao.
func (d Decision) Can(a Action) bool {
	if d.Owner {
		return true
	}
	switch a {
	case Read:
		return d.Colaborador != "" || d.TecnicoAtivo
	case Write:
		return d.Colaborador == PermEditor || d.TecnicoGestao
	case Chat:
		return d.Colaborador == PermEditor || d.TecnicoAtivo
	case Registro:
		return d.Colaborador == PermEditor || d.Colaborador == PermOperador || d.TecnicoGestao
	case ReadGestao:
		return d.TecnicoAtivo || (d.Colaborador != "" && d.Colaborador != PermOperador)
	case Visita:
		return d.TecnicoAtivo
	default: // Manage: so o dono; antes do aceite do convite, o tecnico gestor
		return d.TecnicoGestao && d.DonoConvidado
	}
}

// Papel devolve um rotulo para a UI: proprietario, editor, tecnico, visualizador ou "".
func (d Decision) Papel() string {
	switch {
	case d.Owner:
		return "proprietario"
	case d.Colaborador == PermEditor:
		return PermEditor
	case d.TecnicoGestao:
		return "tecnico_gestor"
	case d.TecnicoAtivo:
		return "tecnico"
	case d.Colaborador == PermVisualizador:
		return PermVisualizador
	case d.Colaborador == PermOperador:
		return PermOperador
	}
	return ""
}

func (d Decision) check(a Action) error {
	if !d.Can(Read) {
		return ErrNotFound
	}
	if !d.Can(a) {
		return ErrForbidden
	}
	return nil
}

// Authorizer resolve permissoes consultando o banco.
type Authorizer struct {
	db  *gorm.DB
	cob Cobranca
}

// New cria um Authorizer.
func New(db *gorm.DB) *Authorizer {
	return &Authorizer{db: db}
}

const decisionSQL = `
SELECT g.usuario_id,
       COALESCE((SELECT gc.permissao FROM granja_colaboradores gc
                  JOIN usuarios cu ON cu.id = gc.usuario_id AND cu.ativo
                 WHERE gc.granja_id = g.id AND gc.usuario_id = @user), '') AS permissao,
       COALESCE((SELECT tp.acesso FROM tecnico_produtores tp
                 JOIN usuarios t ON t.id = tp.tecnico_id AND t.ativo AND t.tipo = 'tecnico'
                WHERE tp.tecnico_id = @user AND tp.produtor_id = g.usuario_id), '') AS tecnico_acesso,
       (SELECT d.situacao FROM usuarios d WHERE d.id = g.usuario_id) AS dono_situacao
  FROM granjas g
 WHERE g.id = @granja`

// DecisionForGranja calcula a relacao do usuario com a granja.
// Granja inexistente devolve ErrNotFound.
func (a *Authorizer) DecisionForGranja(ctx context.Context, userID, granjaID uuid.UUID) (Decision, error) {
	var row struct {
		UsuarioID     uuid.UUID
		Permissao     string
		TecnicoAcesso string
		DonoSituacao  string
	}
	res := a.db.WithContext(ctx).Raw(decisionSQL,
		sql.Named("user", userID), sql.Named("granja", granjaID)).Scan(&row)
	if res.Error != nil {
		return Decision{}, res.Error
	}
	if res.RowsAffected == 0 {
		return Decision{}, ErrNotFound
	}
	return Decision{
		GranjaID:      granjaID,
		OwnerID:       row.UsuarioID,
		Owner:         row.UsuarioID == userID,
		Colaborador:   row.Permissao,
		TecnicoAtivo:  row.TecnicoAcesso != "",
		TecnicoGestao: row.TecnicoAcesso == "gestao",
		DonoConvidado: row.DonoSituacao == "convidado",
	}, nil
}

// Granja carrega a granja e verifica a acao.
func (a *Authorizer) Granja(ctx context.Context, userID, granjaID uuid.UUID, act Action) (*model.Granja, Decision, error) {
	d, err := a.DecisionForGranja(ctx, userID, granjaID)
	if err != nil {
		return nil, d, err
	}
	if err := d.check(act); err != nil {
		return nil, d, err
	}
	if err := a.verificarEscrita(ctx, d, act); err != nil {
		return nil, d, err
	}
	// Token de terminal (preso a um galpao): na granja so le e registra.
	if _, preso := EscopoGalpao(ctx); preso && act != Read && act != Registro {
		return nil, d, ErrForbidden
	}
	var g model.Granja
	if err := a.db.WithContext(ctx).Preload("Galpaos").First(&g, "id = ?", granjaID).Error; err != nil {
		return nil, d, mapNotFound(err)
	}
	return &g, d, nil
}

// Galpao carrega o galpao e verifica a acao na granja dele.
func (a *Authorizer) Galpao(ctx context.Context, userID, galpaoID uuid.UUID, act Action) (*model.Galpao, Decision, error) {
	var g model.Galpao
	if err := a.db.WithContext(ctx).First(&g, "id = ?", galpaoID).Error; err != nil {
		return nil, Decision{}, mapNotFound(err)
	}
	if g.GranjaID == nil || foraDoEscopo(ctx, g.ID) {
		return nil, Decision{}, ErrNotFound
	}
	d, err := a.DecisionForGranja(ctx, userID, *g.GranjaID)
	if err != nil {
		return nil, d, err
	}
	if err := d.check(act); err != nil {
		return nil, d, err
	}
	if err := a.verificarEscrita(ctx, d, act); err != nil {
		return nil, d, err
	}
	return &g, d, nil
}

// Lote carrega o lote (com o galpao) e verifica a acao na granja do galpao.
func (a *Authorizer) Lote(ctx context.Context, userID, loteID uuid.UUID, act Action) (*model.Lote, Decision, error) {
	var l model.Lote
	if err := a.db.WithContext(ctx).Preload("Galpao").First(&l, "id = ?", loteID).Error; err != nil {
		return nil, Decision{}, mapNotFound(err)
	}
	if l.Galpao.GranjaID == nil || foraDoEscopo(ctx, l.GalpaoID) {
		return nil, Decision{}, ErrNotFound
	}
	d, err := a.DecisionForGranja(ctx, userID, *l.Galpao.GranjaID)
	if err != nil {
		return nil, d, err
	}
	if err := d.check(act); err != nil {
		return nil, d, err
	}
	if err := a.verificarEscrita(ctx, d, act); err != nil {
		return nil, d, err
	}
	return &l, d, nil
}

// Mensagem carrega a mensagem e verifica a acao no lote dela.
func (a *Authorizer) Mensagem(ctx context.Context, userID, mensagemID uuid.UUID, act Action) (*model.Mensagem, error) {
	var m model.Mensagem
	if err := a.db.WithContext(ctx).First(&m, "id = ?", mensagemID).Error; err != nil {
		return nil, mapNotFound(err)
	}
	if _, _, err := a.Lote(ctx, userID, m.LoteID, act); err != nil {
		return nil, err
	}
	return &m, nil
}

// Midia carrega a midia e verifica a acao no dono dela (SEC-016): o lote, a
// granja (foto da granja, biosseguridade) ou o proprio usuario (perfil).
func (a *Authorizer) Midia(ctx context.Context, userID, midiaID uuid.UUID, act Action) (*model.Midia, error) {
	var m model.Midia
	if err := a.db.WithContext(ctx).First(&m, "id = ?", midiaID).Error; err != nil {
		return nil, mapNotFound(err)
	}
	switch {
	case m.LoteID != nil:
		if _, _, err := a.Lote(ctx, userID, *m.LoteID, act); err != nil {
			return nil, err
		}
	case m.GranjaID != nil:
		if _, _, err := a.Granja(ctx, userID, *m.GranjaID, act); err != nil {
			return nil, err
		}
	default:
		// Foto de perfil: so o proprio usuario (sem revelar a existencia).
		if m.UsuarioID != userID {
			return nil, ErrNotFound
		}
	}
	return &m, nil
}

func mapNotFound(err error) error {
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return ErrNotFound
	}
	return err
}
