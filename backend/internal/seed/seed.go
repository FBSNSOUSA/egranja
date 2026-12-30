// Package seed cria as contas de teste e dados de exemplo do ambiente de
// desenvolvimento (D14). As credenciais estao em
// docs/refatoracao/CREDENCIAIS_TESTE.md e sao exclusivamente de desenvolvimento.
//
// Nunca roda fora de APP_ENV=development (cmd/seed recusa) e nao faz parte
// das migrations.
package seed

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math"
	"math/rand"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/operacional"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/google/uuid"
	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"
)

// Conta descreve uma conta de teste.
type Conta struct {
	Papel string
	Nome  string
	Email string
	Senha string
	Tipo  string
}

// Contas de desenvolvimento. NAO usar em nenhum outro ambiente.
var (
	Admin         = Conta{"admin", "Administradora Granjex", "admin@granjex.dev", "Admin@Dev2026", model.TipoAdmin}
	Produtor1     = Conta{"produtor (A)", "João Produtor", "joao.produtor@granjex.dev", "Produtor1@Dev2026", model.TipoProdutor}
	Produtor2     = Conta{"produtor (B)", "Maria Produtora", "maria.produtora@granjex.dev", "Produtor2@Dev2026", model.TipoProdutor}
	Tecnico       = Conta{"técnico vinculado ao produtor A", "Carlos Técnico", "carlos.tecnico@granjex.dev", "Tecnico@Dev2026", model.TipoTecnico}
	Visualizadora = Conta{"colaboradora visualizadora da granja do produtor A", "Ana Visualizadora", "ana.visualizadora@granjex.dev", "Visual@Dev2026", model.TipoProdutor}
	Operador      = Conta{"operador da Granja Boa Vista (terminal com PIN)", "Pedro Operador", "pedro.operador@granjex.dev", "Operador@Dev2026", model.TipoProdutor}
	Veterinaria   = Conta{"técnica vinculada ao produtor A, com habilitação de veterinário", "Dra. Vera Veterinária", "vera.veterinaria@granjex.dev", "Vet@Dev2026", model.TipoTecnico}
)

// Terminal de desenvolvimento (tablet do Aviario 1). So para dev/E2E.
const (
	TerminalNome  = "Tablet Aviário 1"
	TerminalChave = "dev-terminal-key-aviario1-0001"
	OperadorPIN   = "2468"
)

// Todas lista as contas na ordem do documento de credenciais.
func Todas() []Conta {
	return []Conta{Admin, Produtor1, Produtor2, Tecnico, Visualizadora, Operador, Veterinaria}
}

// ErrJaAplicado indica que o seed ja existe no banco.
var ErrJaAplicado = errors.New("seed de desenvolvimento já aplicado")

// Resultado expoe os IDs criados (usado pelos testes de integracao).
type Resultado struct {
	Usuarios      map[string]uuid.UUID // por e-mail
	GranjaA       uuid.UUID
	GranjaB       uuid.UUID
	GalpaoA1      uuid.UUID
	GalpaoA2      uuid.UUID
	GalpaoB1      uuid.UUID
	LoteAtivoA    uuid.UUID
	LoteFinalA    uuid.UUID
	LoteAtivoB    uuid.UUID
	PesagemA      uuid.UUID // uma pesagem do lote ativo de A
	PesagemB      uuid.UUID // uma pesagem do lote ativo de B
	MensagemA     uuid.UUID // mensagem do tecnico no lote de A
	VisitanteA    uuid.UUID
	VisitanteB    uuid.UUID
	CustoA        uuid.UUID
	CustoB        uuid.UUID
	RecipientA    uuid.UUID
	RecipientB    uuid.UUID
	DiasLoteAtivo int
}

// Options ajusta o seed.
type Options struct {
	// BcryptCost (padrao 10; os testes usam 4 para ficar rapido).
	BcryptCost int
	// Hoje permite fixar a data de referencia (padrao: data atual UTC).
	Hoje time.Time
}

// Run cria tudo numa transacao. Se a conta admin ja existir, devolve ErrJaAplicado.
func Run(ctx context.Context, db *gorm.DB, opt Options) (*Resultado, error) {
	if opt.BcryptCost == 0 {
		opt.BcryptCost = 10
	}
	if opt.Hoje.IsZero() {
		// Dia civil no fuso padrao das granjas (D27): em UTC, depois das 21h de
		// Brasilia o seed gravava registros com a data de amanha.
		opt.Hoje = time.Now().In(model.LocationOrDefault(""))
	}
	hoje := time.Date(opt.Hoje.Year(), opt.Hoje.Month(), opt.Hoje.Day(), 0, 0, 0, 0, time.UTC)

	var n int64
	if err := db.WithContext(ctx).Model(&model.Usuario{}).Where("lower(login) = ?", Admin.Email).Count(&n).Error; err != nil {
		return nil, err
	}
	if n > 0 {
		return nil, ErrJaAplicado
	}

	res := &Resultado{Usuarios: map[string]uuid.UUID{}}
	err := db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		s := &seeder{tx: tx, res: res, rnd: rand.New(rand.NewSource(20261203)), hoje: hoje}
		return s.run(opt.BcryptCost)
	})
	if err != nil {
		return nil, err
	}
	return res, nil
}

