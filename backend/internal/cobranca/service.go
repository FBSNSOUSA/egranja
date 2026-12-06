package cobranca

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Notificador avisa usuarios (central in-app + e-mail; o server liga ao
// notificacao.Service).
type Notificador interface {
	Notificar(ctx context.Context, usuarios []uuid.UUID, titulo, corpo, rota string)
}

// Options configura o service.
type Options struct {
	Gateway Gateway
	Logger  *slog.Logger
	Notif   Notificador
	// NFSe liga o agendamento da NFS-e quando a fatura e paga (D91).
	NFSe          bool
	NFSeDescricao string
	Now           func() time.Time
}

// Service concentra as regras de cobranca.
type Service struct {
	db    *gorm.DB
	gw    Gateway
	log   *slog.Logger
	notif Notificador
	nfse  bool
	nfseD string
	now   func() time.Time
}

// New cria o service.
func New(db *gorm.DB, o Options) *Service {
	if o.Now == nil {
		o.Now = time.Now
	}
	if o.Logger == nil {
		o.Logger = slog.Default()
	}
	if o.NFSeDescricao == "" {
		o.NFSeDescricao = "Assinatura do software de gestão de granjas Granjex"
	}
	return &Service{db: db, gw: o.Gateway, log: o.Logger, notif: o.Notif, nfse: o.NFSe, nfseD: o.NFSeDescricao, now: o.Now}
}

// Gateway devolve o gateway em uso.
func (s *Service) Gateway() Gateway { return s.gw }

// Hoje e o dia civil no fuso padrao (America/Sao_Paulo), como data UTC.
func (s *Service) Hoje() time.Time {
	return model.DataCivil(s.now(), model.LocationOrDefault(""))
}

func (s *Service) notificar(ctx context.Context, ids []uuid.UUID, titulo, corpo string) {
	if s.notif != nil && len(ids) > 0 {
		s.notif.Notificar(ctx, ids, titulo, corpo, "/conta/plano")
	}
}

// ── Parametros e planos ───────────────────────────────────────────────────

// Parametros le os parametros do admin.
func (s *Service) Parametros(ctx context.Context) (Parametros, error) {
	var p Parametros
	err := s.db.WithContext(ctx).Raw(`SELECT carencia_inadimplencia_dias, carencia_patrocinio_dias, dias_vencimento, trial_plano_id
		FROM cobranca_parametros WHERE id = 1`).Scan(&p).Error
	if s.gw != nil {
		p.Gateway = s.gw.Nome()
	}
	return p, err
}

// AtualizarParametros grava os parametros (admin).
func (s *Service) AtualizarParametros(ctx context.Context, p Parametros) (Parametros, error) {
	if p.CarenciaInadimplenciaDias < 0 || p.CarenciaInadimplenciaDias > 90 || p.CarenciaPatrocinioDias < 0 ||
		p.CarenciaPatrocinioDias > 180 || p.DiasVencimento < 0 || p.DiasVencimento > 30 {
		return p, negocio(http.StatusUnprocessableEntity, "VALIDATION_ERROR",
			"Carência de inadimplência vai de 0 a 90 dias, a do patrocínio de 0 a 180 e o vencimento de 0 a 30 dias.")
	}
	if p.TrialPlanoID != nil {
		var n int64
		s.db.WithContext(ctx).Model(&Plano{}).Where("id = ? AND ativo", *p.TrialPlanoID).Count(&n)
		if n == 0 {
			return p, negocio(http.StatusUnprocessableEntity, "PLANO_INVALIDO", "O plano do período de teste precisa existir e estar ativo.")
		}
	}
	err := s.db.WithContext(ctx).Exec(`UPDATE cobranca_parametros SET carencia_inadimplencia_dias = ?, carencia_patrocinio_dias = ?,
		dias_vencimento = ?, trial_plano_id = ?, updated_at = now() WHERE id = 1`,
		p.CarenciaInadimplenciaDias, p.CarenciaPatrocinioDias, p.DiasVencimento, p.TrialPlanoID).Error
	if err != nil {
		return p, err
	}
	return s.Parametros(ctx)
}

// PlanosAtivos lista os planos ativos por ordem.
func (s *Service) PlanosAtivos(ctx context.Context) ([]Plano, error) {
	var ps []Plano
	err := s.db.WithContext(ctx).Where("ativo").Order("ordem, preco_centavos").Find(&ps).Error
	return ps, err
}

// TodosPlanos lista todos os planos (admin).
func (s *Service) TodosPlanos(ctx context.Context) ([]Plano, error) {
	var ps []Plano
	err := s.db.WithContext(ctx).Order("ordem, preco_centavos").Find(&ps).Error
	return ps, err
}

// SalvarPlano cria ou atualiza um plano (admin).
func (s *Service) SalvarPlano(ctx context.Context, p *Plano) error {
	if p.MaxGalpoes != nil && *p.MaxGalpoes <= 0 {
		return negocio(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "A faixa precisa ter pelo menos 1 galpão (ou ser ilimitada).")
	}
	if p.PrecoCentavos < 0 || p.TrialDias < 0 || p.TrialDias > 365 {
		return negocio(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "Preço não pode ser negativo e o teste vai de 0 a 365 dias.")
	}
	db := s.db.WithContext(ctx)
	var err error
	if p.ID == uuid.Nil {
		err = db.Create(p).Error
	} else {
		err = db.Model(&Plano{}).Where("id = ?", p.ID).Updates(map[string]interface{}{
			"codigo": p.Codigo, "nome": p.Nome, "descricao": p.Descricao, "max_galpoes": p.MaxGalpoes,
			"preco_centavos": p.PrecoCentavos, "trial_dias": p.TrialDias, "ativo": p.Ativo, "ordem": p.Ordem,
		}).Error
	}
	if err != nil && isUnique(err) {
		return negocio(http.StatusConflict, "CODIGO_EXISTENTE", "Já existe um plano com este código.")
	}
	return err
}

// Plano le um plano.
func (s *Service) Plano(ctx context.Context, id uuid.UUID) (*Plano, error) {
	var p Plano
	if err := s.db.WithContext(ctx).First(&p, "id = ?", id).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return nil, ErrNaoEncontrado
		}
		return nil, err
	}
	return &p, nil
}

