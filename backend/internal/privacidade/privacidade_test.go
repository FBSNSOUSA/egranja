package privacidade_test

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"
)

// ── Unidade ─────────────────────────────────────────────────────────────

func TestPoliticaPadrao_D62_D63(t *testing.T) {
	p := privacidade.PoliticaPadrao()
	assert.Equal(t, 180, p.IoTDias, "D63: leituras IoT brutas 180 dias")
	assert.Equal(t, 5*365, p.MidiaChatDias, "D63: midia do chat 5 anos")
	assert.Equal(t, 365, p.AudioIADias, "D63: audios da IA de campo 1 ano")
	assert.Equal(t, 730, p.VisitantesDias, "D62: visitantes 2 anos")

	c := privacidade.Politica{IoTDias: 30}.ComPadroes()
	assert.Equal(t, 30, c.IoTDias, "prazo configurado vale")
	assert.Equal(t, 730, c.VisitantesDias, "zero cai no padrao")
	assert.Equal(t, 180, privacidade.Politica{IoTDias: -5}.ComPadroes().IoTDias, "negativo cai no padrao")
}

func TestAviso_VersionadoComEncarregado(t *testing.T) {
	a := privacidade.NovoAviso("dpo@egranja.test")
	assert.Equal(t, privacidade.VersaoAviso, a.Versao)
	assert.Equal(t, "dpo@egranja.test", a.Encarregado)
	assert.GreaterOrEqual(t, len(a.Secoes), 8)
	texto := ""
	for _, s := range a.Secoes {
		texto += s.Titulo + " " + s.Texto
	}
	for _, termo := range []string{"180 dias", "5 anos", "1 ano", "2 anos", "consentimento", "exportar", "anonimizados"} {
		assert.Contains(t, texto, termo, "o aviso precisa informar %q", termo)
	}
}

func TestCorte(t *testing.T) {
	agora := time.Date(2026, 6, 10, 12, 0, 0, 0, time.UTC)
	assert.Equal(t, time.Date(2026, 6, 5, 12, 0, 0, 0, time.UTC), privacidade.Corte(agora, 5))
}

// ── Integracao ──────────────────────────────────────────────────────────

type amb struct {
	db   *gorm.DB
	res  *seed.Resultado
	svc  *privacidade.Service
	cons *consentimento.Service
}

func novoAmb(t *testing.T) *amb {
	t.Helper()
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)
	cons := consentimento.New(db)
	return &amb{db: db, res: res, cons: cons, svc: privacidade.NewService(db, cons, logging.Discard())}
}

func (a *amb) id(email string) uuid.UUID { return a.res.Usuarios[email] }

func TestAceite_VersaoVigente(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	u := a.id(seed.Produtor2.Email)

	require.NoError(t, a.db.Exec(`UPDATE usuarios SET termos_versao = NULL, termos_aceitos_em = NULL WHERE id = ?`, u).Error)
	st, err := a.svc.Status(ctx, u)
	require.NoError(t, err)
	assert.False(t, st.AceiteVigente)
	assert.Len(t, st.Consentimentos, 3)

	assert.ErrorIs(t, a.svc.RegistrarAceite(ctx, u, "1999-01-01"), privacidade.ErrVersaoDesatualizada)
	require.NoError(t, a.svc.RegistrarAceite(ctx, u, privacidade.VersaoAviso))
	st, err = a.svc.Status(ctx, u)
	require.NoError(t, err)
	assert.True(t, st.AceiteVigente)
	assert.Equal(t, privacidade.VersaoAviso, st.VersaoAceita)
	require.NotNil(t, st.AceitoEm)
}