type seeder struct {
	tx   *gorm.DB
	res  *Resultado
	rnd  *rand.Rand
	hoje time.Time
}

func (s *seeder) create(v interface{}) error { return s.tx.Create(v).Error }

func (s *seeder) run(cost int) error {
	// ── Usuarios ────────────────────────────────────────────────────────
	tel := map[string]string{
		Produtor1.Email: "(49) 99900-0001", Produtor2.Email: "(49) 99900-0002",
		Tecnico.Email: "(49) 99900-0003", Visualizadora.Email: "(49) 99900-0004",
		Operador.Email: "(49) 99900-0005", Veterinaria.Email: "(49) 99900-0006",
	}
	for _, c := range Todas() {
		aceite, versao := time.Now().UTC(), privacidade.VersaoAviso
		u := model.Usuario{Login: c.Email, Email: c.Email, Nome: c.Nome, Tipo: c.Tipo, Ativo: true, Telefone: tel[c.Email], TermosVersao: &versao, TermosAceitosEm: &aceite}
		if err := u.SetPassword(c.Senha, cost); err != nil {
			return err
		}
		if err := s.create(&u); err != nil {
			return fmt.Errorf("usuario %s: %w", c.Email, err)
		}
		s.res.Usuarios[c.Email] = u.ID
	}
	pA, pB := s.res.Usuarios[Produtor1.Email], s.res.Usuarios[Produtor2.Email]
	tec, vis := s.res.Usuarios[Tecnico.Email], s.res.Usuarios[Visualizadora.Email]

	if err := s.create(&model.TecnicoProdutor{TecnicoID: tec, ProdutorID: pA}); err != nil {
		return err
	}
	vet, op := s.res.Usuarios[Veterinaria.Email], s.res.Usuarios[Operador.Email]
	if err := s.create(&model.TecnicoProdutor{TecnicoID: vet, ProdutorID: pA}); err != nil {
		return err
	}
	if err := s.tx.Exec(`UPDATE usuarios SET habilitacao = 'veterinario' WHERE id = ?`, vet).Error; err != nil {
		return fmt.Errorf("habilitacao: %w", err)
	}

	// ── Granjas e galpoes (com GPS) ─────────────────────────────────────
	f := func(v float64) *float64 { return &v }
	i := func(v int) *int { return &v }
	str := func(v string) *string { return &v }

	gA := model.Granja{UsuarioID: pA, Nome: "Granja Boa Vista", Endereco: "Linha São Roque, km 12", Cidade: "Chapecó", Estado: "SC", Latitude: f(-27.0412), Longitude: f(-52.7318)}
	gB := model.Granja{UsuarioID: pB, Nome: "Granja Santa Rita", Endereco: "Estrada Geral Tamanduá, s/n", Cidade: "Concórdia", Estado: "SC", Latitude: f(-27.1874), Longitude: f(-52.0936)}
	for _, g := range []*model.Granja{&gA, &gB} {
		if err := s.create(g); err != nil {
			return err
		}
	}
	s.res.GranjaA, s.res.GranjaB = gA.ID, gB.ID

	if err := s.create(&model.GranjaColaborador{GranjaID: gA.ID, UsuarioID: vis, Permissao: "visualizador", ConvidadoPor: pA}); err != nil {
		return err
	}

	galpao := func(dono uuid.UUID, granja uuid.UUID, nome string, lat, lon float64, cap int, vent string) (*model.Galpao, error) {
		g := &model.Galpao{
			UsuarioID: dono, GranjaID: &granja, Nome: nome, Capacidade: i(cap),
			Latitude: f(lat), Longitude: f(lon), OrientacaoGraus: i(90),
			ComprimentoM: f(150), LarguraM: f(16), TipoVentilacao: str(vent), LadoCortinas: str("ambos"),
		}
		return g, s.create(g)
	}
	a1, err := galpao(pA, gA.ID, "Aviário 1", -27.04097, -52.73142, 28000, "tunel")
	if err != nil {
		return err
	}
	a2, err := galpao(pA, gA.ID, "Aviário 2", -27.04158, -52.73221, 28000, "dark_house")
	if err != nil {
		return err
	}
	b1, err := galpao(pB, gB.ID, "Aviário Principal", -27.18722, -52.09331, 22000, "convencional")
	if err != nil {
		return err
	}
	s.res.GalpaoA1, s.res.GalpaoA2, s.res.GalpaoB1 = a1.ID, a2.ID, b1.ID

	if err := s.create(&model.GranjaColaborador{GranjaID: gA.ID, UsuarioID: op, Permissao: "operador", ConvidadoPor: pA}); err != nil {
		return err
	}
	// Terminal (L7): tablet do Aviario 1 com chave fixa de dev e PIN do operador.
	pinHash, err := bcrypt.GenerateFromPassword([]byte(OperadorPIN), cost)
	if err != nil {
		return err
	}
	if err := s.tx.Exec(`INSERT INTO terminal_dispositivos (id, granja_id, galpao_id, nome, chave_hash, criado_por) VALUES (?, ?, ?, ?, ?, ?)`,
		uuid.New(), gA.ID, a1.ID, TerminalNome, auth.HashToken(TerminalChave), pA).Error; err != nil {
		return fmt.Errorf("terminal: %w", err)
	}
	if err := s.tx.Exec(`INSERT INTO terminal_pins (granja_id, usuario_id, pin_hash) VALUES (?, ?, ?)`, gA.ID, op, string(pinHash)).Error; err != nil {
		return fmt.Errorf("pin: %w", err)
	}

	// ── Lotes ────────────────────────────────────────────────────────────
	const diasAtivo = 24
	s.res.DiasLoteAtivo = diasAtivo
	loteAtivoA, err := s.lote(pA, a1.ID, s.hoje.AddDate(0, 0, -diasAtivo), 25000, "Cobb 500", "Misto")
	if err != nil {
		return err
	}
	s.res.LoteAtivoA = loteAtivoA.ID
	if s.res.PesagemA, err = s.registrosDiarios(loteAtivoA, diasAtivo, true); err != nil {
		return err
	}

	alojFinal := s.hoje.AddDate(0, 0, -95)
	loteFinalA, err := s.lote(pA, a2.ID, alojFinal, 26000, "Ross 308", "Macho")
	if err != nil {
		return err
	}
	s.res.LoteFinalA = loteFinalA.ID
	if _, err := s.registrosDiarios(loteFinalA, 42, false); err != nil {
		return err
	}
	if err := s.finalizar(loteFinalA, 42, pA); err != nil {
		return err
	}

	loteAtivoB, err := s.lote(pB, b1.ID, s.hoje.AddDate(0, 0, -10), 20000, "Ross 308", "Femea")
	if err != nil {
		return err
	}
	s.res.LoteAtivoB = loteAtivoB.ID
	if s.res.PesagemB, err = s.registrosDiarios(loteAtivoB, 10, false); err != nil {
		return err
	}

	// ── Dados de apoio (chat, visitantes, custos, WhatsApp) ─────────────
	return s.apoio(loteAtivoA, loteAtivoB, gA.ID, gB.ID, pA, tec)
}