func (s *Service) planoTrial(ctx context.Context, db *gorm.DB, par Parametros) (*Plano, error) {
	var p Plano
	q := db.WithContext(ctx).Where("ativo")
	if par.TrialPlanoID != nil {
		if err := q.First(&p, "id = ?", *par.TrialPlanoID).Error; err == nil {
			return &p, nil
		}
	}
	err := db.WithContext(ctx).Where("ativo").Order("ordem, preco_centavos").First(&p).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	return &p, err
}

// ── Conta do produtor ─────────────────────────────────────────────────────

type patrocinioInfo struct {
	ID               uuid.UUID
	AssinaturaID     uuid.UUID
	Inicio           time.Time
	PatrocinadorTipo string
	PatrocinadorNome string
	VencidaDesde     *time.Time
}

type conta struct {
	UsuarioID    uuid.UUID
	Nome         string
	Email        string
	Telefone     string
	CpfCnpj      *string
	Tipo         string
	CreatedAt    time.Time
	Assinatura   *Assinatura
	Virtual      bool // trial calculado (sem linha em assinaturas)
	Plano        *Plano
	Patrocinio   *patrocinioInfo
	VencidaDesde *time.Time
	GalpoesEmUso int
	Params       Parametros
	Desligada    bool
}

func (s *Service) carregarConta(ctx context.Context, db *gorm.DB, usuarioID uuid.UUID) (*conta, error) {
	c := &conta{UsuarioID: usuarioID}
	var u struct {
		Nome, Email, Telefone, Tipo string
		CpfCnpj                     *string
		CreatedAt                   time.Time
	}
	res := db.WithContext(ctx).Raw(`SELECT COALESCE(nome,'') AS nome, COALESCE(email,'') AS email, COALESCE(telefone,'') AS telefone,
		tipo, cpf_cnpj, created_at FROM usuarios WHERE id = ?`, usuarioID).Scan(&u)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, ErrNaoEncontrado
	}
	c.Nome, c.Email, c.Telefone, c.Tipo, c.CpfCnpj, c.CreatedAt = u.Nome, u.Email, u.Telefone, u.Tipo, u.CpfCnpj, u.CreatedAt

	par, err := s.Parametros(ctx)
	if err != nil {
		return nil, err
	}
	c.Params = par
	var ativos int64
	if err := db.WithContext(ctx).Model(&Plano{}).Where("ativo").Count(&ativos).Error; err != nil {
		return nil, err
	}
	c.Desligada = ativos == 0

	if err := db.WithContext(ctx).Raw(`SELECT count(*) FROM galpaos g JOIN granjas gr ON gr.id = g.granja_id
		WHERE gr.usuario_id = ?`, usuarioID).Scan(&c.GalpoesEmUso).Error; err != nil {
		return nil, err
	}

	var a Assinatura
	err = db.WithContext(ctx).Where("usuario_id = ?", usuarioID).First(&a).Error
	switch {
	case err == nil:
		c.Assinatura = &a
		var p Plano
		if err := db.WithContext(ctx).First(&p, "id = ?", a.PlanoID).Error; err != nil {
			return nil, err
		}
		c.Plano = &p
		c.VencidaDesde, err = s.vencidaDesde(ctx, db, a.ID)
		if err != nil {
			return nil, err
		}
	case errors.Is(err, gorm.ErrRecordNotFound):
		// Trial virtual: produtor sem linha (conta antiga ou criada direto).
		p, err := s.planoTrial(ctx, db, par)
		if err != nil {
			return nil, err
		}
		if p != nil {
			ate := NovaData(dia(c.CreatedAt.In(model.LocationOrDefault(""))).AddDate(0, 0, p.TrialDias))
			c.Assinatura = &Assinatura{PagadorTipo: PagadorProdutor, UsuarioID: &usuarioID, PlanoID: p.ID,
				Status: StatusTrial, FormaPagamento: FormaIndefinida, TrialAte: &ate}
			c.Plano, c.Virtual = p, true
		}
	default:
		return nil, err
	}

	var pat []patrocinioInfo
	if err := db.WithContext(ctx).Raw(`SELECT p.id, p.assinatura_id, p.inicio, a.pagador_tipo AS patrocinador_tipo,
			COALESCE(o.nome, u.nome, '') AS patrocinador_nome
		FROM patrocinios p JOIN assinaturas a ON a.id = p.assinatura_id
		LEFT JOIN organizacoes o ON o.id = a.organizacao_id
		LEFT JOIN usuarios u ON u.id = a.usuario_id
		WHERE p.produtor_id = ? AND p.fim IS NULL`, usuarioID).Scan(&pat).Error; err != nil {
		return nil, err
	}
	if len(pat) > 0 {
		c.Patrocinio = &pat[0]
		c.Patrocinio.VencidaDesde, err = s.vencidaDesde(ctx, db, pat[0].AssinaturaID)
		if err != nil {
			return nil, err
		}
	}
	return c, nil
}

