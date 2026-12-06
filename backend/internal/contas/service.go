// Package contas implementa o cadastro com escolha de perfil e aceites
// (D80, D83), os cooperados criados pelo tecnico e os convites (D81, D82),
// o controle do produtor sobre os tecnicos com acesso e as organizacoes
// (D84).
package contas

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/cobranca"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// ConviteTTL e a validade do convite.
const ConviteTTL = 14 * 24 * time.Hour

// Mailer entrega e-mails (notificacao.Mailer; Mailpit no desenvolvimento).
type Mailer interface {
	EnviarEmail(ctx context.Context, para, assunto, corpo string) error
}

// Service reune as regras de contas.
type Service struct {
	db         *gorm.DB
	cob        *cobranca.Service
	mailer     Mailer
	log        *slog.Logger
	appURL     string
	bcryptCost int
	now        func() time.Time
	// emailSync entrega o e-mail no mesmo goroutine (testes).
	emailSync bool
}

// Options configura o service.
type Options struct {
	Cobranca   *cobranca.Service
	Mailer     Mailer
	Logger     *slog.Logger
	AppURL     string
	BcryptCost int
	EmailSync  bool
}

// New cria o service.
func New(db *gorm.DB, o Options) *Service {
	if o.Logger == nil {
		o.Logger = slog.Default()
	}
	if o.BcryptCost == 0 {
		o.BcryptCost = 12
	}
	return &Service{db: db, cob: o.Cobranca, mailer: o.Mailer, log: o.Logger, appURL: strings.TrimRight(o.AppURL, "/"),
		bcryptCost: o.BcryptCost, now: time.Now, emailSync: o.EmailSync}
}

// Erro e uma recusa de regra (reaproveita o formato da cobranca).
type Erro = cobranca.Erro

func negocio(status int, code, msg string) *Erro {
	return &Erro{Status: status, Code: code, Message: msg}
}

var errNaoEncontrado = cobranca.ErrNaoEncontrado

// Meta descreve o cliente (prova do aceite).
type Meta struct {
	IP        string
	UserAgent string
}

func corta(s string, n int) string {
	if len(s) > n {
		return s[:n]
	}
	return s
}

// RegistrarAceite grava o aceite de um documento.
func (s *Service) RegistrarAceite(ctx context.Context, tx *gorm.DB, usuarioID uuid.UUID, documento, versao string, referente *uuid.UUID, m Meta) error {
	return tx.WithContext(ctx).Exec(`INSERT INTO aceites_termos (usuario_id, documento, versao, referente_a, ip, user_agent)
		VALUES (?, ?, ?, ?, ?, ?)`, usuarioID, documento, versao, referente, corta(m.IP, 45), corta(m.UserAgent, 300)).Error
}

// PosCadastro registra os aceites do cadastro publico e inicia o teste do
// produtor (plano opcional escolhido no cadastro).
func (s *Service) PosCadastro(ctx context.Context, usuarioID uuid.UUID, tipo string, planoID *uuid.UUID, m Meta) error {
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := s.RegistrarAceite(ctx, tx, usuarioID, "aviso_privacidade", privacidade.VersaoAviso, nil, m); err != nil {
			return err
		}
		if err := s.RegistrarAceite(ctx, tx, usuarioID, "termo_uso", privacidade.VersaoTermoUso, nil, m); err != nil {
			return err
		}
		if tipo == model.TipoProdutor && s.cob != nil {
			return s.cob.IniciarTrial(ctx, tx, usuarioID, planoID)
		}
		return nil
	})
}

// ── Cooperados (tecnico) ──────────────────────────────────────────────────

// GranjaResumo e uma granja do cooperado.
type GranjaResumo struct {
	ID      uuid.UUID `json:"id"`
	Nome    string    `json:"nome"`
	Cidade  string    `json:"cidade"`
	Estado  string    `json:"estado"`
	Galpoes int       `json:"galpoes"`
}