func (s *seeder) lote(dono, galpao uuid.UUID, aloj time.Time, qtd int, linhagem, sexo string) (*model.Lote, error) {
	l := &model.Lote{
		UsuarioID: dono, GalpaoID: galpao, DataAlojamento: aloj, DataPrevistaAbate: aloj.AddDate(0, 0, 42),
		Quantidade: qtd, Tipo: sexo, Linhagem: &linhagem, PesoInicialG: 42, Status: "ativo",
	}
	return l, s.create(l)
}

// desempenho do lote em relacao a curva da linhagem (peso e consumo). Fica
// perto do padrao para que os indicadores e alertas do seed sejam realistas.
const fatorPesoSeed, fatorConsumoSeed = 0.98, 1.02

// pesoAlvo e o peso medio esperado do lote na idade (gramas): a curva da
// linhagem (interpolacao geometrica, D23) x fatorPesoSeed.
func pesoAlvo(linhagem string, dia int) float64 {
	if p := benchmark.GetPesoPadrao(linhagem, dia); p != nil {
		return *p * fatorPesoSeed
	}
	return 42 + 4200*math.Exp(-math.Exp(-0.048*(float64(dia)-31.5)))
}

// consumoDiaG e o consumo de racao por ave no dia (gramas), derivado do
// consumo acumulado da curva da linhagem.
func consumoDiaG(linhagem string, dia int) float64 {
	a, b := benchmark.GetConsumoAcumPadrao(linhagem, dia), benchmark.GetConsumoAcumPadrao(linhagem, dia-1)
	if a != nil && b != nil && *a > *b {
		return (*a - *b) * fatorConsumoSeed
	}
	return math.Min(15+5.3*float64(dia), 230)
}