func (s *Service) vencidaDesde(ctx context.Context, db *gorm.DB, assinaturaID uuid.UUID) (*time.Time, error) {
	// Row().Scan: o Scan do gorm nao aceita NULL em *time.Time.
	var v sql.NullTime
	if err := db.WithContext(ctx).Raw(`SELECT min(vencimento) FROM faturas WHERE assinatura_id = ? AND status = 'pendente' AND vencimento < ?`,
		assinaturaID, s.Hoje()).Row().Scan(&v); err != nil {
		return nil, err
	}
	if !v.Valid {
		return nil, nil
	}
	return &v.Time, nil
}

func (c *conta) entrada(hoje time.Time) Entrada {
	e := Entrada{Hoje: hoje, CobrancaDesligada: c.Desligada, CarenciaDias: c.Params.CarenciaInadimplenciaDias, VencidaDesde: c.VencidaDesde}
	if a := c.Assinatura; a != nil {
		e.Status = a.Status
		e.TrialAte, e.PeriodoFim, e.CarenciaAte = tPtr(a.TrialAte), tPtr(a.PeriodoFim), tPtr(a.CarenciaAte)
	} else if !c.Desligada {
		// Sem assinatura nem plano de teste: bloqueado (nao acontece com o
		// plano padrao configurado).
		e.Status = StatusCarencia
	}
	if p := c.Patrocinio; p != nil {
		e.Patrocinio = &EntradaPatrocinio{Nome: p.PatrocinadorNome, VencidaDesde: p.VencidaDesde}
	}
	return e
}

func tPtr(d *Data) *time.Time {
	if d == nil {
		return nil
	}
	t := d.Time
	return &t
}

// VerificarEscrita implementa authz.Cobranca (D88).
func (s *Service) VerificarEscrita(ctx context.Context, donoID uuid.UUID) error {
	c, err := s.carregarConta(ctx, s.db, donoID)
	if err != nil {
		if errors.Is(err, ErrNaoEncontrado) {
			return nil
		}
		return err
	}
	r := Avaliar(c.entrada(s.Hoje()))
	if !r.EscritaLiberada {
		return &authz.EscritaBloqueadaError{Situacao: r.Situacao, Mensagem: r.Aviso}
	}
	return nil
}

// VerificarNovoGalpao implementa authz.Cobranca (D89): recusa criar galpao
// alem da faixa do plano proprio. Patrocinados nao tem teto: a faixa do
// patrocinador acompanha o total de galpoes patrocinados (D86).
func (s *Service) VerificarNovoGalpao(ctx context.Context, donoID uuid.UUID) error {
	c, err := s.carregarConta(ctx, s.db, donoID)
	if err != nil {
		if errors.Is(err, ErrNaoEncontrado) {
			return nil
		}
		return err
	}
	if c.Desligada || c.Patrocinio != nil || c.Plano == nil || c.Plano.MaxGalpoes == nil {
		return nil
	}
	if c.GalpoesEmUso < *c.Plano.MaxGalpoes {
		return nil
	}
	e := &authz.LimiteGalpoesError{Limite: *c.Plano.MaxGalpoes, EmUso: c.GalpoesEmUso, PlanoAtual: c.Plano.Nome}
	planos, _ := s.PlanosAtivos(ctx)
	if i := escolher(planos, c.GalpoesEmUso+1); i >= 0 {
		e.Sugerido = planos[i]
		e.Mensagem = fmt.Sprintf("Seu plano %s permite %s e você já tem %d. Faça upgrade para o plano %s (%s por mês) em Meu plano para cadastrar mais galpões.",
			c.Plano.Nome, plural(*c.Plano.MaxGalpoes, "galpão", "galpões"), c.GalpoesEmUso, planos[i].Nome, Reais(planos[i].PrecoCentavos))
	} else {
		e.Mensagem = fmt.Sprintf("Seu plano %s permite %s e você já tem %d. Fale com o suporte do Granjex para ampliar.",
			c.Plano.Nome, plural(*c.Plano.MaxGalpoes, "galpão", "galpões"), c.GalpoesEmUso)
	}
	return e
}

func escolher(planos []Plano, n int) int {
	fx := make([]PlanoFaixa, len(planos))
	for i, p := range planos {
		fx[i] = p.faixa()
	}
	return EscolherFaixa(fx, n)
}

// PatrocinioResumo e o patrocinio visto pelo produtor.
type PatrocinioResumo struct {
	PatrocinadorTipo string    `json:"patrocinador_tipo"`
	PatrocinadorNome string    `json:"patrocinador_nome"`
	Desde            time.Time `json:"desde"`
}

// EstadoConta e a resposta de GET /conta/plano.
type EstadoConta struct {
	Situacao          string            `json:"situacao"`
	EscritaLiberada   bool              `json:"escrita_liberada"`
	Aviso             *string           `json:"aviso"`
	Plano             *Plano            `json:"plano"`
	LimiteGalpoes     *int              `json:"limite_galpoes"`
	GalpoesEmUso      int               `json:"galpoes_em_uso"`
	Assinatura        *AssinaturaResumo `json:"assinatura"`
	Patrocinio        *PatrocinioResumo `json:"patrocinio"`
	FaturaEmAberto    *Fatura           `json:"fatura_em_aberto"`
	PlanosDisponiveis []Plano           `json:"planos_disponiveis"`
}

