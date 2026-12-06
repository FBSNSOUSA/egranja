package contas

import (
	"context"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/cobranca"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Organizacoes (D84): integradora, cooperativa ou consultoria com gestores,
// tecnicos e produtores. Ser membro nao da acesso aos dados das granjas
// (minimizacao, LGPD); a organizacao paga planos pelo patrocinio e os
// tecnicos acessam os produtores pelos proprios vinculos.

// Papeis de membro.
const (
	PapelGestor   = "gestor"
	PapelTecnico  = "tecnico"
	PapelProdutor = "produtor"
)

// Organizacao e a organizacao vista por um membro.
type Organizacao struct {
	ID            uuid.UUID `json:"id"`
	Nome          string    `json:"nome"`
	Tipo          string    `json:"tipo"`
	CpfCnpj       *string   `json:"cpf_cnpj"`
	EmailCobranca *string   `json:"email_cobranca"`
	Ativo         bool      `json:"ativo"`
	Papel         string    `json:"papel,omitempty"`
	MembrosTotal  int       `json:"membros_total"`
}

// Membro e um membro da organizacao.
type Membro struct {
	UsuarioID uuid.UUID `json:"usuario_id"`
	Nome      string    `json:"nome"`
	Email     string    `json:"email"`
	Tipo      string    `json:"tipo"`
	Papel     string    `json:"papel"`
	Desde     time.Time `json:"desde"`
	Galpoes   int       `json:"galpoes"`
}

// OrganizacoesDoUsuario lista as organizacoes ativas do usuario (perfil).
func (s *Service) OrganizacoesDoUsuario(ctx context.Context, userID uuid.UUID) ([]dto.OrganizacaoResumo, error) {
	out := []dto.OrganizacaoResumo{}
	err := s.db.WithContext(ctx).Raw(`SELECT o.id, o.nome, o.tipo, m.papel FROM organizacao_membros m
		JOIN organizacoes o ON o.id = m.organizacao_id WHERE m.usuario_id = ? AND o.ativo ORDER BY o.nome`, userID).Scan(&out).Error
	return out, err
}

// PapelNaOrganizacao devolve o papel do usuario ("" = nao membro ou org inativa).
func (s *Service) PapelNaOrganizacao(ctx context.Context, orgID, userID uuid.UUID) string {
	var papel string
	s.db.WithContext(ctx).Raw(`SELECT m.papel FROM organizacao_membros m JOIN organizacoes o ON o.id = m.organizacao_id
		WHERE m.organizacao_id = ? AND m.usuario_id = ? AND o.ativo`, orgID, userID).Scan(&papel)
	return papel
}

// Organizacao devolve a organizacao para um membro.
func (s *Service) Organizacao(ctx context.Context, orgID, userID uuid.UUID) (*Organizacao, error) {
	papel := s.PapelNaOrganizacao(ctx, orgID, userID)
	if papel == "" {
		return nil, errNaoEncontrado
	}
	var o Organizacao
	if err := s.db.WithContext(ctx).Raw(`SELECT id, nome, tipo, cpf_cnpj, email_cobranca, ativo,
		(SELECT count(*) FROM organizacao_membros m WHERE m.organizacao_id = o.id) AS membros_total FROM organizacoes o WHERE id = ?`,
		orgID).Scan(&o).Error; err != nil {
		return nil, err
	}
	o.Papel = papel
	if papel != PapelGestor {
		o.CpfCnpj = nil // dado de cobranca: so o gestor ve
	}
	return &o, nil
}

// Membros lista os membros (qualquer membro ve).
func (s *Service) Membros(ctx context.Context, orgID uuid.UUID) ([]Membro, error) {
	out := []Membro{}
	err := s.db.WithContext(ctx).Raw(`SELECT u.id AS usuario_id, COALESCE(u.nome,'') AS nome, COALESCE(u.email,'') AS email, u.tipo,
			m.papel, m.created_at AS desde,
			(SELECT count(*) FROM galpaos g JOIN granjas gr ON gr.id = g.granja_id WHERE gr.usuario_id = u.id) AS galpoes
		FROM organizacao_membros m JOIN usuarios u ON u.id = m.usuario_id WHERE m.organizacao_id = ?
		ORDER BY CASE m.papel WHEN 'gestor' THEN 0 WHEN 'tecnico' THEN 1 ELSE 2 END, u.nome`, orgID).Scan(&out).Error
	return out, err
}

func validarPapel(papel, tipoUsuario string) error {
	switch papel {
	case PapelGestor:
		if tipoUsuario == model.TipoAdmin {
			return negocio(http.StatusUnprocessableEntity, "PAPEL_INVALIDO", "O admin da plataforma não participa de organizações.")
		}
	case PapelTecnico:
		if tipoUsuario != model.TipoTecnico {
			return negocio(http.StatusUnprocessableEntity, "PAPEL_INVALIDO", "Só contas de técnico podem entrar como técnico.")
		}
	case PapelProdutor:
		if tipoUsuario != model.TipoProdutor {
			return negocio(http.StatusUnprocessableEntity, "PAPEL_INVALIDO", "Só contas de produtor podem entrar como produtor.")
		}
	default:
		return negocio(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "Papel deve ser gestor, tecnico ou produtor.")
	}
	return nil
}

var errUsuarioNaoEncontrado = negocio(http.StatusNotFound, "USUARIO_NAO_ENCONTRADO",
	"Não encontramos uma conta ativa com este e-mail. Peça para a pessoa criar a conta no Granjex e tente de novo.")

func (s *Service) usuarioPorEmail(ctx context.Context, db *gorm.DB, email string) (uuid.UUID, string, error) {
	var u struct {
		ID   uuid.UUID
		Tipo string
	}
	res := db.WithContext(ctx).Raw(`SELECT id, tipo FROM usuarios WHERE lower(email) = ? AND ativo AND situacao = 'ativo' AND anonimizado_em IS NULL`,
		strings.ToLower(strings.TrimSpace(email))).Scan(&u)
	if res.Error != nil {
		return uuid.Nil, "", res.Error
	}
	if res.RowsAffected == 0 {
		return uuid.Nil, "", errUsuarioNaoEncontrado
	}
	return u.ID, u.Tipo, nil
}

// AdicionarMembro inclui um usuario existente pelo e-mail.
func (s *Service) AdicionarMembro(ctx context.Context, orgID uuid.UUID, email, papel string) (*Membro, error) {
	uid, tipo, err := s.usuarioPorEmail(ctx, s.db, email)
	if err != nil {
		return nil, err
	}
	if err := validarPapel(papel, tipo); err != nil {
		return nil, err
	}
	res := s.db.WithContext(ctx).Exec(`INSERT INTO organizacao_membros (organizacao_id, usuario_id, papel) VALUES (?, ?, ?)
		ON CONFLICT DO NOTHING`, orgID, uid, papel)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, negocio(http.StatusConflict, "JA_MEMBRO", "Esta pessoa já é membro da organização.")
	}
	return s.membro(ctx, orgID, uid)
}