// registrosDiarios cria mortalidade, racao, agua, ambiencia e checklist de cada
// dia, pesagens ave a ave nos dias 7, 14, 21... e entregas de racao. Devolve o
// ID da ultima pesagem criada.
func (s *seeder) registrosDiarios(l *model.Lote, dias int, checklist bool) (uuid.UUID, error) {
	vivas := l.Quantidade
	var ultimaPesagem uuid.UUID
	// Codigos de causas_mortalidade (P2-E, D25); Refugo e eliminado (D110).
	causas := []string{"Indefinida", "Refugo", "Morte Subita", "Problemas Locomotores", "Ascite", "Onfalite", "Esmagamento", "Natural"}
	observacoes := []string{"Encontradas na ronda da manhã", "Perto do bebedouro", "Aves pequenas, refugo", "Calor à tarde", "Fundo do galpão"}
	linhagem := ""
	if l.Linhagem != nil {
		linhagem = *l.Linhagem
	}

	// Entregas de racao: inicial, crescimento e (se o lote passar de 21 dias) finalizacao.
	entregas := []struct {
		dia int
		kg  float64
		tp  string
	}{{0, 18000, "Pre-Inicial"}, {8, 32000, "Inicial"}, {20, 45000, "Crescimento"}}
	if dias > 30 {
		entregas = append(entregas, struct {
			dia int
			kg  float64
			tp  string
		}{30, 60000, "Finalizacao"})
	}
	for _, e := range entregas {
		if e.dia > dias {
			continue
		}
		var tipo model.TipoRacao
		var tipoID *uuid.UUID
		if err := s.tx.Where("nome = ?", e.tp).First(&tipo).Error; err == nil {
			tipoID = &tipo.ID
		}
		forn, lr := "Cooperativa Alfa Rações", fmt.Sprintf("RC-%s-%02d", l.ID.String()[:4], e.dia)
		nf := fmt.Sprintf("%06d", 4100+int(l.ID[0])*40+e.dia) // NF da fabrica (D112), sem mexer no sorteio
		fr := model.FeedReceipt{LoteID: l.ID, TipoRacaoID: tipoID, QuantidadeKg: e.kg, DataRecebimento: l.DataAlojamento.AddDate(0, 0, e.dia), Fornecedor: &forn, LoteRacao: &lr, Movimento: model.MovRecebimentoFabrica, NFNumero: &nf}
		if err := s.create(&fr); err != nil {
			return uuid.Nil, err
		}
	}

	for d := 1; d <= dias; d++ {
		data := l.DataAlojamento.AddDate(0, 0, d)

		// Mortalidade: mais alta na 1a semana, depois ~0,03-0,06%/dia.
		taxa := 0.0004
		if d <= 7 {
			taxa = 0.0012
		}
		mortos := int(math.Round(float64(vivas) * taxa * (0.6 + 0.8*s.rnd.Float64())))
		if mortos > 0 {
			m := model.Mortalidade{LoteID: l.ID, Data: data, Quantidade: mortos, Causa: causas[s.rnd.Intn(len(causas))]}
			if m.Causa == "Refugo" { // D110: refugo e sempre eliminado
				m.TipoBaixa = model.TipoBaixaElimin
			}
			if s.rnd.Intn(5) == 0 {
				obs := observacoes[s.rnd.Intn(len(observacoes))]
				m.Observacao = &obs
			}
			if err := s.create(&m); err != nil {
				return uuid.Nil, err
			}
			vivas -= mortos
		}

		// Variacao do dia a dia (balanca do silo, calor, manejo): +-4% na racao
		// e relacao agua:racao entre 1,7 e 2,0, maior nos dias quentes.
		consumoKg := math.Round(consumoDiaG(linhagem, d)*float64(vivas)/1000*(0.96+0.08*s.rnd.Float64())*10) / 10
		relAgua := 1.7 + 0.3*s.rnd.Float64()
		if err := s.create(&model.FeedConsumption{LoteID: l.ID, Data: data, QuantidadeKg: consumoKg}); err != nil {
			return uuid.Nil, err
		}
		if err := s.create(&model.WaterConsumption{LoteID: l.ID, Data: data, QuantidadeLitros: ptrF(math.Round(consumoKg * relAgua))}); err != nil {
			return uuid.Nil, err
		}

		tAlvo := math.Max(33-0.4*float64(d), 21)
		tmin, tmax := tAlvo-1.5-s.rnd.Float64(), tAlvo+1.5+s.rnd.Float64()
		umin, umax := 55+5*s.rnd.Float64(), 68+6*s.rnd.Float64()
		amb := model.RegistroAmbiental{LoteID: l.ID, Data: data, TemperaturaMin: &tmin, TemperaturaMax: &tmax, UmidadeMin: &umin, UmidadeMax: &umax, Origem: "manual"}
		if err := s.create(&amb); err != nil {
			return uuid.Nil, err
		}

		if checklist {
			itens, _ := json.Marshal([]map[string]interface{}{
				{"descricao": "Verificar bebedouros", "completado": true},
				{"descricao": "Verificar comedouros", "completado": true},
				{"descricao": "Revirar cama nas áreas úmidas", "completado": d%3 != 0},
				{"descricao": "Conferir temperatura e cortinas", "completado": true},
			})
			if err := s.create(&model.Checklist{LoteID: l.ID, Data: data, Itens: itens, Completado: d%3 != 0}); err != nil {
				return uuid.Nil, err
			}
		}

		if d%7 == 0 || d == dias {
			id, err := s.pesagemAveAAve(l.ID, linhagem, data, d)
			if err != nil {
				return uuid.Nil, err
			}
			ultimaPesagem = id
		}
	}
	return ultimaPesagem, nil
}