// ConviteResumo e o estado do convite em aberto.
type ConviteResumo struct {
	ExpiraEm  time.Time `json:"expira_em"`
	EnviadoEm time.Time `json:"enviado_em"`
	Expirado  bool      `json:"expirado"`
}

// PatrocinioCooperado diz quem paga o plano do cooperado.
type PatrocinioCooperado struct {
	PatrocinadorTipo string `json:"patrocinador_tipo"`
	PatrocinadorNome string `json:"patrocinador_nome"`
	Meu              bool   `json:"meu"`
}

// Cooperado e um produtor vinculado ao tecnico.
type Cooperado struct {
	ProdutorID   uuid.UUID            `json:"produtor_id"`
	Nome         string               `json:"nome"`
	Email        string               `json:"email"`
	Telefone     string               `json:"telefone"`
	Situacao     string               `json:"situacao"`
	Acesso       string               `json:"acesso"`
	Origem       string               `json:"origem"`
	Granjas      []GranjaResumo       `json:"granjas"`
	GalpoesTotal int                  `json:"galpoes_total"`
	Convite      *ConviteResumo       `json:"convite"`
	Patrocinio   *PatrocinioCooperado `json:"patrocinio"`
}

// ListarCooperados lista os produtores vinculados ao tecnico.
func (s *Service) ListarCooperados(ctx context.Context, tecnicoID uuid.UUID) ([]Cooperado, error) {
	var base []struct {
		ProdutorID                              uuid.UUID
		Nome, Email, Telefone, Situacao, Acesso string
		Origem                                  string
	}
	if err := s.db.WithContext(ctx).Raw(`SELECT u.id AS produtor_id, COALESCE(u.nome,'') AS nome, COALESCE(u.email,'') AS email,
			COALESCE(u.telefone,'') AS telefone, u.situacao, tp.acesso, tp.origem
		FROM tecnico_produtores tp JOIN usuarios u ON u.id = tp.produtor_id
		WHERE tp.tecnico_id = ? AND u.anonimizado_em IS NULL ORDER BY u.situacao DESC, u.nome`, tecnicoID).Scan(&base).Error; err != nil {
		return nil, err
	}
	out := make([]Cooperado, 0, len(base))
	for _, b := range base {
		c := Cooperado{ProdutorID: b.ProdutorID, Nome: b.Nome, Email: b.Email, Telefone: b.Telefone, Situacao: b.Situacao,
			Acesso: b.Acesso, Origem: b.Origem, Granjas: []GranjaResumo{}}
		if err := s.db.WithContext(ctx).Raw(`SELECT g.id, g.nome, COALESCE(g.cidade,'') AS cidade, COALESCE(g.estado,'') AS estado,
				(SELECT count(*) FROM galpaos x WHERE x.granja_id = g.id) AS galpoes
			FROM granjas g WHERE g.usuario_id = ? ORDER BY g.nome`, b.ProdutorID).Scan(&c.Granjas).Error; err != nil {
			return nil, err
		}
		for _, g := range c.Granjas {
			c.GalpoesTotal += g.Galpoes
		}
		var cv []ConviteResumo
		s.db.WithContext(ctx).Raw(`SELECT expira_em, enviado_em FROM convites WHERE produtor_id = ? AND aceito_em IS NULL AND revogado_em IS NULL`,
			b.ProdutorID).Scan(&cv)
		if len(cv) > 0 && b.Situacao == model.SituacaoConvidado {
			cv[0].Expirado = s.now().After(cv[0].ExpiraEm)
			c.Convite = &cv[0]
		}
		var pt []struct {
			Tipo      string
			Nome      string
			UsuarioID *uuid.UUID
		}
		s.db.WithContext(ctx).Raw(`SELECT a.pagador_tipo AS tipo, COALESCE(o.nome, u.nome, '') AS nome, a.usuario_id
			FROM patrocinios p JOIN assinaturas a ON a.id = p.assinatura_id
			LEFT JOIN organizacoes o ON o.id = a.organizacao_id LEFT JOIN usuarios u ON u.id = a.usuario_id
			WHERE p.produtor_id = ? AND p.fim IS NULL`, b.ProdutorID).Scan(&pt)
		if len(pt) > 0 {
			c.Patrocinio = &PatrocinioCooperado{PatrocinadorTipo: pt[0].Tipo, PatrocinadorNome: pt[0].Nome,
				Meu: pt[0].UsuarioID != nil && *pt[0].UsuarioID == tecnicoID}
		}
		out = append(out, c)
	}
	return out, nil
}