func TestConsentimento_TemRevogaEHistorico(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	u, outro := a.id(seed.Produtor1.Email), a.id(seed.Produtor2.Email)

	for _, tipo := range consentimento.Tipos {
		assert.False(t, a.cons.Tem(ctx, u, tipo), "sem registro = nao consentiu (%s)", tipo)
	}
	require.NoError(t, a.cons.Definir(ctx, u, consentimento.IAExterna, true, privacidade.VersaoAviso))
	assert.True(t, a.cons.Tem(ctx, u, consentimento.IAExterna))
	assert.False(t, a.cons.Tem(ctx, u, consentimento.WhatsApp), "tipos sao independentes")
	assert.False(t, a.cons.Tem(ctx, outro, consentimento.IAExterna), "usuarios sao independentes")

	require.NoError(t, a.cons.Definir(ctx, u, consentimento.IAExterna, false, privacidade.VersaoAviso))
	assert.False(t, a.cons.Tem(ctx, u, consentimento.IAExterna), "revogar vale na hora")

	assert.False(t, a.cons.Tem(ctx, u, "inventado"), "tipo desconhecido = nao")
	assert.ErrorIs(t, a.cons.Definir(ctx, u, "inventado", true, "v"), consentimento.ErrTipoInvalido)

	var eventos int64
	a.db.Table("consentimento_eventos").Where("usuario_id = ?", u).Count(&eventos)
	assert.Equal(t, int64(2), eventos, "concessao e revogacao ficam no historico")

	itens, err := a.cons.Listar(ctx, u)
	require.NoError(t, err)
	require.Len(t, itens, 3)
	assert.Equal(t, consentimento.IAExterna, itens[0].Tipo)
	assert.False(t, itens[0].Concedido)
	assert.NotNil(t, itens[0].AtualizadoEm)
}

func TestExportar_DadosDoTitularSemSegredosNemDeOutros(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	u := a.id(seed.Produtor1.Email)
	require.NoError(t, a.cons.Definir(ctx, u, consentimento.WhatsApp, true, privacidade.VersaoAviso))

	dados, err := a.svc.Exportar(ctx, u)
	require.NoError(t, err)
	raw, err := json.Marshal(dados)
	require.NoError(t, err)
	texto := string(raw)

	var perfil map[string]interface{}
	require.NoError(t, json.Unmarshal(dados["perfil"].(json.RawMessage), &perfil))
	assert.Equal(t, seed.Produtor1.Email, perfil["email"])
	assert.NotContains(t, perfil, "password_digest")
	assert.NotContains(t, texto, "password_digest")
	assert.NotContains(t, texto, "reset_token")
	assert.NotContains(t, texto, "token_hash")

	var lotes, granjas, pesagens []map[string]interface{}
	require.NoError(t, json.Unmarshal(dados["lotes"].(json.RawMessage), &lotes))
	require.NoError(t, json.Unmarshal(dados["granjas"].(json.RawMessage), &granjas))
	require.NoError(t, json.Unmarshal(dados["pesagens"].(json.RawMessage), &pesagens))
	assert.NotEmpty(t, lotes)
	assert.NotEmpty(t, granjas)
	assert.NotEmpty(t, pesagens)

	// Nada do produtor B.
	assert.NotContains(t, texto, a.res.GranjaB.String())
	assert.NotContains(t, texto, a.res.LoteAtivoB.String())
	assert.NotContains(t, texto, seed.Produtor2.Email)

	assert.Contains(t, texto, "egranja-export-v1")
	var cons []map[string]interface{}
	require.NoError(t, json.Unmarshal(dados["consentimentos"].(json.RawMessage), &cons))
	require.Len(t, cons, 1)
	assert.Equal(t, "whatsapp", cons[0]["tipo"])

	var n int64
	a.db.Table("lgpd_solicitacoes").Where("usuario_id = ? AND tipo = 'exportacao'", u).Count(&n)
	assert.Equal(t, int64(1), n, "a exportacao fica registrada")
}

func contar(t *testing.T, db *gorm.DB, sql string, args ...interface{}) int64 {
	t.Helper()
	var n int64
	require.NoError(t, db.Raw(sql, args...).Scan(&n).Error)
	return n
}