// pesagemAveAAve cria 50 pesos individuais (gramas) com dispersao de ~8% em
// torno da curva e monta a pesagem pelo mesmo caminho da API, o que grava
// metodo ave_a_ave, CV e uniformidade (D24).
func (s *seeder) pesagemAveAAve(loteID uuid.UUID, linhagem string, data time.Time, dia int) (uuid.UUID, error) {
	alvo := pesoAlvo(linhagem, dia)
	req := dto.CreatePesagemRequest{Data: data.Format("2006-01-02")}
	for k := 0; k < 50; k++ {
		peso := int(math.Round(alvo * (1 + 0.08*s.rnd.NormFloat64())))
		if peso < service.PesoAveMinG {
			peso = service.PesoAveMinG
		}
		req.PesosG = append(req.PesosG, peso)
	}
	p, err := service.MontarPesagem(loteID, data, req)
	if err != nil {
		return uuid.Nil, err
	}
	return p.ID, s.create(p)
}

// sobraSeed e a sobra de racao no fechamento do lote finalizado (kg).
const sobraSeed = 1250.0

// finalizar fecha o lote pelo mesmo servico da API (D22): sobra de racao
// gravada como sobra_final, aves e peso entregues e snapshot oficial.
func (s *seeder) finalizar(l *model.Lote, idade int, dono uuid.UUID) error {
	var tot struct {
		Mortos   int64
		Consumo  float64
		Recebido float64
	}
	if err := s.tx.Raw(`SELECT
			(SELECT COALESCE(SUM(quantidade),0) FROM mortalidades WHERE lote_id = @id) AS mortos,
			(SELECT COALESCE(SUM(quantidade_kg),0) FROM feed_consumptions WHERE lote_id = @id) AS consumo,
			(SELECT COALESCE(SUM(quantidade_kg),0) FROM feed_receipts WHERE lote_id = @id) AS recebido`,
		map[string]interface{}{"id": l.ID}).Scan(&tot).Error; err != nil {
		return err
	}
	// Ajusta a ultima entrega (ou complementa) para fechar com uma sobra realista.
	if excesso := tot.Recebido - tot.Consumo - sobraSeed; excesso > 0 {
		var ult model.FeedReceipt
		if err := s.tx.Where("lote_id = ? AND movimento = 'recebimento_fabrica'", l.ID).Order("data_recebimento DESC").First(&ult).Error; err != nil {
			return err
		}
		if antigo := ult.QuantidadeKg; antigo > excesso {
			novo := math.Round((antigo-excesso)*1000) / 1000
			if err := s.tx.Model(&model.FeedReceipt{}).Where("id = ?", ult.ID).Update("quantidade_kg", novo).Error; err != nil {
				return err
			}
			tot.Recebido -= antigo - novo
		}
	}
	if falta := tot.Consumo + sobraSeed - tot.Recebido; falta > 0.0005 {
		forn := "Cooperativa Alfa Rações"
		var finalID *uuid.UUID
		var tf model.TipoRacao
		if err := s.tx.Where("final").First(&tf).Error; err == nil {
			finalID = &tf.ID
		}
		fr := model.FeedReceipt{LoteID: l.ID, QuantidadeKg: math.Round(falta*1000) / 1000, DataRecebimento: l.DataAlojamento.AddDate(0, 0, 36), Fornecedor: &forn, Movimento: model.MovRecebimentoFabrica, TipoRacaoID: finalID}
		if err := s.create(&fr); err != nil {
			return err
		}
		tot.Recebido += fr.QuantidadeKg
	}
	sobra := math.Round((tot.Recebido-tot.Consumo)*1000) / 1000

	entregues := l.Quantidade - int(tot.Mortos) - 35 // refugos no carregamento
	pesoG := int64(math.Round(float64(entregues) * pesoAlvo(*l.Linhagem, idade)))
	data := l.DataAlojamento.AddDate(0, 0, idade)

	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	ind := service.NewIndicadoresService(repository.NewLoteRepository(s.tx), logger).
		WithClock(func() time.Time { return s.hoje.Add(12 * time.Hour) }).
		WithTrilha(trilha.New(s.tx, logger))
	_, err := ind.FinalizarLote(context.Background(), l, dto.FinalizarLoteRequest{
		DataFinalizacao: data.Format("2006-01-02"), AvesEntregues: entregues, PesoEntregueG: pesoG,
		SobraRacaoKg: &sobra,
	}, dono)
	return err
}