// NovoCooperado e o pedido de cadastro do tecnico.
type NovoCooperado struct {
	Produtor struct {
		Nome     string `json:"nome"`
		Email    string `json:"email"`
		Telefone string `json:"telefone"`
		CpfCnpj  string `json:"cpf_cnpj"`
	} `json:"produtor"`
	Granja struct {
		Nome   string `json:"nome"`
		Cidade string `json:"cidade"`
		Estado string `json:"estado"`
	} `json:"granja"`
	Galpoes []struct {
		Nome       string `json:"nome"`
		Capacidade *int   `json:"capacidade"`
	} `json:"galpoes"`
	DeclaracaoAutorizacao bool       `json:"declaracao_autorizacao"`
	Patrocinar            bool       `json:"patrocinar"`
	OrganizacaoID         *uuid.UUID `json:"organizacao_id"`
}

// ConviteLink e o link pronto para enviar ao produtor.
type ConviteLink struct {
	Link         string    `json:"link"`
	WhatsappURL  string    `json:"whatsapp_url"`
	Mensagem     string    `json:"mensagem"`
	ExpiraEm     time.Time `json:"expira_em"`
	EmailEnviado bool      `json:"email_enviado"`
}

// VersaoDeclaracao e a versao do texto da declaracao do tecnico.
const VersaoDeclaracao = "2026-12-06"

func validarNovo(n *NovoCooperado) error {
	n.Produtor.Nome = strings.TrimSpace(n.Produtor.Nome)
	n.Produtor.Email = strings.ToLower(strings.TrimSpace(n.Produtor.Email))
	n.Produtor.Telefone = strings.TrimSpace(n.Produtor.Telefone)
	n.Granja.Nome = strings.TrimSpace(n.Granja.Nome)
	n.Granja.Estado = strings.ToUpper(strings.TrimSpace(n.Granja.Estado))
	det := map[string]interface{}{}
	if len(n.Produtor.Nome) < 2 || len(n.Produtor.Nome) > 200 {
		det["produtor.nome"] = "Informe o nome do produtor."
	}
	if !strings.Contains(n.Produtor.Email, "@") || strings.ContainsAny(n.Produtor.Email, " \r\n") || len(n.Produtor.Email) > 200 {
		det["produtor.email"] = "Informe um e-mail válido: o convite vai para ele."
	}
	if d := cobranca.NormalizarDocumento(n.Produtor.CpfCnpj); d != "" && !cobranca.DocumentoValido(d) {
		det["produtor.cpf_cnpj"] = "CPF ou CNPJ inválido."
	}
	if n.Granja.Nome == "" || len(n.Granja.Nome) > 200 {
		det["granja.nome"] = "Informe o nome da granja."
	}
	if n.Granja.Estado != "" && len(n.Granja.Estado) != 2 {
		det["granja.estado"] = "Use a sigla do estado (ex.: SC)."
	}
	if len(n.Galpoes) == 0 || len(n.Galpoes) > 50 {
		det["galpoes"] = "Cadastre de 1 a 50 galpões."
	}
	for i, g := range n.Galpoes {
		if strings.TrimSpace(g.Nome) == "" || len(g.Nome) > 100 {
			det[fmt.Sprintf("galpoes.%d.nome", i)] = "Informe o nome do galpão."
		}
		if g.Capacidade != nil && *g.Capacidade <= 0 {
			det[fmt.Sprintf("galpoes.%d.capacidade", i)] = "A capacidade precisa ser maior que zero."
		}
	}
	if !n.DeclaracaoAutorizacao {
		det["declaracao_autorizacao"] = "Confirme que o produtor autorizou o cadastro dos dados dele."
	}
	if len(det) > 0 {
		return &Erro{Status: http.StatusUnprocessableEntity, Code: "VALIDATION_ERROR", Message: "Confira os dados do cooperado.", Details: det}
	}
	return nil
}