func TestExcluir_AnonimizaEMantemOsDadosZootecnicos(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	u := a.id(seed.Produtor1.Email)
	tecnico := a.id(seed.Tecnico.Email)

	lotesAntes := contar(t, a.db, `SELECT count(*) FROM lotes WHERE usuario_id = ?`, u)
	pesagensAntes := contar(t, a.db, `SELECT count(*) FROM pesagens WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u)
	mortAntes := contar(t, a.db, `SELECT coalesce(sum(quantidade),0) FROM mortalidades WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u)
	require.NoError(t, a.cons.Definir(ctx, u, consentimento.IAExterna, true, "v"))
	require.Greater(t, contar(t, a.db, `SELECT count(*) FROM mensagens WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u), int64(0))
	require.Greater(t, contar(t, a.db, `SELECT count(*) FROM whatsapp_recipients WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u), int64(0))
	require.Greater(t, contar(t, a.db, `SELECT count(*) FROM visitantes WHERE granja_id = ?`, a.res.GranjaA), int64(0))

	// Reautenticacao
	assert.ErrorIs(t, a.svc.Excluir(ctx, u, "senha-errada"), privacidade.ErrSenhaIncorreta)
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM usuarios WHERE id = ? AND anonimizado_em IS NOT NULL`, u), "senha errada nao anonimiza")

	require.NoError(t, a.svc.Excluir(ctx, u, seed.Produtor1.Senha))

	var usr model.Usuario
	require.NoError(t, a.db.First(&usr, "id = ?", u).Error)
	assert.False(t, usr.Ativo)
	assert.Equal(t, "Usuário removido", usr.Nome)
	assert.Empty(t, usr.Email)
	assert.Empty(t, usr.Telefone)
	assert.Empty(t, usr.FotoURL)
	assert.True(t, strings.HasPrefix(usr.Login, "removido-"))
	assert.NotContains(t, usr.Login, "joao")
	assert.NotNil(t, usr.AnonimizadoEm)
	assert.False(t, usr.CheckPassword(seed.Produtor1.Senha), "a senha antiga nao serve mais")

	// Dados pessoais de terceiros e conversas
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM whatsapp_recipients WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u))
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM mensagens WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u))
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM ia_interacoes WHERE usuario_id = ?`, u))
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM visitantes WHERE granja_id = ? AND (documento IS NOT NULL OR placa_veiculo IS NOT NULL OR nome <> 'Visitante anonimizado')`, a.res.GranjaA))
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM vacinacoes WHERE responsavel IS NOT NULL AND lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u))

	// Propriedade anonimizada, dados zootecnicos mantidos
	var g model.Granja
	require.NoError(t, a.db.First(&g, "id = ?", a.res.GranjaA).Error)
	assert.Equal(t, "Granja anonimizada", g.Nome)
	assert.Empty(t, g.Endereco)
	assert.Nil(t, g.Latitude)
	assert.Equal(t, lotesAntes, contar(t, a.db, `SELECT count(*) FROM lotes WHERE usuario_id = ?`, u), "lotes permanecem")
	assert.Equal(t, pesagensAntes, contar(t, a.db, `SELECT count(*) FROM pesagens WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u))
	assert.Equal(t, mortAntes, contar(t, a.db, `SELECT coalesce(sum(quantidade),0) FROM mortalidades WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u))
	assert.Greater(t, contar(t, a.db, `SELECT count(*) FROM rastreabilidade_chain WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = ?)`, u), int64(0), "trilha de auditoria permanece")

	// Acessos e sessoes
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM refresh_tokens WHERE usuario_id = ?`, u))
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM consentimentos WHERE usuario_id = ?`, u))
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM tecnico_produtores WHERE produtor_id = ?`, u))
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM granja_colaboradores WHERE granja_id = ?`, a.res.GranjaA))
	assert.Equal(t, int64(1), contar(t, a.db, `SELECT count(*) FROM lgpd_solicitacoes WHERE usuario_id = ? AND tipo = 'exclusao'`, u))

	// Nao afeta outros usuarios
	var b model.Usuario
	require.NoError(t, a.db.First(&b, "id = ?", a.id(seed.Produtor2.Email)).Error)
	assert.True(t, b.Ativo)
	assert.Equal(t, seed.Produtor2.Email, b.Email)
	var tec model.Usuario
	require.NoError(t, a.db.First(&tec, "id = ?", tecnico).Error)
	assert.True(t, tec.Ativo)

	// Repetir a exclusao: a conta ja nao existe para o titular.
	assert.ErrorIs(t, a.svc.Excluir(ctx, u, seed.Produtor1.Senha), privacidade.ErrUsuarioNaoExiste)
	_, err := a.svc.Exportar(ctx, u)
	assert.ErrorIs(t, err, privacidade.ErrUsuarioNaoExiste)
}

func TestExcluir_TecnicoNaoApagaDadosDoProdutor(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	tecnico := a.id(seed.Tecnico.Email)
	lotes := contar(t, a.db, `SELECT count(*) FROM lotes`)
	msgsProdutor := contar(t, a.db, `SELECT count(*) FROM mensagens WHERE remetente_id <> ?`, tecnico)

	require.NoError(t, a.svc.Excluir(ctx, tecnico, seed.Tecnico.Senha))

	assert.Equal(t, lotes, contar(t, a.db, `SELECT count(*) FROM lotes`))
	assert.Equal(t, msgsProdutor, contar(t, a.db, `SELECT count(*) FROM mensagens WHERE remetente_id <> ?`, tecnico), "mensagens do produtor ficam")
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM mensagens WHERE remetente_id = ? AND (conteudo IS NOT NULL OR midia_url IS NOT NULL)`, tecnico), "mensagens do tecnico sao esvaziadas")
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM tecnico_produtores WHERE tecnico_id = ?`, tecnico))
}

func TestExcluir_AdminNaoRemovivel(t *testing.T) {
	a := novoAmb(t)
	err := a.svc.Excluir(context.Background(), a.id(seed.Admin.Email), seed.Admin.Senha)
	assert.ErrorIs(t, err, privacidade.ErrAdminNaoRemovivel)
}

// ── Retencao (D62, D63) ─────────────────────────────────────────────────

type midiaFake struct {
	urls []string
	err  error
}

func (m *midiaFake) Remover(_ context.Context, urls []string) error {
	m.urls = append(m.urls, urls...)
	return m.err
}

func resultado(rs []privacidade.Resultado, alvo string) privacidade.Resultado {
	for _, r := range rs {
		if r.Alvo == alvo {
			return r
		}
	}
	return privacidade.Resultado{Alvo: "NAO ENCONTRADO: " + alvo}
}

func TestRetencao_ExpurgaPorPrazosConfiguraveis(t *testing.T) {
	a := novoAmb(t)
	ctx := context.Background()
	agora := time.Now().UTC()
	dias := func(n int) time.Time { return agora.AddDate(0, 0, -n) }

	galpao, lote, granja := a.res.GalpaoA1, a.res.LoteAtivoA, a.res.GranjaA
	// IoT: uma leitura de 200 dias e uma de 10.
	require.NoError(t, a.db.Exec(`INSERT INTO iot_readings (galpao_id, sensor_tipo, valor, unidade, timestamp) VALUES
	    (?, 'temperatura', 25, 'C', ?), (?, 'temperatura', 26, 'C', ?)`, galpao, dias(200), galpao, dias(10)).Error)
	// Visitantes: um de 3 anos e um de 1 ano (o do seed e de 2 dias).
	require.NoError(t, a.db.Exec(`INSERT INTO visitantes (granja_id, nome, data_entrada) VALUES (?, 'Antigo', ?), (?, 'Medio', ?)`,
		granja, dias(3*365), granja, dias(365)).Error)
	// Midia do chat: mensagem de 6 anos com foto e uma recente com foto.
	remetente := a.id(seed.Produtor1.Email)
	require.NoError(t, a.db.Exec(`INSERT INTO mensagens (lote_id, remetente_id, tipo, midia_url, midia_thumbnail_url, created_at) VALUES
	    (?, ?, 'foto', 'media/antiga.jpg', 'media/antiga_t.jpg', ?), (?, ?, 'foto', 'media/nova.jpg', NULL, ?)`,
		lote, remetente, dias(6*365), lote, remetente, dias(5)).Error)
	// Perguntas a IA: uma de 400 dias e uma de 5.
	require.NoError(t, a.db.Exec(`INSERT INTO ia_interacoes (lote_id, usuario_id, tipo, resposta, created_at) VALUES
	    (?, ?, 'chat_assistente', 'velha', ?), (?, ?, 'chat_assistente', 'nova', ?)`, lote, remetente, dias(400), lote, remetente, dias(5)).Error)
	// Historico de WhatsApp: um de 120 dias.
	require.NoError(t, a.db.Exec(`INSERT INTO whatsapp_send_histories (whatsapp_recipient_id, mensagem, status, tipo_envio, created_at)
	    VALUES (?, 'texto integral', 'enviado', 'pesagem', ?)`, a.res.RecipientA, dias(120)).Error)

	midia := &midiaFake{}
	ret := privacidade.NewRetencao(a.db, privacidade.Politica{}, logging.Discard()).ComMidia(midia)

	// Extra registrado por outro pacote (P3-B): audios da IA de campo.
	var corteAudio time.Time
	ret.Registrar(privacidade.Expurgador{
		Nome: "audio_ia_campo", Dias: func(p privacidade.Politica) int { return p.AudioIADias },
		Expurgar: func(_ context.Context, _ *gorm.DB, corte time.Time) (int64, error) { corteAudio = corte; return 7, nil },
	})

	rs := ret.Executar(ctx, agora)
	for _, r := range rs {
		assert.Empty(t, r.Erro, r.String())
	}

	assert.Equal(t, int64(1), resultado(rs, "iot_readings").Afetados)
	assert.Equal(t, int64(1), contar(t, a.db, `SELECT count(*) FROM iot_readings WHERE galpao_id = ?`, galpao), "so a de 10 dias fica")
	assert.Equal(t, int64(1), resultado(rs, "visitantes").Afetados, "so o de 3 anos (padrao 2 anos)")
	assert.Equal(t, int64(0), contar(t, a.db, `SELECT count(*) FROM visitantes WHERE nome = 'Antigo'`))
	assert.Equal(t, int64(1), contar(t, a.db, `SELECT count(*) FROM visitantes WHERE nome = 'Medio'`))
	assert.Equal(t, int64(1), resultado(rs, "midia_chat").Afetados)
	assert.ElementsMatch(t, []string{"media/antiga.jpg", "media/antiga_t.jpg"}, midia.urls, "o storage recebe os arquivos a apagar")
	assert.Equal(t, int64(1), contar(t, a.db, `SELECT count(*) FROM mensagens WHERE midia_url = 'media/nova.jpg'`), "recente permanece")
	assert.Equal(t, int64(1), resultado(rs, "ia_interacoes").Afetados)
	assert.Equal(t, int64(1), resultado(rs, "whatsapp_historico").Afetados)
	assert.Equal(t, int64(1), contar(t, a.db, `SELECT count(*) FROM whatsapp_send_histories WHERE mensagem = '[expurgado]'`))
	assert.Equal(t, int64(7), resultado(rs, "audio_ia_campo").Afetados)
	assert.WithinDuration(t, agora.AddDate(0, 0, -365), corteAudio, time.Second, "audio da IA de campo: 1 ano")

	// Segunda execucao nao encontra mais nada.
	rs = ret.Executar(ctx, agora)
	assert.Equal(t, int64(0), resultado(rs, "iot_readings").Afetados)
	assert.Equal(t, int64(0), resultado(rs, "midia_chat").Afetados)
}

func TestRetencao_PrazoConfiguravelMudaOResultado(t *testing.T) {
	a := novoAmb(t)
	agora := time.Now().UTC()
	require.NoError(t, a.db.Exec(`INSERT INTO iot_readings (galpao_id, sensor_tipo, valor, unidade, timestamp) VALUES
	    (?, 'umidade', 60, '%', ?), (?, 'umidade', 61, '%', ?)`, a.res.GalpaoA1, agora.AddDate(0, 0, -40), a.res.GalpaoA1, agora.AddDate(0, 0, -5)).Error)

	// Padrao (180 d): nada expira. Com 30 d: a leitura de 40 dias expira.
	rs := privacidade.NewRetencao(a.db, privacidade.Politica{}, logging.Discard()).Executar(context.Background(), agora)
	assert.Equal(t, int64(0), resultado(rs, "iot_readings").Afetados)
	rs = privacidade.NewRetencao(a.db, privacidade.Politica{IoTDias: 30}, logging.Discard()).Executar(context.Background(), agora)
	assert.Equal(t, int64(1), resultado(rs, "iot_readings").Afetados)
}

func TestRetencao_FalhaDoStorageNaoApagaAReferencia(t *testing.T) {
	a := novoAmb(t)
	agora := time.Now().UTC()
	require.NoError(t, a.db.Exec(`INSERT INTO mensagens (lote_id, remetente_id, tipo, midia_url, created_at) VALUES (?, ?, 'foto', 'media/x.jpg', ?)`,
		a.res.LoteAtivoA, a.id(seed.Produtor1.Email), agora.AddDate(-6, 0, 0)).Error)

	midia := &midiaFake{err: errors.New("storage fora do ar")}
	rs := privacidade.NewRetencao(a.db, privacidade.Politica{}, logging.Discard()).ComMidia(midia).Executar(context.Background(), agora)
	r := resultado(rs, "midia_chat")
	assert.Contains(t, r.Erro, "storage fora do ar")
	assert.Equal(t, int64(1), contar(t, a.db, `SELECT count(*) FROM mensagens WHERE midia_url = 'media/x.jpg'`), "a referencia fica para a proxima tentativa")
	assert.Equal(t, int64(0), resultado(rs, "iot_readings").Afetados, "um passo com erro nao impede os demais")
	assert.Empty(t, resultado(rs, "iot_readings").Erro)
}