func (s *seeder) apoio(la, lb *model.Lote, gA, gB, pA, tec uuid.UUID) error {
	txt := func(v string) *string { return &v }
	agora := s.hoje.Add(9 * time.Hour)

	msgs := []model.Mensagem{
		{LoteID: la.ID, RemetenteID: pA, Tipo: "texto", Conteudo: txt("Bom dia, Carlos. A mortalidade subiu um pouco ontem no fundo do aviário."), CreatedAt: agora.Add(-26 * time.Hour)},
		{LoteID: la.ID, RemetenteID: tec, Tipo: "texto", Conteudo: txt("Bom dia, João. Confira a temperatura no fundo e a altura dos bebedouros. Passo aí amanhã."), CreatedAt: agora.Add(-25 * time.Hour)},
	}
	for k := range msgs {
		if err := s.create(&msgs[k]); err != nil {
			return err
		}
	}
	s.res.MensagemA = msgs[1].ID

	doc := "***.***.789-01"
	va := model.Visitante{GranjaID: gA, Nome: "Pedro Assistência Técnica", Documento: &doc, Origem: txt("Cooperativa Alfa"), Motivo: txt("Visita técnica"), DataEntrada: agora.Add(-48 * time.Hour)}
	vb := model.Visitante{GranjaID: gB, Nome: "Transportadora Rápida", Origem: txt("Concórdia"), Motivo: txt("Entrega de ração"), DataEntrada: agora.Add(-72 * time.Hour)}
	for _, v := range []*model.Visitante{&va, &vb} {
		if err := s.create(v); err != nil {
			return err
		}
	}
	s.res.VisitanteA, s.res.VisitanteB = va.ID, vb.ID

	data := s.hoje.AddDate(0, 0, -5)
	ca := model.CustoLote{LoteID: la.ID, Categoria: "energia", Descricao: txt("Conta de energia"), Valor: 2850.40, Data: &data}
	cb := model.CustoLote{LoteID: lb.ID, Categoria: "cama", Descricao: txt("Maravalha"), Valor: 1900.00, Data: &data}
	for _, c := range []*model.CustoLote{&ca, &cb} {
		if err := s.create(c); err != nil {
			return err
		}
	}
	s.res.CustoA, s.res.CustoB = ca.ID, cb.ID

	ra := model.WhatsappRecipient{LoteID: la.ID, Numero: "5549999000101", Nome: txt("Integradora Alfa")}
	rb := model.WhatsappRecipient{LoteID: lb.ID, Numero: "5549999000202", Nome: txt("Integradora Beta")}
	for _, r := range []*model.WhatsappRecipient{&ra, &rb} {
		if err := s.create(r); err != nil {
			return err
		}
	}
	s.res.RecipientA, s.res.RecipientB = ra.ID, rb.ID

	resp := "João Produtor"
	vac := model.Vacinacao{LoteID: la.ID, Data: la.DataAlojamento.AddDate(0, 0, 7), Vacina: "Gumboro (D78)", ViaAdministracao: txt("agua"), Responsavel: &resp}
	if err := s.create(&vac); err != nil {
		return err
	}
	if err := s.alojamentoIntegrado(la, gA, pA, tec); err != nil {
		return fmt.Errorf("alojamento integrado: %w", err)
	}
	if err := s.fichaPagina3(la, pA); err != nil {
		return fmt.Errorf("ficha pagina 3: %w", err)
	}
	if err := s.assistenciaTecnica(la, pA, tec); err != nil {
		return fmt.Errorf("assistencia tecnica: %w", err)
	}

	// Trilha de auditoria: evento de alojamento dos lotes ativos (como faz o POST /lotes).
	bc := trilha.New(s.tx, slog.New(slog.NewTextHandler(io.Discard, nil)))
	for _, l := range []*model.Lote{la, lb} {
		if err := bc.RegistrarEvento(l.ID, "alojamento", map[string]interface{}{
			"quantidade": l.Quantidade, "tipo": l.Tipo, "linhagem": l.Linhagem,
			"data_alojamento": l.DataAlojamento.Format("2006-01-02"), "peso_inicial_g": l.PesoInicialG,
		}); err != nil {
			return err
		}
	}
	return nil
}