// CriarCooperado cadastra produtor convidado + granja + galpoes, vincula o
// tecnico com acesso de gestao, registra a declaracao de autorizacao,
// inicia o teste (na faixa que comporta os galpoes) e gera o convite.
func (s *Service) CriarCooperado(ctx context.Context, tecnicoID uuid.UUID, n NovoCooperado, m Meta) (*Cooperado, *ConviteLink, error) {
	if err := validarNovo(&n); err != nil {
		return nil, nil, err
	}
	var produtorID uuid.UUID
	var raw string
	var tecnicoNome string
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var existe int64
		if err := tx.Model(&model.Usuario{}).Where("lower(login) = ? OR lower(email) = ?", n.Produtor.Email, n.Produtor.Email).Count(&existe).Error; err != nil {
			return err
		}
		if existe > 0 {
			return negocio(http.StatusConflict, "EMAIL_EXISTS",
				"Este e-mail já tem conta no Granjex. Peça ao produtor para entrar com a conta dele; o vínculo com técnico é feito pelo suporte.")
		}
		if n.OrganizacaoID != nil {
			var ok int64
			tx.Raw(`SELECT count(*) FROM organizacao_membros WHERE organizacao_id = ? AND usuario_id = ? AND papel IN ('tecnico','gestor')`,
				*n.OrganizacaoID, tecnicoID).Scan(&ok)
			if ok == 0 {
				return errNaoEncontrado
			}
		}
		tx.Raw(`SELECT COALESCE(nome,'') FROM usuarios WHERE id = ?`, tecnicoID).Scan(&tecnicoNome)
		senha := make([]byte, 32)
		if _, err := rand.Read(senha); err != nil {
			return err
		}
		u := model.Usuario{Login: n.Produtor.Email, Email: n.Produtor.Email, Nome: n.Produtor.Nome, Telefone: n.Produtor.Telefone,
			Tipo: model.TipoProdutor, Ativo: true, Situacao: model.SituacaoConvidado, CriadoPor: &tecnicoID}
		if d := cobranca.NormalizarDocumento(n.Produtor.CpfCnpj); d != "" {
			u.CpfCnpj = &d
		}
		// Senha aleatoria descartada: o convidado nao entra ate aceitar o convite.
		if err := u.SetPassword(hex.EncodeToString(senha), s.bcryptCost); err != nil {
			return err
		}
		if err := tx.Create(&u).Error; err != nil {
			return err
		}
		produtorID = u.ID
		g := model.Granja{UsuarioID: u.ID, Nome: n.Granja.Nome, Cidade: strings.TrimSpace(n.Granja.Cidade), Estado: n.Granja.Estado}
		if err := tx.Create(&g).Error; err != nil {
			return err
		}
		for _, gp := range n.Galpoes {
			gid := g.ID
			if err := tx.Create(&model.Galpao{UsuarioID: u.ID, GranjaID: &gid, Nome: strings.TrimSpace(gp.Nome), Capacidade: gp.Capacidade}).Error; err != nil {
				return err
			}
		}
		if err := tx.Create(&model.TecnicoProdutor{TecnicoID: tecnicoID, ProdutorID: u.ID, Acesso: "gestao", Origem: "cooperado"}).Error; err != nil {
			return err
		}
		if err := s.RegistrarAceite(ctx, tx, tecnicoID, "declaracao_autorizacao", VersaoDeclaracao, &u.ID, m); err != nil {
			return err
		}
		if n.OrganizacaoID != nil {
			if err := tx.Exec(`INSERT INTO organizacao_membros (organizacao_id, usuario_id, papel) VALUES (?, ?, 'produtor') ON CONFLICT DO NOTHING`,
				*n.OrganizacaoID, u.ID).Error; err != nil {
				return err
			}
		}
		if s.cob != nil {
			planoID, err := s.planoQueComporta(ctx, len(n.Galpoes))
			if err != nil {
				return err
			}
			if err := s.cob.IniciarTrial(ctx, tx, u.ID, planoID); err != nil {
				return err
			}
		}
		var err error
		raw, err = s.novoConvite(ctx, tx, u.ID, tecnicoID)
		return err
	})
	if err != nil {
		return nil, nil, err
	}
	if n.Patrocinar && s.cob != nil {
		if _, err := s.cob.Patrocinar(ctx, cobranca.PagadorUsuario(cobranca.PagadorTecnico, tecnicoID), tecnicoID, []uuid.UUID{produtorID}, ""); err != nil {
			// O cooperado foi criado; o patrocinio pode ser feito depois na tela de patrocinios.
			s.log.Warn("cooperado criado sem patrocinio", slog.Any("error", err))
		}
	}
	link := s.montarLink(raw, n.Produtor.Nome, n.Produtor.Telefone, tecnicoNome)
	link.EmailEnviado = s.enviarConvite(ctx, n.Produtor.Email, n.Produtor.Nome, tecnicoNome, link)
	coops, err := s.ListarCooperados(ctx, tecnicoID)
	if err != nil {
		return nil, nil, err
	}
	for i := range coops {
		if coops[i].ProdutorID == produtorID {
			return &coops[i], link, nil
		}
	}
	return nil, link, nil
}