// Estado monta a situacao da conta do usuario.
func (s *Service) Estado(ctx context.Context, usuarioID uuid.UUID) (*EstadoConta, error) {
	c, err := s.carregarConta(ctx, s.db, usuarioID)
	if err != nil {
		return nil, err
	}
	r := Avaliar(c.entrada(s.Hoje()))
	out := &EstadoConta{Situacao: r.Situacao, EscritaLiberada: r.EscritaLiberada, Plano: c.Plano, GalpoesEmUso: c.GalpoesEmUso}
	if r.Aviso != "" {
		out.Aviso = &r.Aviso
	}
	if c.Plano != nil && c.Patrocinio == nil {
		out.LimiteGalpoes = c.Plano.MaxGalpoes
	}
	if !c.Virtual {
		out.Assinatura = c.Assinatura.resumo()
	} else if c.Assinatura != nil {
		out.Assinatura = &AssinaturaResumo{Status: StatusTrial, FormaPagamento: FormaIndefinida, TrialAte: c.Assinatura.TrialAte}
	}
	if p := c.Patrocinio; p != nil {
		out.Patrocinio = &PatrocinioResumo{PatrocinadorTipo: p.PatrocinadorTipo, PatrocinadorNome: p.PatrocinadorNome, Desde: p.Inicio}
	}
	if c.Assinatura != nil && !c.Virtual {
		out.FaturaEmAberto, err = s.faturaEmAberto(ctx, c.Assinatura.ID)
		if err != nil {
			return nil, err
		}
	}
	if out.PlanosDisponiveis, err = s.PlanosAtivos(ctx); err != nil {
		return nil, err
	}
	return out, nil
}

func (s *Service) faturaEmAberto(ctx context.Context, assinaturaID uuid.UUID) (*Fatura, error) {
	var f Fatura
	err := s.db.WithContext(ctx).Where("assinatura_id = ? AND status = 'pendente'", assinaturaID).
		Order("vencimento").First(&f).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	s.decorar(&f, "")
	return &f, nil
}

func (s *Service) decorar(f *Fatura, pagador string) {
	f.Vencida = f.Status == FaturaPendente && f.Vencimento.Before(s.Hoje())
	if f.Itens == nil {
		f.Itens = Itens{}
	}
	if pagador != "" {
		f.PagadorNome = pagador
	}
}

// IniciarTrial cria a assinatura de teste do produtor recem-cadastrado.
// planoID opcional escolhe a faixa do teste (padrao: parametro do admin).
func (s *Service) IniciarTrial(ctx context.Context, tx *gorm.DB, usuarioID uuid.UUID, planoID *uuid.UUID) error {
	par, err := s.Parametros(ctx)
	if err != nil {
		return err
	}
	var p *Plano
	if planoID != nil {
		var pl Plano
		if err := tx.WithContext(ctx).Where("ativo").First(&pl, "id = ?", *planoID).Error; err == nil {
			p = &pl
		}
	}
	if p == nil {
		if p, err = s.planoTrial(ctx, tx, par); err != nil || p == nil {
			return err
		}
	}
	ate := NovaData(s.Hoje().AddDate(0, 0, p.TrialDias))
	a := &Assinatura{PagadorTipo: PagadorProdutor, UsuarioID: &usuarioID, PlanoID: p.ID, Status: StatusTrial,
		FormaPagamento: FormaIndefinida, TrialAte: &ate}
	return tx.WithContext(ctx).Create(a).Error
}

// garantirAssinaturaPropria materializa o trial virtual numa linha.
func (s *Service) garantirAssinaturaPropria(ctx context.Context, tx *gorm.DB, c *conta) error {
	if c.Assinatura == nil {
		return negocio(http.StatusConflict, "COBRANCA_DESLIGADA", "Não há planos ativos no momento.")
	}
	if !c.Virtual {
		return nil
	}
	if err := tx.WithContext(ctx).Create(c.Assinatura).Error; err != nil {
		return err
	}
	c.Virtual = false
	return nil
}

func (s *Service) somenteProdutor(c *conta) error {
	if c.Tipo != model.TipoProdutor {
		return negocio(http.StatusForbidden, "SOMENTE_PRODUTOR",
			"A assinatura por conta própria é do produtor. Técnicos e organizações pagam pelo patrocínio dos cooperados.")
	}
	return nil
}

func (s *Service) planoQueComporta(ctx context.Context, planoID uuid.UUID, emUso int) (*Plano, error) {
	p, err := s.Plano(ctx, planoID)
	if err != nil {
		return nil, err
	}
	if !p.Ativo {
		return nil, negocio(http.StatusUnprocessableEntity, "PLANO_INVALIDO", "Este plano não está disponível.")
	}
	if p.MaxGalpoes != nil && emUso > *p.MaxGalpoes {
		return nil, &Erro{Status: http.StatusConflict, Code: "PLANO_INSUFICIENTE",
			Message: fmt.Sprintf("O plano %s permite %s, mas você já tem %d. Escolha um plano maior ou remova galpões antes de trocar.",
				p.Nome, plural(*p.MaxGalpoes, "galpão", "galpões"), emUso),
			Details: map[string]interface{}{"galpoes_em_uso": emUso, "max_galpoes": *p.MaxGalpoes}}
	}
	return p, nil
}

func validarForma(f string) error {
	switch f {
	case FormaPix, FormaBoleto, FormaCartao:
		return nil
	}
	return negocio(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "Escolha PIX, boleto ou cartão.")
}