func (s *Service) membro(ctx context.Context, orgID, uid uuid.UUID) (*Membro, error) {
	ms, err := s.Membros(ctx, orgID)
	if err != nil {
		return nil, err
	}
	for i := range ms {
		if ms[i].UsuarioID == uid {
			return &ms[i], nil
		}
	}
	return nil, errNaoEncontrado
}

func (s *Service) gestores(tx *gorm.DB, orgID uuid.UUID) int64 {
	var n int64
	tx.Raw(`SELECT count(*) FROM organizacao_membros WHERE organizacao_id = ? AND papel = 'gestor'`, orgID).Scan(&n)
	return n
}

var errUltimoGestor = negocio(http.StatusConflict, "ULTIMO_GESTOR", "A organização precisa de pelo menos um gestor. Promova outra pessoa antes.")

// AlterarPapel muda o papel de um membro (mantendo ao menos um gestor).
func (s *Service) AlterarPapel(ctx context.Context, orgID, uid uuid.UUID, papel string) (*Membro, error) {
	var tipo, atual string
	s.db.WithContext(ctx).Raw(`SELECT u.tipo FROM usuarios u WHERE u.id = ?`, uid).Scan(&tipo)
	s.db.WithContext(ctx).Raw(`SELECT papel FROM organizacao_membros WHERE organizacao_id = ? AND usuario_id = ?`, orgID, uid).Scan(&atual)
	if atual == "" {
		return nil, errNaoEncontrado
	}
	if err := validarPapel(papel, tipo); err != nil {
		return nil, err
	}
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Exec(`SELECT 1 FROM organizacoes WHERE id = ? FOR UPDATE`, orgID).Error; err != nil {
			return err
		}
		if atual == PapelGestor && papel != PapelGestor && s.gestores(tx, orgID) <= 1 {
			return errUltimoGestor
		}
		return tx.Exec(`UPDATE organizacao_membros SET papel = ? WHERE organizacao_id = ? AND usuario_id = ?`, papel, orgID, uid).Error
	})
	if err != nil {
		return nil, err
	}
	return s.membro(ctx, orgID, uid)
}