func (s *Service) planoQueComporta(ctx context.Context, n int) (*uuid.UUID, error) {
	par, err := s.cob.Parametros(ctx)
	if err != nil {
		return nil, err
	}
	planos, err := s.cob.PlanosAtivos(ctx)
	if err != nil {
		return nil, err
	}
	// Plano do teste padrao, se comportar; senao, a menor faixa que comporta.
	for _, p := range planos {
		if par.TrialPlanoID != nil && p.ID == *par.TrialPlanoID && (p.MaxGalpoes == nil || *p.MaxGalpoes >= n) {
			return &p.ID, nil
		}
	}
	fx := make([]cobranca.PlanoFaixa, len(planos))
	for i, p := range planos {
		fx[i] = cobranca.PlanoFaixa{ID: p.ID.String(), MaxGalpoes: p.MaxGalpoes, Preco: p.PrecoCentavos, Ordem: p.Ordem}
	}
	if i := cobranca.EscolherFaixa(fx, n); i >= 0 {
		return &planos[i].ID, nil
	}
	return nil, nil
}

// novoConvite revoga o convite em aberto e cria outro; devolve o token cru.
func (s *Service) novoConvite(ctx context.Context, tx *gorm.DB, produtorID, tecnicoID uuid.UUID) (string, error) {
	if err := tx.WithContext(ctx).Exec(`UPDATE convites SET revogado_em = now() WHERE produtor_id = ? AND aceito_em IS NULL AND revogado_em IS NULL`,
		produtorID).Error; err != nil {
		return "", err
	}
	raw, hash, err := auth.NewOpaqueToken()
	if err != nil {
		return "", err
	}
	err = tx.WithContext(ctx).Exec(`INSERT INTO convites (token_hash, produtor_id, tecnico_id, expira_em) VALUES (?, ?, ?, ?)`,
		hash, produtorID, tecnicoID, s.now().Add(ConviteTTL)).Error
	return raw, err
}

func (s *Service) montarLink(raw, produtorNome, telefone, tecnicoNome string) *ConviteLink {
	base := s.appURL
	if base == "" {
		base = "http://localhost:18000"
	}
	link := base + "/#/convite/" + raw
	primeiro := strings.Fields(produtorNome)
	nome := produtorNome
	if len(primeiro) > 0 {
		nome = primeiro[0]
	}
	msg := fmt.Sprintf("Olá, %s! %s cadastrou a sua granja no Granjex. Para ver os dados e assumir a sua conta, abra o link e crie a sua senha: %s",
		nome, tecnicoNome, link)
	wa := "https://wa.me/"
	if tel := cobranca.NormalizarDocumento(telefone); len(tel) >= 10 {
		if !strings.HasPrefix(tel, "55") || len(tel) <= 11 {
			tel = "55" + tel
		}
		wa += tel
	}
	wa += "?text=" + url.QueryEscape(msg)
	return &ConviteLink{Link: link, WhatsappURL: wa, Mensagem: msg, ExpiraEm: s.now().Add(ConviteTTL)}
}

