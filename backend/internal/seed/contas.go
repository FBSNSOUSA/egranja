package seed

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/cobranca"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Contas do pacote de contas, cooperados e cobranca (D80..D89, D97..D100). Dominio
// @granjex.dev para as contas novas. So desenvolvimento.
var (
	Tecnica      = Conta{"tecnica com 2 cooperados (1 ativo, 1 convite pendente)", "Tânia Técnica", "tania.tecnica@granjex.dev", "Tecnica@Dev2026", model.TipoTecnico}
	Cooperado    = Conta{"cooperado ativo da Tânia, patrocinado pela Cooperativa Vale Verde", "Rui Cooperado", "rui.cooperado@granjex.dev", "Cooperado@Dev2026", model.TipoProdutor}
	Convidada    = Conta{"cooperada convidada (ainda sem senha; aceite pelo link do convite)", "Lia Convidada", "lia.convidada@granjex.dev", "", model.TipoProdutor}
	Gestora      = Conta{"gestora da Cooperativa Vale Verde", "Olga Gestora", "olga.gestora@granjex.dev", "Gestora@Dev2026", model.TipoTecnico}
	Inadimplente = Conta{"produtor com fatura vencida além da carência (escrita bloqueada)", "Beto Inadimplente", "beto.inadimplente@granjex.dev", "Produtor3@Dev2026", model.TipoProdutor}
)

// ConviteLiaToken e o token fixo do convite da Lia (dev): /#/convite/<token>.
const ConviteLiaToken = "dev-convite-lia-granjex-0001"

// OrgNome e a organizacao de exemplo.
const OrgNome = "Cooperativa Vale Verde"

// TodasContasCobranca lista as contas novas na ordem do documento.
func TodasContasCobranca() []Conta {
	return []Conta{Tecnica, Cooperado, Convidada, Gestora, Inadimplente}
}

// ResultadoContas expoe os IDs criados (testes).
type ResultadoContas struct {
	Usuarios      map[string]uuid.UUID
	Organizacao   uuid.UUID
	GranjaRui     uuid.UUID
	GranjaLia     uuid.UUID
	GranjaBeto    uuid.UUID
	FaturaBeto    uuid.UUID
	FaturaJoao    uuid.UUID
	AssinaturaOrg uuid.UUID
}

// ErrContasJaAplicadas: a tecnica de exemplo ja existe.
var ErrContasJaAplicadas = errors.New("seed de contas e cobranca ja aplicado")

// RunContas cria planos de exemplo nas contas do seed principal e as contas do
// pacote de cobranca. Idempotente pela conta da tecnica; roda mesmo num banco
// com o seed principal ja aplicado (cmd/seed chama sempre).
func RunContas(ctx context.Context, db *gorm.DB, opt Options) (*ResultadoContas, error) {
	if opt.BcryptCost == 0 {
		opt.BcryptCost = 10
	}
	if opt.Hoje.IsZero() {
		opt.Hoje = time.Now().In(model.LocationOrDefault(""))
	}
	hoje := time.Date(opt.Hoje.Year(), opt.Hoje.Month(), opt.Hoje.Day(), 0, 0, 0, 0, time.UTC)
	var n int64
	if err := db.WithContext(ctx).Model(&model.Usuario{}).Where("lower(login) = ?", Tecnica.Email).Count(&n).Error; err != nil {
		return nil, err
	}
	if n > 0 {
		return nil, ErrContasJaAplicadas
	}
	res := &ResultadoContas{Usuarios: map[string]uuid.UUID{}}
	err := db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		return (&seedContas{tx: tx, res: res, hoje: hoje, cost: opt.BcryptCost}).run()
	})
	if err != nil {
		return nil, err
	}
	return res, nil
}

type seedContas struct {
	tx   *gorm.DB
	res  *ResultadoContas
	hoje time.Time
	cost int
}

func (s *seedContas) plano(codigo string) (cobranca.Plano, error) {
	var p cobranca.Plano
	err := s.tx.First(&p, "codigo = ?", codigo).Error
	return p, err
}