// salvarDocumento valida e grava o CPF/CNPJ do usuario quando informado.
func (s *Service) documentoUsuario(ctx context.Context, tx *gorm.DB, c *conta, doc string) error {
	doc = NormalizarDocumento(doc)
	if doc != "" {
		if !DocumentoValido(doc) {
			return negocio(http.StatusUnprocessableEntity, "CPF_CNPJ_INVALIDO", "CPF ou CNPJ inválido. Confira os números.")
		}
		if err := tx.WithContext(ctx).Exec(`UPDATE usuarios SET cpf_cnpj = ? WHERE id = ?`, doc, c.UsuarioID).Error; err != nil {
			return err
		}
		c.CpfCnpj = &doc
	}
	if s.gw != nil && s.gw.RequerDocumento() && (c.CpfCnpj == nil || *c.CpfCnpj == "") {
		return negocio(http.StatusUnprocessableEntity, "CPF_CNPJ_OBRIGATORIO", "Informe o CPF ou CNPJ de quem paga, exigido para boleto e nota fiscal.")
	}
	return nil
}

// Assinar tira o produtor do teste (ou da carencia) para a assinatura paga.
func (s *Service) Assinar(ctx context.Context, usuarioID, planoID uuid.UUID, forma, doc string) (*EstadoConta, error) {
	if err := validarForma(forma); err != nil {
		return nil, err
	}
	var faturaNova *Fatura
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := lockConta(tx, usuarioID); err != nil {
			return err
		}
		c, err := s.carregarConta(ctx, tx, usuarioID)
		if err != nil {
			return err
		}
		if err := s.somenteProdutor(c); err != nil {
			return err
		}
		if c.Patrocinio != nil {
			return negocio(http.StatusConflict, "JA_PATROCINADO",
				fmt.Sprintf("Seu plano é patrocinado por %s. Não é preciso assinar enquanto o patrocínio estiver ativo.", c.Patrocinio.PatrocinadorNome))
		}
		if err := s.garantirAssinaturaPropria(ctx, tx, c); err != nil {
			return err
		}
		a := c.Assinatura
		if a.Status == StatusAtiva {
			return negocio(http.StatusConflict, "JA_ASSINANTE", "Você já tem uma assinatura ativa. Use “Trocar plano” para mudar de faixa.")
		}
		p, err := s.planoQueComporta(ctx, planoID, c.GalpoesEmUso)
		if err != nil {
			return err
		}
		if err := s.documentoUsuario(ctx, tx, c, doc); err != nil {
			return err
		}
		hoje := s.Hoje()
		// Reativar uma cancelada ainda dentro do periodo pago: sem nova fatura.
		if a.Status == StatusCancelada && a.PeriodoFim != nil && hoje.Before(a.PeriodoFim.Time) {
			return tx.Model(a).Updates(map[string]interface{}{"status": StatusAtiva, "plano_id": p.ID,
				"forma_pagamento": forma, "cancelada_em": nil}).Error
		}
		inicio := hoje
		venc := hoje.AddDate(0, 0, c.Params.DiasVencimento)
		if a.Status == StatusTrial && a.TrialAte != nil && !hoje.After(a.TrialAte.Time) {
			// Os dias de teste que faltam sao preservados (D87).
			inicio = a.TrialAte.Time.AddDate(0, 0, 1)
			venc = inicio
		}
		fim := inicio.AddDate(0, 1, 0)
		if err := tx.Model(a).Updates(map[string]interface{}{"status": StatusAtiva, "plano_id": p.ID, "forma_pagamento": forma,
			"periodo_inicio": NovaData(inicio), "periodo_fim": NovaData(fim), "carencia_ate": nil, "cancelada_em": nil}).Error; err != nil {
			return err
		}
		a.Status, a.PlanoID, a.FormaPagamento = StatusAtiva, p.ID, forma
		faturaNova, err = s.criarFatura(ctx, tx, a, inicio, fim, venc, p.PrecoCentavos,
			Itens{{Descricao: "Plano " + p.Nome + " (" + p.FaixaTexto() + ")"}}, "Granjex: plano "+p.Nome)
		return err
	})
	if err != nil {
		return nil, err
	}
	s.cobrarNoGateway(ctx, faturaNova)
	return s.Estado(ctx, usuarioID)
}

// TrocarPlano muda a faixa (upgrade ou downgrade). Downgrade abaixo dos
// galpoes em uso e recusado. Com a fatura do periodo ainda em aberto e nao
// vencida, ela e refeita com o novo valor; ja paga, o novo preco vale no
// proximo ciclo (D87).
func (s *Service) TrocarPlano(ctx context.Context, usuarioID, planoID uuid.UUID) (*EstadoConta, error) {
	var refeita *Fatura
	var cancelar []string
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := lockConta(tx, usuarioID); err != nil {
			return err
		}
		c, err := s.carregarConta(ctx, tx, usuarioID)
		if err != nil {
			return err
		}
		if err := s.somenteProdutor(c); err != nil {
			return err
		}
		if c.Patrocinio != nil {
			return negocio(http.StatusConflict, "JA_PATROCINADO", "Seu plano é patrocinado; a faixa é definida pelo patrocinador.")
		}
		p, err := s.planoQueComporta(ctx, planoID, c.GalpoesEmUso)
		if err != nil {
			return err
		}
		if err := s.garantirAssinaturaPropria(ctx, tx, c); err != nil {
			return err
		}
		a := c.Assinatura
		if err := tx.Model(a).Update("plano_id", p.ID).Error; err != nil {
			return err
		}
		a.PlanoID = p.ID
		if a.Status != StatusAtiva {
			return nil
		}
		refeita, cancelar, err = s.reprecificarPeriodo(ctx, tx, a, p.PrecoCentavos,
			Itens{{Descricao: "Plano " + p.Nome + " (" + p.FaixaTexto() + ")"}}, "Granjex: plano "+p.Nome)
		return err
	})
	if err != nil {
		return nil, err
	}
	s.cancelarNoGateway(ctx, cancelar)
	s.cobrarNoGateway(ctx, refeita)
	return s.Estado(ctx, usuarioID)
}