// RemoverMembro tira o membro; se for produtor patrocinado pela organizacao,
// encerra o patrocinio (com carencia para o produtor).
func (s *Service) RemoverMembro(ctx context.Context, orgID, uid, ator uuid.UUID) error {
	var atual string
	s.db.WithContext(ctx).Raw(`SELECT papel FROM organizacao_membros WHERE organizacao_id = ? AND usuario_id = ?`, orgID, uid).Scan(&atual)
	if atual == "" {
		return errNaoEncontrado
	}
	if atual == PapelProdutor && s.cob != nil {
		var patrocinado int64
		s.db.WithContext(ctx).Raw(`SELECT count(*) FROM patrocinios p JOIN assinaturas a ON a.id = p.assinatura_id
			WHERE a.organizacao_id = ? AND p.produtor_id = ? AND p.fim IS NULL`, orgID, uid).Scan(&patrocinado)
		if patrocinado > 0 {
			if _, err := s.cob.EncerrarPatrocinio(ctx, cobranca.PagadorOrg(orgID), ator, uid); err != nil {
				return err
			}
		}
	}
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Exec(`SELECT 1 FROM organizacoes WHERE id = ? FOR UPDATE`, orgID).Error; err != nil {
			return err
		}
		if atual == PapelGestor && s.gestores(tx, orgID) <= 1 {
			return errUltimoGestor
		}
		return tx.Exec(`DELETE FROM organizacao_membros WHERE organizacao_id = ? AND usuario_id = ?`, orgID, uid).Error
	})
}

// ── Admin ────────────────────────────────────────────────────────────────

// OrganizacaoAdmin e a linha da lista do admin.
type OrganizacaoAdmin struct {
	ID            uuid.UUID `json:"id"`
	Nome          string    `json:"nome"`
	Tipo          string    `json:"tipo"`
	CpfCnpj       *string   `json:"cpf_cnpj"`
	EmailCobranca *string   `json:"email_cobranca"`
	Ativo         bool      `json:"ativo"`
	Membros       int       `json:"membros"`
	Gestores      []string  `json:"gestores" gorm:"-"`
}

// ListarOrganizacoes lista todas (admin).
func (s *Service) ListarOrganizacoes(ctx context.Context) ([]OrganizacaoAdmin, error) {
	out := []OrganizacaoAdmin{}
	if err := s.db.WithContext(ctx).Raw(`SELECT o.id, o.nome, o.tipo, o.cpf_cnpj, o.email_cobranca, o.ativo,
		(SELECT count(*) FROM organizacao_membros m WHERE m.organizacao_id = o.id) AS membros FROM organizacoes o ORDER BY o.nome`).
		Scan(&out).Error; err != nil {
		return nil, err
	}
	for i := range out {
		out[i].Gestores = []string{}
		s.db.WithContext(ctx).Raw(`SELECT COALESCE(u.nome,'') FROM organizacao_membros m JOIN usuarios u ON u.id = m.usuario_id
			WHERE m.organizacao_id = ? AND m.papel = 'gestor' ORDER BY u.nome`, out[i].ID).Scan(&out[i].Gestores)
	}
	return out, nil
}

// DadosOrganizacao e o corpo de criacao/edicao (admin).
type DadosOrganizacao struct {
	Nome          *string `json:"nome"`
	Tipo          *string `json:"tipo"`
	CpfCnpj       *string `json:"cpf_cnpj"`
	EmailCobranca *string `json:"email_cobranca"`
	Ativo         *bool   `json:"ativo"`
	GestorEmail   string  `json:"gestor_email"`
}