func (s *seedContas) usuario(c Conta, situacao string, tel string, criadoPor *uuid.UUID, doc string) (uuid.UUID, error) {
	u := model.Usuario{Login: c.Email, Email: c.Email, Nome: c.Nome, Tipo: c.Tipo, Ativo: true, Situacao: situacao, Telefone: tel, CriadoPor: criadoPor}
	if doc != "" {
		u.CpfCnpj = &doc
	}
	senha := c.Senha
	if senha == "" {
		senha = uuid.NewString() // convidada: senha aleatoria descartada
	} else {
		agora, v := time.Now().UTC(), privacidade.VersaoAviso
		u.TermosVersao, u.TermosAceitosEm = &v, &agora
	}
	if err := u.SetPassword(senha, s.cost); err != nil {
		return uuid.Nil, err
	}
	if err := s.tx.Create(&u).Error; err != nil {
		return uuid.Nil, fmt.Errorf("usuario %s: %w", c.Email, err)
	}
	if c.Senha != "" {
		for _, d := range [][2]string{{"aviso_privacidade", privacidade.VersaoAviso}, {"termo_uso", privacidade.VersaoTermoUso}} {
			if err := s.tx.Exec(`INSERT INTO aceites_termos (usuario_id, documento, versao, ip, user_agent) VALUES (?, ?, ?, '127.0.0.1', 'seed-dev')`,
				u.ID, d[0], d[1]).Error; err != nil {
				return uuid.Nil, err
			}
		}
	}
	s.res.Usuarios[c.Email] = u.ID
	return u.ID, nil
}

func (s *seedContas) granja(dono uuid.UUID, nome, cidade string, lat, lon float64, galpoes ...string) (uuid.UUID, error) {
	g := model.Granja{UsuarioID: dono, Nome: nome, Cidade: cidade, Estado: "SC", Latitude: &lat, Longitude: &lon}
	if err := s.tx.Create(&g).Error; err != nil {
		return uuid.Nil, err
	}
	for i, n := range galpoes {
		capac := 18000 + 2000*i
		gid := g.ID
		if err := s.tx.Create(&model.Galpao{UsuarioID: dono, GranjaID: &gid, Nome: n, Capacidade: &capac}).Error; err != nil {
			return uuid.Nil, err
		}
	}
	return g.ID, nil
}

func (s *seedContas) assinatura(a *cobranca.Assinatura) error { return s.tx.Create(a).Error }

func (s *seedContas) fatura(a *cobranca.Assinatura, inicio time.Time, venc time.Time, valor int64, status string, desc string, itens cobranca.Itens) (uuid.UUID, error) {
	gw, cob := "fake", "pay_fake_seed_"+uuid.NewString()[:8]
	pix := "00020101021226900014br.gov.bcb.pix2568pix.granjex.dev/fake/" + cob + "5802BR5915GRANJEX SANDBOX6009SAO PAULO6304FAKE"
	lin := fmt.Sprintf("00090.00000 00000.000000 00000.000000 0 %04d%010d", 9000+int(venc.Sub(s.hoje).Hours()/24), valor)
	f := &cobranca.Fatura{AssinaturaID: a.ID, Competencia: cobranca.NovaData(inicio), PeriodoInicio: cobranca.NovaData(inicio),
		PeriodoFim: cobranca.NovaData(inicio.AddDate(0, 1, 0)), ValorCentavos: valor, Vencimento: cobranca.NovaData(venc), Status: status,
		FormaPagamento: a.FormaPagamento, Descricao: desc, Itens: itens, Gateway: &gw, GatewayCobrancaID: &cob, NFSeStatus: "nao_emitida"}
	if status == cobranca.FaturaPendente {
		f.PixCopiaCola, f.LinhaDigitavel = &pix, &lin
	} else if status == cobranca.FaturaPaga {
		pago := venc.Add(-24 * time.Hour)
		f.PagaEm, f.NFSeStatus = &pago, "emitida"
	}
	if err := s.tx.Create(f).Error; err != nil {
		return uuid.Nil, err
	}
	return f.ID, nil
}