func (s *Service) enviarConvite(ctx context.Context, email, nome, tecnico string, l *ConviteLink) bool {
	if s.mailer == nil {
		return false
	}
	assunto := "Convite para o Granjex"
	corpo := fmt.Sprintf("Olá, %s.\n\n%s cadastrou a sua granja no Granjex, o sistema de gestão de granjas.\n\n"+
		"Para ver os seus dados e assumir a sua conta, abra o link abaixo e crie a sua senha:\n\n%s\n\n"+
		"Ao aceitar, você passa a ser o dono dos dados e pode, a qualquer momento, reduzir ou retirar o acesso do técnico.\n"+
		"O convite vale até %s.\n\nSe você não conhece este técnico, ignore este e-mail.\n\nEquipe Granjex",
		nome, tecnico, l.Link, l.ExpiraEm.In(model.LocationOrDefault("")).Format("02/01/2006"))
	enviar := func() {
		c, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		if err := s.mailer.EnviarEmail(c, email, assunto, corpo); err != nil {
			s.log.Warn("falha ao enviar convite por e-mail", slog.Any("error", err))
		}
	}
	if s.emailSync {
		enviar()
	} else {
		go enviar()
	}
	return true
}

func (s *Service) vinculoDe(ctx context.Context, tecnicoID, produtorID uuid.UUID) (situacao, email, nome, telefone string, err error) {
	var row struct{ Situacao, Email, Nome, Telefone string }
	res := s.db.WithContext(ctx).Raw(`SELECT u.situacao, COALESCE(u.email,'') AS email, COALESCE(u.nome,'') AS nome, COALESCE(u.telefone,'') AS telefone
		FROM tecnico_produtores tp JOIN usuarios u ON u.id = tp.produtor_id WHERE tp.tecnico_id = ? AND tp.produtor_id = ?`,
		tecnicoID, produtorID).Scan(&row)
	if res.Error != nil {
		return "", "", "", "", res.Error
	}
	if res.RowsAffected == 0 {
		return "", "", "", "", errNaoEncontrado
	}
	return row.Situacao, row.Email, row.Nome, row.Telefone, nil
}

// ReenviarConvite gera um convite novo (o anterior deixa de valer).
func (s *Service) ReenviarConvite(ctx context.Context, tecnicoID, produtorID uuid.UUID) (*ConviteLink, error) {
	sit, email, nome, tel, err := s.vinculoDe(ctx, tecnicoID, produtorID)
	if err != nil {
		return nil, err
	}
	if sit != model.SituacaoConvidado {
		return nil, negocio(http.StatusConflict, "JA_ATIVO", "Este produtor já ativou a conta.")
	}
	var raw, tecNome string
	err = s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		tx.Raw(`SELECT COALESCE(nome,'') FROM usuarios WHERE id = ?`, tecnicoID).Scan(&tecNome)
		var e error
		raw, e = s.novoConvite(ctx, tx, produtorID, tecnicoID)
		return e
	})
	if err != nil {
		return nil, err
	}
	l := s.montarLink(raw, nome, tel, tecNome)
	l.EmailEnviado = s.enviarConvite(ctx, email, nome, tecNome, l)
	return l, nil
}

// RevogarConvite cancela o convite em aberto.
func (s *Service) RevogarConvite(ctx context.Context, tecnicoID, produtorID uuid.UUID) error {
	if _, _, _, _, err := s.vinculoDe(ctx, tecnicoID, produtorID); err != nil {
		return err
	}
	return s.db.WithContext(ctx).Exec(`UPDATE convites SET revogado_em = now() WHERE produtor_id = ? AND aceito_em IS NULL AND revogado_em IS NULL`,
		produtorID).Error
}