func validarDadosOrg(d *DadosOrganizacao, criando bool) error {
	det := map[string]interface{}{}
	if d.Nome != nil {
		n := strings.TrimSpace(*d.Nome)
		d.Nome = &n
	}
	if (criando && (d.Nome == nil || *d.Nome == "")) || (d.Nome != nil && (len(*d.Nome) < 2 || len(*d.Nome) > 200)) {
		det["nome"] = "Informe o nome da organização."
	}
	if d.Tipo != nil {
		switch *d.Tipo {
		case "integradora", "cooperativa", "consultoria", "outra":
		default:
			det["tipo"] = "Tipo deve ser integradora, cooperativa, consultoria ou outra."
		}
	}
	if d.CpfCnpj != nil {
		doc := cobranca.NormalizarDocumento(*d.CpfCnpj)
		if doc != "" && !cobranca.DocumentoValido(doc) {
			det["cpf_cnpj"] = "CNPJ ou CPF inválido."
		}
		d.CpfCnpj = &doc
	}
	if criando && strings.TrimSpace(d.GestorEmail) == "" {
		det["gestor_email"] = "Informe o e-mail de quem vai gerir a organização."
	}
	if len(det) > 0 {
		return &Erro{Status: http.StatusUnprocessableEntity, Code: "VALIDATION_ERROR", Message: "Confira os dados da organização.", Details: det}
	}
	return nil
}

func nilSeVazio(p *string) interface{} {
	if p == nil || *p == "" {
		return nil
	}
	return *p
}

// CriarOrganizacao cria a organizacao com o primeiro gestor (admin).
func (s *Service) CriarOrganizacao(ctx context.Context, d DadosOrganizacao) (*OrganizacaoAdmin, error) {
	if err := validarDadosOrg(&d, true); err != nil {
		return nil, err
	}
	tipo := "cooperativa"
	if d.Tipo != nil {
		tipo = *d.Tipo
	}
	var id uuid.UUID
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		uid, utipo, err := s.usuarioPorEmail(ctx, tx, d.GestorEmail)
		if err != nil {
			return err
		}
		if err := validarPapel(PapelGestor, utipo); err != nil {
			return err
		}
		if err := tx.Raw(`INSERT INTO organizacoes (nome, tipo, cpf_cnpj, email_cobranca) VALUES (?, ?, ?, ?) RETURNING id`,
			*d.Nome, tipo, nilSeVazio(d.CpfCnpj), nilSeVazio(d.EmailCobranca)).Row().Scan(&id); err != nil {
			return err
		}
		return tx.Exec(`INSERT INTO organizacao_membros (organizacao_id, usuario_id, papel) VALUES (?, ?, 'gestor')`, id, uid).Error
	})
	if err != nil {
		return nil, err
	}
	return s.orgAdmin(ctx, id)
}

func (s *Service) orgAdmin(ctx context.Context, id uuid.UUID) (*OrganizacaoAdmin, error) {
	os, err := s.ListarOrganizacoes(ctx)
	if err != nil {
		return nil, err
	}
	for i := range os {
		if os[i].ID == id {
			return &os[i], nil
		}
	}
	return nil, errNaoEncontrado
}

// AtualizarOrganizacao edita os dados (admin).
func (s *Service) AtualizarOrganizacao(ctx context.Context, id uuid.UUID, d DadosOrganizacao) (*OrganizacaoAdmin, error) {
	if err := validarDadosOrg(&d, false); err != nil {
		return nil, err
	}
	upd := map[string]interface{}{}
	if d.Nome != nil {
		upd["nome"] = *d.Nome
	}
	if d.Tipo != nil {
		upd["tipo"] = *d.Tipo
	}
	if d.CpfCnpj != nil {
		upd["cpf_cnpj"] = nilSeVazio(d.CpfCnpj)
	}
	if d.EmailCobranca != nil {
		upd["email_cobranca"] = nilSeVazio(d.EmailCobranca)
	}
	if d.Ativo != nil {
		upd["ativo"] = *d.Ativo
	}
	if len(upd) > 0 {
		res := s.db.WithContext(ctx).Table("organizacoes").Where("id = ?", id).Updates(upd)
		if res.Error != nil {
			return nil, res.Error
		}
		if res.RowsAffected == 0 {
			return nil, errNaoEncontrado
		}
	}
	return s.orgAdmin(ctx, id)
}