func (s *seedContas) run() error {
	ate2, err := s.plano("ate-2")
	if err != nil {
		return fmt.Errorf("planos padrao ausentes (migration 001000): %w", err)
	}
	ate5, err := s.plano("ate-5")
	if err != nil {
		return err
	}
	d := cobranca.PData
	hoje := s.hoje

	// ── Contas do seed principal (se existirem): Joao ativo e Maria em teste.
	var joao, maria uuid.UUID
	_ = s.tx.Raw(`SELECT id FROM usuarios WHERE lower(login) = ?`, Produtor1.Email).Row().Scan(&joao) // ausente: seed principal nao aplicado
	_ = s.tx.Raw(`SELECT id FROM usuarios WHERE lower(login) = ?`, Produtor2.Email).Row().Scan(&maria)
	if joao != uuid.Nil {
		inicio := hoje.AddDate(0, 0, -10)
		a := &cobranca.Assinatura{PagadorTipo: "produtor", UsuarioID: &joao, PlanoID: ate5.ID, Status: cobranca.StatusAtiva,
			FormaPagamento: cobranca.FormaPix, PeriodoInicio: d(inicio), PeriodoFim: d(inicio.AddDate(0, 1, 0))}
		if err := s.assinatura(a); err != nil {
			return err
		}
		itens := cobranca.Itens{{Descricao: "Plano " + ate5.Nome + " (" + ate5.FaixaTexto() + ")"}}
		if _, err := s.fatura(a, inicio.AddDate(0, -1, 0), inicio.AddDate(0, -1, 3), ate5.PrecoCentavos, cobranca.FaturaPaga, "Granjex: plano "+ate5.Nome, itens); err != nil {
			return err
		}
		if s.res.FaturaJoao, err = s.fatura(a, inicio, inicio.AddDate(0, 0, 3), ate5.PrecoCentavos, cobranca.FaturaPaga, "Granjex: plano "+ate5.Nome, itens); err != nil {
			return err
		}
	}
	if maria != uuid.Nil {
		a := &cobranca.Assinatura{PagadorTipo: "produtor", UsuarioID: &maria, PlanoID: ate2.ID, Status: cobranca.StatusTrial,
			FormaPagamento: cobranca.FormaIndefinida, TrialAte: d(hoje.AddDate(0, 0, 9))}
		if err := s.assinatura(a); err != nil {
			return err
		}
	}

	// ── Tecnica e cooperados ──────────────────────────────────────────────
	tania, err := s.usuario(Tecnica, model.SituacaoAtivo, "(49) 99910-0001", nil, "")
	if err != nil {
		return err
	}
	rui, err := s.usuario(Cooperado, model.SituacaoAtivo, "(49) 99910-0002", &tania, "")
	if err != nil {
		return err
	}
	lia, err := s.usuario(Convidada, model.SituacaoConvidado, "(49) 99910-0003", &tania, "")
	if err != nil {
		return err
	}
	if s.res.GranjaRui, err = s.granja(rui, "Granja Recanto do Sol", "Seara", -27.1490, -52.3105, "Galpão 1", "Galpão 2", "Galpão 3"); err != nil {
		return err
	}
	if s.res.GranjaLia, err = s.granja(lia, "Sítio Água Boa", "Xavantina", -27.0680, -52.3430, "Galpão Norte", "Galpão Sul"); err != nil {
		return err
	}
	for _, p := range []uuid.UUID{rui, lia} {
		if err := s.tx.Create(&model.TecnicoProdutor{TecnicoID: tania, ProdutorID: p, Acesso: "gestao", Origem: "cooperado"}).Error; err != nil {
			return err
		}
		if err := s.tx.Exec(`INSERT INTO aceites_termos (usuario_id, documento, versao, referente_a, ip, user_agent)
			VALUES (?, 'declaracao_autorizacao', '2026-12-06', ?, '127.0.0.1', 'seed-dev')`, tania, p).Error; err != nil {
			return err
		}
	}
	if err := s.tx.Exec(`INSERT INTO convites (token_hash, produtor_id, tecnico_id, expira_em, enviado_em) VALUES (?, ?, ?, ?, ?)`,
		auth.HashToken(ConviteLiaToken), lia, tania, time.Now().Add(14*24*time.Hour), time.Now().Add(-2*time.Hour)).Error; err != nil {
		return err
	}
	if err := s.assinatura(&cobranca.Assinatura{PagadorTipo: "produtor", UsuarioID: &lia, PlanoID: ate5.ID, Status: cobranca.StatusTrial,
		FormaPagamento: cobranca.FormaIndefinida, TrialAte: d(hoje.AddDate(0, 0, 14))}); err != nil {
		return err
	}

	// ── Organizacao patrocinando o Rui ────────────────────────────────────
	olga, err := s.usuario(Gestora, model.SituacaoAtivo, "(49) 99910-0004", nil, "")
	if err != nil {
		return err
	}
	if err := s.tx.Raw(`INSERT INTO organizacoes (nome, tipo, cpf_cnpj, email_cobranca) VALUES (?, 'cooperativa', '11222333000181', 'financeiro@valeverde.granjex.dev') RETURNING id`,
		OrgNome).Row().Scan(&s.res.Organizacao); err != nil {
		return err
	}
	for _, m := range []struct {
		id    uuid.UUID
		papel string
	}{{olga, "gestor"}, {tania, "tecnico"}, {rui, "produtor"}, {lia, "produtor"}} {
		if err := s.tx.Exec(`INSERT INTO organizacao_membros (organizacao_id, usuario_id, papel) VALUES (?, ?, ?)`, s.res.Organizacao, m.id, m.papel).Error; err != nil {
			return err
		}
	}
	org := s.res.Organizacao
	inicio := hoje.AddDate(0, 0, -5)
	ao := &cobranca.Assinatura{PagadorTipo: "organizacao", OrganizacaoID: &org, PlanoID: ate5.ID, Status: cobranca.StatusAtiva,
		FormaPagamento: cobranca.FormaBoleto, PeriodoInicio: d(inicio), PeriodoFim: d(inicio.AddDate(0, 1, 0))}
	if err := s.assinatura(ao); err != nil {
		return err
	}
	s.res.AssinaturaOrg = ao.ID
	if err := s.tx.Exec(`INSERT INTO patrocinios (assinatura_id, produtor_id, inicio, criado_por) VALUES (?, ?, ?, ?)`,
		ao.ID, rui, inicio, olga).Error; err != nil {
		return err
	}
	if err := s.assinatura(&cobranca.Assinatura{PagadorTipo: "produtor", UsuarioID: &rui, PlanoID: ate5.ID, Status: cobranca.StatusPatrocinada,
		FormaPagamento: cobranca.FormaIndefinida}); err != nil {
		return err
	}
	tres := 3
	itens := cobranca.Itens{{Descricao: "Plano " + ate5.Nome + " pelo total de 3 galpões patrocinados", ValorCentavos: &ate5.PrecoCentavos},
		{Descricao: "Cooperado patrocinado", ProdutorNome: Cooperado.Nome, Galpoes: &tres}}
	if _, err := s.fatura(ao, inicio, hoje.AddDate(0, 0, 5), ate5.PrecoCentavos, cobranca.FaturaPendente, "Granjex: patrocínio "+ate5.Nome, itens); err != nil {
		return err
	}

	// ── Produtor inadimplente (fatura vencida ha 20 dias) ──────────────────
	beto, err := s.usuario(Inadimplente, model.SituacaoAtivo, "(49) 99910-0005", nil, "52998224725")
	if err != nil {
		return err
	}
	if s.res.GranjaBeto, err = s.granja(beto, "Granja Morro Alto", "Videira", -27.0086, -51.1517, "Galpão Único"); err != nil {
		return err
	}
	ib := hoje.AddDate(0, 0, -23)
	ab := &cobranca.Assinatura{PagadorTipo: "produtor", UsuarioID: &beto, PlanoID: ate2.ID, Status: cobranca.StatusAtiva,
		FormaPagamento: cobranca.FormaBoleto, PeriodoInicio: d(ib), PeriodoFim: d(ib.AddDate(0, 1, 0))}
	if err := s.assinatura(ab); err != nil {
		return err
	}
	s.res.FaturaBeto, err = s.fatura(ab, ib, ib.AddDate(0, 0, 3), ate2.PrecoCentavos, cobranca.FaturaPendente, "Granjex: plano "+ate2.Nome,
		cobranca.Itens{{Descricao: "Plano " + ate2.Nome + " (" + ate2.FaixaTexto() + ")"}})
	return err
}