// ConvitePublico e o que a tela de aceite mostra.
type ConvitePublico struct {
	ProdutorNome string         `json:"produtor_nome"`
	Email        string         `json:"email"`
	TecnicoNome  string         `json:"tecnico_nome"`
	Granjas      []GranjaResumo `json:"granjas"`
	ExpiraEm     time.Time      `json:"expira_em"`
}

type conviteRow struct {
	ID         uuid.UUID
	ProdutorID uuid.UUID
	TecnicoID  uuid.UUID
	ExpiraEm   time.Time
}

func (s *Service) conviteValido(ctx context.Context, db *gorm.DB, token string, lock bool) (*conviteRow, error) {
	if len(token) < 20 || len(token) > 200 {
		return nil, errConviteInvalido
	}
	q := `SELECT c.id, c.produtor_id, c.tecnico_id, c.expira_em FROM convites c JOIN usuarios u ON u.id = c.produtor_id
		WHERE c.token_hash = ? AND c.aceito_em IS NULL AND c.revogado_em IS NULL AND u.situacao = 'convidado'`
	if lock {
		q += " FOR UPDATE OF c"
	}
	var r conviteRow
	res := db.WithContext(ctx).Raw(q, auth.HashToken(token)).Scan(&r)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 || s.now().After(r.ExpiraEm) {
		return nil, errConviteInvalido
	}
	return &r, nil
}

var errConviteInvalido = negocio(http.StatusNotFound, "CONVITE_INVALIDO",
	"Este convite não vale mais: pode ter expirado, sido usado ou substituído. Peça um novo link ao seu técnico.")

// Convite devolve os dados publicos do convite.
func (s *Service) Convite(ctx context.Context, token string) (*ConvitePublico, error) {
	r, err := s.conviteValido(ctx, s.db, token, false)
	if err != nil {
		return nil, err
	}
	out := &ConvitePublico{ExpiraEm: r.ExpiraEm, Granjas: []GranjaResumo{}}
	s.db.WithContext(ctx).Raw(`SELECT COALESCE(nome,'') FROM usuarios WHERE id = ?`, r.TecnicoID).Scan(&out.TecnicoNome)
	var u struct{ Nome, Email string }
	s.db.WithContext(ctx).Raw(`SELECT COALESCE(nome,'') AS nome, COALESCE(email,'') AS email FROM usuarios WHERE id = ?`, r.ProdutorID).Scan(&u)
	out.ProdutorNome, out.Email = u.Nome, u.Email
	if err := s.db.WithContext(ctx).Raw(`SELECT g.id, g.nome, COALESCE(g.cidade,'') AS cidade, COALESCE(g.estado,'') AS estado,
			(SELECT count(*) FROM galpaos x WHERE x.granja_id = g.id) AS galpoes FROM granjas g WHERE g.usuario_id = ? ORDER BY g.nome`,
		r.ProdutorID).Scan(&out.Granjas).Error; err != nil {
		return nil, err
	}
	return out, nil
}