// Cancelar encerra a renovacao. A escrita segue liberada ate o fim do
// periodo pago (ou do teste); faturas futuras em aberto sao canceladas.
func (s *Service) Cancelar(ctx context.Context, usuarioID uuid.UUID) (*EstadoConta, error) {
	var cancelar []string
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := lockConta(tx, usuarioID); err != nil {
			return err
		}
		c, err := s.carregarConta(ctx, tx, usuarioID)
		if err != nil {
			return err
		}
		if err := s.somenteProdutor(c); err != nil {
			return err
		}
		if err := s.garantirAssinaturaPropria(ctx, tx, c); err != nil {
			return err
		}
		a := c.Assinatura
		if a.Status == StatusCancelada || a.Status == StatusPatrocinada {
			return negocio(http.StatusConflict, "NAO_CANCELAVEL", "Não há assinatura própria ativa para cancelar.")
		}
		upd := map[string]interface{}{"status": StatusCancelada, "cancelada_em": s.now()}
		if a.Status == StatusTrial && a.TrialAte != nil {
			upd["periodo_fim"] = NovaData(a.TrialAte.Time.AddDate(0, 0, 1))
		}
		if err := tx.Model(a).Updates(upd).Error; err != nil {
			return err
		}
		cancelar, err = s.cancelarFuturas(ctx, tx, a.ID)
		return err
	})
	if err != nil {
		return nil, err
	}
	s.cancelarNoGateway(ctx, cancelar)
	return s.Estado(ctx, usuarioID)
}

// lockConta serializa operacoes de cobranca da mesma conta.
func lockConta(tx *gorm.DB, id uuid.UUID) error {
	return tx.Exec(`SELECT pg_advisory_xact_lock(hashtext('cobranca:' || ?))`, id.String()).Error
}

// ── Faturas ───────────────────────────────────────────────────────────────

func (s *Service) criarFatura(ctx context.Context, tx *gorm.DB, a *Assinatura, inicio, fim, venc time.Time, valor int64, itens Itens, desc string) (*Fatura, error) {
	gw := s.gwNome()
	f := &Fatura{AssinaturaID: a.ID, Competencia: NovaData(inicio), PeriodoInicio: NovaData(inicio), PeriodoFim: NovaData(fim),
		ValorCentavos: valor, Vencimento: NovaData(venc), Status: FaturaPendente, FormaPagamento: formaOuIndefinida(a.FormaPagamento),
		Descricao: desc, Itens: itens, Gateway: &gw, NFSeStatus: "nao_emitida"}
	if err := tx.WithContext(ctx).Create(f).Error; err != nil {
		return nil, err
	}
	return f, nil
}

func formaOuIndefinida(f string) string {
	if f == "" {
		return FormaIndefinida
	}
	return f
}

func (s *Service) gwNome() string {
	if s.gw == nil {
		return "nenhum"
	}
	return s.gw.Nome()
}

// cancelarFuturas cancela as faturas pendentes ainda nao vencidas e devolve
// os ids no gateway para cancelar depois do commit.
func (s *Service) cancelarFuturas(ctx context.Context, tx *gorm.DB, assinaturaID uuid.UUID) ([]string, error) {
	var ids []string
	if err := tx.WithContext(ctx).Raw(`UPDATE faturas SET status = 'cancelada' WHERE assinatura_id = ? AND status = 'pendente'
		AND vencimento >= ? RETURNING COALESCE(gateway_cobranca_id, '')`, assinaturaID, s.Hoje()).Scan(&ids).Error; err != nil {
		return nil, err
	}
	return ids, nil
}

// reprecificarPeriodo refaz a fatura do periodo atual se ela ainda esta em
// aberto e nao venceu; sem fatura do periodo, cria uma.
func (s *Service) reprecificarPeriodo(ctx context.Context, tx *gorm.DB, a *Assinatura, valor int64, itens Itens, desc string) (*Fatura, []string, error) {
	if a.PeriodoInicio == nil || a.PeriodoFim == nil {
		return nil, nil, nil
	}
	var atual Fatura
	err := tx.WithContext(ctx).Where("assinatura_id = ? AND competencia = ? AND status <> 'cancelada'", a.ID, a.PeriodoInicio).First(&atual).Error
	hoje := s.Hoje()
	par, _ := s.Parametros(ctx)
	venc := hoje.AddDate(0, 0, par.DiasVencimento)
	if a.PeriodoInicio.After(hoje) {
		venc = a.PeriodoInicio.Time
	}
	switch {
	case errors.Is(err, gorm.ErrRecordNotFound):
		f, err := s.criarFatura(ctx, tx, a, a.PeriodoInicio.Time, a.PeriodoFim.Time, venc, valor, itens, desc)
		return f, nil, err
	case err != nil:
		return nil, nil, err
	}
	if atual.Status != FaturaPendente || atual.Vencimento.Before(hoje) {
		return nil, nil, nil // paga ou vencida: o novo valor vale no proximo ciclo
	}
	if atual.ValorCentavos == valor {
		// Mesmo valor: so atualiza os itens (patrocinados mudaram).
		return nil, nil, tx.Model(&atual).Updates(map[string]interface{}{"itens": itens, "descricao": desc}).Error
	}
	if err := tx.Model(&atual).Update("status", FaturaCancelada).Error; err != nil {
		return nil, nil, err
	}
	var cancelar []string
	if atual.GatewayCobrancaID != nil {
		cancelar = append(cancelar, *atual.GatewayCobrancaID)
	}
	if atual.Vencimento.After(venc) {
		venc = atual.Vencimento.Time
	}
	f, err := s.criarFatura(ctx, tx, a, a.PeriodoInicio.Time, a.PeriodoFim.Time, venc, valor, itens, desc)
	return f, cancelar, err
}