// alojamentoIntegrado completa o lote de exemplo com a identificacao na
// integradora, a formacao do lote (duas origens), o recebimento dos pintos,
// as vacinas do incubatorio e a GTA de entrada (Onda A, D102 a D107). As
// origens somam 25.020 pintos e 20 chegaram mortos: o lote fica com as
// 25.000 aves alojadas de sempre (soma - DOA, D103/D104).
func (s *seeder) alojamentoIntegrado(la *model.Lote, granja, dono, tec uuid.UUID) error {
	tx := s.tx
	if err := tx.Exec(`UPDATE granjas SET telefone = '(49) 99999-0101', integradora_nome = 'Integradora Alfa',
	        codigo_parceiro = '30876042612', codigo_estabelecimento_oesa = 'SC-4204202-001' WHERE id = ?`, granja).Error; err != nil {
		return err
	}
	if err := tx.Exec(`UPDATE galpaos SET numero_aviario = regexp_replace(nome, '\D', '', 'g') WHERE granja_id = ? AND nome ~ '\d'`, granja).Error; err != nil {
		return err
	}
	if err := tx.Exec(`UPDATE lotes SET codigo_integradora = '2609', cama_ciclo = 3, tecnico_id = ? WHERE id = ?`, tec, la.ID).Error; err != nil {
		return err
	}
	aloj := la.DataAlojamento
	vespera := aloj.AddDate(0, 0, -1)
	o1, o2 := uuid.New(), uuid.New()
	if err := tx.Exec(`INSERT INTO lote_origens (id, lote_id, incubatorio, lote_recria, recria_global_gap, lote_producao,
	        producao_global_gap, quantidade_programada, quantidade_alojada, idade_matriz_semanas, linhagem_codigo, linhagem, sexo)
	        VALUES (?, ?, 'Incubatório Chapecó', 'R-118', true, 'P-332', true, 12500, 12510, 41, 'CB_500', 'Cobb 500', 'Femea'),
	               (?, ?, 'Incubatório Xaxim', 'R-120', false, 'P-341', false, 12500, 12510, 38, 'CB_500', 'Cobb 500', 'Macho')`,
		o1, la.ID, o2, la.ID).Error; err != nil {
		return err
	}
	carr := time.Date(vespera.Year(), vespera.Month(), vespera.Day(), 22, 0, 0, 0, time.UTC)
	cheg := carr.Add(5*time.Hour + 30*time.Minute)
	if err := tx.Exec(`INSERT INTO lote_recebimentos (id, lote_id, carregamento_em, temp_pinteira_carregamento, chegada_em,
	        temp_pinteira_chegada, pessoas_descarregamento, temp_aviario, peso_medio_pinto_g, mortos_chegada, uniformidade,
	        aspecto, racao_comedouro, campanulas_ligadas, agua_bebedouro, placa, motorista, responsavel_id)
	        VALUES (?, ?, ?, 29, ?, 27.5, 4, 32, 42, 20, 'bom', 'bom', true, true, true, 'MLK4D21', 'Valdir Transportes', ?)`,
		uuid.New(), la.ID, carr, cheg, dono).Error; err != nil {
		return err
	}
	for _, v := range []struct {
		origem uuid.UUID
		nome   string
		fab    string
		tipo   string
	}{
		{o1, "Vaxxitek HVT+IBD (vetorizada)", "Boehringer Ingelheim", "vacina"},
		{o1, "Bouba suave", "Ceva", "vacina"},
		{o2, "Vaxxitek HVT+IBD (vetorizada)", "Boehringer Ingelheim", "vacina"},
		{o2, "Protexin (probiótico)", "Protexin", "probiotico"},
	} {
		if err := tx.Exec(`INSERT INTO vacinacoes (id, lote_id, data, vacina, via_administracao, local, lote_origem_id, dose, fabricante, tipo_produto)
		        VALUES (?, ?, ?, ?, 'subcutânea', 'incubatorio', ?, '1 dose', ?, ?)`,
			uuid.New(), la.ID, vespera, v.nome, v.origem, v.fab, v.tipo).Error; err != nil {
			return err
		}
	}
	return tx.Exec(`INSERT INTO gtas (id, lote_id, direcao, numero, status, emissor_nome, data_emissao, validade,
	        municipio_emissao, meio_transporte, placa, procedencia_nome, procedencia_estabelecimento, procedencia_uf,
	        destino_nome, destino_estabelecimento, destino_uf, finalidade, categoria, machos, femeas, quantidade,
	        vacinacoes, registrado_por)
	        VALUES (?, ?, 'entrada', 'SC 104233 AF', 'Emitida', 'Médico veterinário habilitado', ?, ?, 'Chapecó', 'Rodoviário',
	                'MLK4D21', 'Integradora Alfa', 'Incubatório Chapecó', 'SC', 'Granja Boa Vista', 'Aviário 1', 'SC',
	                'Engorda', 'Aves de 1 dia', 12510, 12510, 25020, ?::jsonb, ?)`,
		uuid.New(), la.ID, vespera, vespera.AddDate(0, 0, 2),
		`[{"vacina":"Marek (HVT)","data":"`+vespera.Format("2006-01-02")+`"}]`, dono).Error
}

// ptrF devolve o ponteiro do valor.
func ptrF(v float64) *float64 { return &v }