// AceitarConvite ativa a conta: define a senha, registra os aceites e torna
// o produtor dono ativo. O tecnico continua com acesso de gestao (D82).
func (s *Service) AceitarConvite(ctx context.Context, token, senha, versaoAviso, versaoTermo string, m Meta) (*model.Usuario, error) {
	if len(senha) < 8 || len(senha) > 72 {
		return nil, &Erro{Status: http.StatusUnprocessableEntity, Code: "VALIDATION_ERROR", Message: "A senha precisa ter de 8 a 72 caracteres.",
			Details: map[string]interface{}{"senha": "min=8"}}
	}
	if versaoAviso != privacidade.VersaoAviso {
		return nil, negocio(http.StatusUnprocessableEntity, "AVISO_PRIVACIDADE_NAO_ACEITO", "É preciso aceitar a versão vigente do aviso de privacidade.")
	}
	if versaoTermo != privacidade.VersaoTermoUso {
		return nil, negocio(http.StatusUnprocessableEntity, "TERMO_USO_NAO_ACEITO", "É preciso aceitar a versão vigente do termo de uso.")
	}
	var u model.Usuario
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		r, err := s.conviteValido(ctx, tx, token, true)
		if err != nil {
			return err
		}

		if err := tx.First(&u, "id = ?", r.ProdutorID).Error; err != nil {
			return err
		}
		if err := u.SetPassword(senha, s.bcryptCost); err != nil {
			return err
		}
		agora := s.now().UTC()
		va := versaoAviso
		u.Situacao, u.TermosVersao, u.TermosAceitosEm = model.SituacaoAtivo, &va, &agora
		if err := tx.Model(&u).Updates(map[string]interface{}{"password_digest": u.PasswordDigest, "situacao": model.SituacaoAtivo,
			"termos_versao": va, "termos_aceitos_em": agora}).Error; err != nil {
			return err
		}
		if err := tx.Exec(`UPDATE convites SET aceito_em = now() WHERE id = ?`, r.ID).Error; err != nil {
			return err
		}
		if err := s.RegistrarAceite(ctx, tx, u.ID, "aviso_privacidade", privacidade.VersaoAviso, nil, m); err != nil {
			return err
		}
		return s.RegistrarAceite(ctx, tx, u.ID, "termo_uso", privacidade.VersaoTermoUso, nil, m)
	})
	if err != nil {
		return nil, err
	}
	return &u, nil
}

// ── Tecnicos com acesso (produtor) ────────────────────────────────────────

// TecnicoAcesso e um tecnico com acesso aos dados do produtor.
type TecnicoAcesso struct {
	TecnicoID uuid.UUID `json:"tecnico_id"`
	Nome      string    `json:"nome"`
	Email     string    `json:"email"`
	Telefone  string    `json:"telefone"`
	Acesso    string    `json:"acesso"`
	Origem    string    `json:"origem"`
	Desde     time.Time `json:"desde"`
}

// TecnicosDoProdutor lista quem acessa os dados do produtor.
func (s *Service) TecnicosDoProdutor(ctx context.Context, produtorID uuid.UUID) ([]TecnicoAcesso, error) {
	out := []TecnicoAcesso{}
	err := s.db.WithContext(ctx).Raw(`SELECT t.id AS tecnico_id, COALESCE(t.nome,'') AS nome, COALESCE(t.email,'') AS email,
			COALESCE(t.telefone,'') AS telefone, tp.acesso, tp.origem, tp.created_at AS desde
		FROM tecnico_produtores tp JOIN usuarios t ON t.id = tp.tecnico_id WHERE tp.produtor_id = ? ORDER BY t.nome`, produtorID).Scan(&out).Error
	return out, err
}

// AlterarAcesso muda o nivel de acesso de um tecnico (so o produtor dono).
func (s *Service) AlterarAcesso(ctx context.Context, produtorID, tecnicoID uuid.UUID, acesso string) (*TecnicoAcesso, error) {
	if acesso != "leitura" && acesso != "gestao" {
		return nil, negocio(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "O acesso deve ser leitura ou gestao.")
	}
	res := s.db.WithContext(ctx).Exec(`UPDATE tecnico_produtores SET acesso = ? WHERE produtor_id = ? AND tecnico_id = ?`, acesso, produtorID, tecnicoID)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, errNaoEncontrado
	}
	ts, err := s.TecnicosDoProdutor(ctx, produtorID)
	if err != nil {
		return nil, err
	}
	for i := range ts {
		if ts[i].TecnicoID == tecnicoID {
			return &ts[i], nil
		}
	}
	return nil, errNaoEncontrado
}

// RevogarTecnico remove o vinculo (o tecnico perde todo acesso).
func (s *Service) RevogarTecnico(ctx context.Context, produtorID, tecnicoID uuid.UUID) error {
	res := s.db.WithContext(ctx).Exec(`DELETE FROM tecnico_produtores WHERE produtor_id = ? AND tecnico_id = ?`, produtorID, tecnicoID)
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		return errNaoEncontrado
	}
	return nil
}