// cobrarNoGateway cria cliente e cobranca no gateway para a fatura. Falha do
// gateway nao desfaz a fatura: a segunda via e o job de ciclo tentam de novo.
func (s *Service) cobrarNoGateway(ctx context.Context, f *Fatura) {
	if f == nil || s.gw == nil {
		return
	}
	if err := s.garantirCobranca(ctx, f); err != nil {
		s.log.Warn("cobranca nao criada no gateway; sera tentada de novo", slog.String("fatura", f.ID.String()), slog.Any("error", err))
	}
}

func (s *Service) cancelarNoGateway(ctx context.Context, ids []string) {
	if s.gw == nil {
		return
	}
	for _, id := range ids {
		if id == "" {
			continue
		}
		if err := s.gw.CancelarCobranca(ctx, id); err != nil {
			s.log.Warn("falha ao cancelar cobranca no gateway", slog.String("cobranca", id), slog.Any("error", err))
		}
	}
}

func (s *Service) garantirCobranca(ctx context.Context, f *Fatura) error {
	if f.GatewayCobrancaID != nil && *f.GatewayCobrancaID != "" {
		return nil
	}
	var a Assinatura
	if err := s.db.WithContext(ctx).First(&a, "id = ?", f.AssinaturaID).Error; err != nil {
		return err
	}
	cli, err := s.garantirCliente(ctx, &a)
	if err != nil {
		return err
	}
	cg, err := s.gw.CriarCobranca(ctx, NovaCobranca{ClienteID: cli, ValorCentavos: f.ValorCentavos, Vencimento: f.Vencimento.Time,
		Forma: f.FormaPagamento, Descricao: f.Descricao, Referencia: f.ID.String()})
	if err != nil {
		return err
	}
	return s.aplicarCobranca(ctx, f, cg)
}

func (s *Service) aplicarCobranca(ctx context.Context, f *Fatura, cg *CobrancaGateway) error {
	gw := s.gw.Nome()
	upd := map[string]interface{}{"gateway": gw, "gateway_cobranca_id": cg.ID,
		"link_pagamento": vazioNil(cg.LinkPagamento), "boleto_url": vazioNil(cg.BoletoURL), "linha_digitavel": vazioNil(cg.LinhaDigitavel),
		"pix_copia_cola": vazioNil(cg.PixCopiaCola), "pix_qrcode_base64": vazioNil(cg.PixQRCodeBase64)}
	if err := s.db.WithContext(ctx).Model(&Fatura{}).Where("id = ?", f.ID).Updates(upd).Error; err != nil {
		return err
	}
	f.Gateway, f.GatewayCobrancaID = &gw, &cg.ID
	f.LinkPagamento, f.BoletoURL, f.LinhaDigitavel = vazioNil(cg.LinkPagamento), vazioNil(cg.BoletoURL), vazioNil(cg.LinhaDigitavel)
	f.PixCopiaCola, f.PixQRCodeBase64 = vazioNil(cg.PixCopiaCola), vazioNil(cg.PixQRCodeBase64)
	return nil
}