// fichaPagina3 (Onda B2): produtos quimicos do preparo do galpao e acoes de
// ambiencia nos primeiros dias (o seed esquenta acima da faixa de conforto).
func (s *seeder) fichaPagina3(la *model.Lote, dono uuid.UUID) error {
	aloj := la.DataAlojamento
	for _, p := range []struct {
		dia                        int
		produto, partida, diluicao string
		qtd                        float64
		unidade, finalidade        string
	}{
		{-3, "Glutaraldeído + amônia quaternária", "GQ2611", "1:200", 4, "L", "desinfeccao"},
		{-2, "Cal virgem (cama)", "CV0926", "", 150, "kg", "cama"},
	} {
		var dil *string
		if p.diluicao != "" {
			dil = &p.diluicao
		}
		if err := s.tx.Exec(`INSERT INTO produtos_quimicos (id, lote_id, data, produto, quantidade, unidade, partida, diluicao, finalidade, responsavel_id)
		                     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
			uuid.New(), la.ID, aloj.AddDate(0, 0, p.dia), p.produto, p.qtd, p.unidade, p.partida, dil, p.finalidade, dono).Error; err != nil {
			return err
		}
	}
	for _, a := range []struct {
		dia         int
		equipamento string
	}{{0, "cortina"}, {0, "ventilador"}, {1, "ventilador"}, {2, "nebulizador"}} {
		if err := s.tx.Exec(`INSERT INTO acoes_ambiente (id, lote_id, data, equipamento, motivo, responsavel_id) VALUES (?, ?, ?, ?, 'temperatura_alta', ?)`,
			uuid.New(), la.ID, aloj.AddDate(0, 0, a.dia), a.equipamento, dono).Error; err != nil {
			return err
		}
	}
	return nil
}

// assistenciaTecnica (Onda C1, D126 a D130): duas visitas do tecnico no lote
// de exemplo, com a avaliacao dos 19 itens da ficha, o visto, o card no chat
// e as orientacoes por data (uma virou tarefa do produtor, outra ja tem
// ciencia), como na pagina 4 do papel.
func (s *seeder) assistenciaTecnica(la *model.Lote, dono, tec uuid.UUID) error {
	tx := s.tx
	aloj := la.DataAlojamento
	type visita struct {
		dia, hora   int
		obs         string
		diferencas  map[string]string // item -> resultado (os demais OK)
		observacoes map[string]string
	}
	visitas := []visita{
		{3, 10, "Pintos ativos, boa distribuição na pinteira.",
			map[string]string{"ventiladores_exaustores": "na", "nebulizacao": "na", "compostagem": "atencao"},
			map[string]string{"sistema_aquecimento": "31 °C na pinteira", "compostagem": "Composteira sem cobertura"}},
		{12, 8, "Lote uniforme; cama solta.",
			map[string]string{"papel_recebimento": "na", "nebulizacao": "na", "gas_amonia": "atencao"},
			map[string]string{"sistema_aquecimento": "30 °C", "gas_amonia": "Cheiro de amônia no fundo ao amanhecer"}},
	}
	modelo, _ := operacional.ModeloVisitaDe("")
	var itens []string
	for _, it := range modelo.Itens {
		itens = append(itens, it.Codigo)
	}
	for i, v := range visitas {
		dia := aloj.AddDate(0, 0, v.dia)
		em := time.Date(dia.Year(), dia.Month(), dia.Day(), v.hora+3, 0, 0, 0, time.UTC) // hora de Brasilia
		vid := uuid.New()
		if err := tx.Exec(`INSERT INTO visitas_tecnicas (id, lote_id, tecnico_id, realizada_em, idade_dias, observacoes, visto_em, visto_por)
		                   VALUES (?, ?, ?, ?, ?, ?, ?, ?)`, vid, la.ID, tec, em, v.dia, v.obs, em.Add(40*time.Minute), tec).Error; err != nil {
			return err
		}
		for _, it := range itens {
			res := "ok"
			if r, ok := v.diferencas[it]; ok {
				res = r
			}
			var obs *string
			if o, ok := v.observacoes[it]; ok {
				obs = &o
			}
			if err := tx.Exec(`INSERT INTO visita_avaliacoes (visita_id, item_codigo, resultado, observacao) VALUES (?, ?, ?, ?)`,
				vid, it, res, obs).Error; err != nil {
				return err
			}
		}
		card := fmt.Sprintf("Visita técnica aos %d dias: %d OK, 1 atenção, 2 N.A.\n%s", v.dia, len(itens)-3, v.obs)
		if err := tx.Exec(`INSERT INTO mensagens (id, lote_id, remetente_id, tipo, conteudo, visita_id, lida, created_at)
		                   VALUES (?, ?, ?, 'visita', ?, ?, true, ?)`, uuid.New(), la.ID, tec, card, vid, em.Add(41*time.Minute)).Error; err != nil {
			return err
		}
		orientacoes := [][]string{
			{"Manter o papel até os 14 dias.", "Usar o papel até 4 dias para retirar a sujeira de mais.", "Aplicar Refugo."},
			{"Aves abaixo do peso: lote incluído no acompanhamento.", "Comedouros e bebedouros OK.", "Revisar a cortina do fundo."},
		}[i]
		for k, texto := range orientacoes {
			var tarefa *uuid.UUID
			var ciente *time.Time
			if i == 0 {
				c := em.Add(26 * time.Hour)
				ciente = &c
			}
			if i == 1 && k == 2 {
				// "Gerar tarefa": a cortina vira tarefa do produtor.
				tid := uuid.New()
				// Prazo à frente de hoje: a tarefa do exemplo não nasce vencida.
				hoje := time.Now().UTC()
				prazo := time.Date(hoje.Year(), hoje.Month(), hoje.Day()+3, 23, 59, 0, 0, time.UTC)
				if err := tx.Exec(`INSERT INTO tarefas (id, granja_id, galpao_id, lote_id, titulo, descricao, responsavel_id, prazo, status, criada_por)
				                   SELECT ?, g.granja_id, g.id, ?, ?, ?, ?, ?, 'pendente', ? FROM galpaos g WHERE g.id = ?`,
					tid, la.ID, "Orientação técnica: "+texto, texto, dono, prazo, tec, la.GalpaoID).Error; err != nil {
					return err
				}
				tarefa = &tid
			}
			var cientePor *uuid.UUID
			if ciente != nil {
				cientePor = &dono
			}
			if err := tx.Exec(`INSERT INTO orientacoes_tecnicas (id, lote_id, visita_id, data, texto, autor_id, tarefa_id, ciente_em, ciente_por)
			                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
				uuid.New(), la.ID, vid, dia, texto, tec, tarefa, ciente, cientePor).Error; err != nil {
				return err
			}
		}
	}
	return nil
}