func vazioNil(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

type dadosPagador struct {
	Nome, Email, Telefone string
	CpfCnpj               *string
}

func (s *Service) dadosPagador(ctx context.Context, a *Assinatura) (dadosPagador, error) {
	var d dadosPagador
	var err error
	if a.OrganizacaoID != nil {
		err = s.db.WithContext(ctx).Raw(`SELECT nome, COALESCE(email_cobranca,'') AS email, '' AS telefone, cpf_cnpj
			FROM organizacoes WHERE id = ?`, *a.OrganizacaoID).Scan(&d).Error
	} else if a.UsuarioID != nil {
		err = s.db.WithContext(ctx).Raw(`SELECT COALESCE(nome,'') AS nome, COALESCE(email,'') AS email, COALESCE(telefone,'') AS telefone, cpf_cnpj
			FROM usuarios WHERE id = ?`, *a.UsuarioID).Scan(&d).Error
	}
	return d, err
}

func (s *Service) garantirCliente(ctx context.Context, a *Assinatura) (string, error) {
	if a.GatewayClienteID != nil && *a.GatewayClienteID != "" && a.Gateway != nil && *a.Gateway == s.gw.Nome() {
		return *a.GatewayClienteID, nil
	}
	d, err := s.dadosPagador(ctx, a)
	if err != nil {
		return "", err
	}
	doc := ""
	if d.CpfCnpj != nil {
		doc = *d.CpfCnpj
	}
	if s.gw.RequerDocumento() && doc == "" {
		return "", fmt.Errorf("pagador sem CPF/CNPJ para o gateway %s", s.gw.Nome())
	}
	id, err := s.gw.CriarCliente(ctx, Cliente{Nome: d.Nome, Email: d.Email, Telefone: d.Telefone, CpfCnpj: doc, Referencia: a.ID.String()})
	if err != nil {
		return "", err
	}
	gw := s.gw.Nome()
	if err := s.db.WithContext(ctx).Model(&Assinatura{}).Where("id = ?", a.ID).
		Updates(map[string]interface{}{"gateway": gw, "gateway_cliente_id": id}).Error; err != nil {
		return "", err
	}
	a.Gateway, a.GatewayClienteID = &gw, &id
	return id, nil
}

// FaturasDoPagador lista as faturas da assinatura do pagador (mais novas primeiro).
func (s *Service) FaturasDoPagador(ctx context.Context, p Pagador) ([]Fatura, error) {
	var fs []Fatura
	q := s.db.WithContext(ctx).Model(&Fatura{}).Joins("JOIN assinaturas a ON a.id = faturas.assinatura_id")
	if p.OrganizacaoID != nil {
		q = q.Where("a.organizacao_id = ?", *p.OrganizacaoID)
	} else {
		q = q.Where("a.usuario_id = ?", *p.UsuarioID)
	}
	// Canceladas (refeitas no upgrade/patrocinio) nao aparecem para o pagador.
	if err := q.Where("faturas.status <> ?", FaturaCancelada).Order("faturas.competencia DESC, faturas.created_at DESC").Find(&fs).Error; err != nil {
		return nil, err
	}
	nome := s.nomePagador(ctx, p)
	for i := range fs {
		s.decorar(&fs[i], nome)
	}
	return fs, nil
}

func (s *Service) nomePagador(ctx context.Context, p Pagador) string {
	var nome string
	if p.OrganizacaoID != nil {
		s.db.WithContext(ctx).Raw(`SELECT nome FROM organizacoes WHERE id = ?`, *p.OrganizacaoID).Scan(&nome)
	} else if p.UsuarioID != nil {
		s.db.WithContext(ctx).Raw(`SELECT COALESCE(nome,'') FROM usuarios WHERE id = ?`, *p.UsuarioID).Scan(&nome)
	}
	return nome
}

// FaturaAutorizada carrega a fatura se o usuario for o pagador, gestor da
// organizacao pagadora ou admin da plataforma. Senao, 404 (nao revela).
func (s *Service) FaturaAutorizada(ctx context.Context, faturaID, userID uuid.UUID, tipo string) (*Fatura, error) {
	var row struct {
		UsuarioID     *uuid.UUID
		OrganizacaoID *uuid.UUID
	}
	res := s.db.WithContext(ctx).Raw(`SELECT a.usuario_id, a.organizacao_id FROM faturas f JOIN assinaturas a ON a.id = f.assinatura_id
		WHERE f.id = ?`, faturaID).Scan(&row)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, ErrNaoEncontrado
	}
	var p Pagador
	switch {
	case tipo == model.TipoAdmin:
	case row.UsuarioID != nil && *row.UsuarioID == userID:
	case row.OrganizacaoID != nil:
		var n int64
		s.db.WithContext(ctx).Raw(`SELECT count(*) FROM organizacao_membros WHERE organizacao_id = ? AND usuario_id = ? AND papel = 'gestor'`,
			*row.OrganizacaoID, userID).Scan(&n)
		if n == 0 {
			return nil, ErrNaoEncontrado
		}
	default:
		return nil, ErrNaoEncontrado
	}
	if row.OrganizacaoID != nil {
		p = PagadorOrg(*row.OrganizacaoID)
	} else {
		p = Pagador{UsuarioID: row.UsuarioID}
	}
	var f Fatura
	if err := s.db.WithContext(ctx).First(&f, "id = ?", faturaID).Error; err != nil {
		return nil, err
	}
	s.decorar(&f, s.nomePagador(ctx, p))
	return &f, nil
}

// SegundaVia atualiza os dados de pagamento (PIX, boleto, link) da fatura
// pendente; sem cobranca no gateway (falha anterior), cria agora. O
// vencimento original nao muda: a segunda via nao adia a carencia.
func (s *Service) SegundaVia(ctx context.Context, f *Fatura) (*Fatura, error) {
	if f.Status != FaturaPendente {
		return nil, negocio(http.StatusConflict, "FATURA_NAO_PENDENTE", "Só faturas em aberto têm segunda via.")
	}
	if s.gw == nil {
		return f, nil
	}
	if f.GatewayCobrancaID == nil || *f.GatewayCobrancaID == "" || (f.Gateway != nil && *f.Gateway != s.gw.Nome()) {
		f.GatewayCobrancaID = nil
		if err := s.garantirCobranca(ctx, f); err != nil {
			s.log.Warn("segunda via: gateway indisponivel", slog.Any("error", err))
			return nil, negocio(http.StatusServiceUnavailable, "GATEWAY_INDISPONIVEL", "Não foi possível gerar a cobrança agora. Tente de novo em alguns minutos.")
		}
		return f, nil
	}
	cg, err := s.gw.ConsultarCobranca(ctx, *f.GatewayCobrancaID)
	if err != nil {
		s.log.Warn("segunda via: consulta falhou", slog.Any("error", err))
		return nil, negocio(http.StatusServiceUnavailable, "GATEWAY_INDISPONIVEL", "Não foi possível consultar a cobrança agora. Tente de novo em alguns minutos.")
	}
	if err := s.aplicarCobranca(ctx, f, cg); err != nil {
		return nil, err
	}
	return f, nil
}

func isUnique(err error) bool {
	return err != nil && (errors.Is(err, gorm.ErrDuplicatedKey) || strings.Contains(err.Error(), "23505") || strings.Contains(err.Error(), "duplicate key"))
}
