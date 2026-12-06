package server

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/cobranca"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
)

// Testes de integracao de contas, cooperados, organizacoes e cobranca
// (D80..D89, D97..D100), com Postgres real, o roteador de producao, o gateway fake e o
// seed de contas (Tania, Rui, Lia, Olga, Beto).

const tokenWebhookTeste = "tok-webhook-teste"

const (
	atorTania = "tania"
	atorRui   = "rui"
	atorOlga  = "olga"
	atorBeto  = "beto"
)

type ccEnv struct {
	*env
	gw   *cobranca.Fake
	mail *fakeMail
	rc   *seed.ResultadoContas
}

func newCC(t *testing.T) *ccEnv {
	gw, m := cobranca.NewFake(tokenWebhookTeste), &fakeMail{}
	e := newEnvWith(t, []Option{WithGateway(gw), WithNotificacaoDeps(&fakePush{}, &fakeAssinante{}, m, true)})
	rc, err := seed.RunContas(context.Background(), e.db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)
	for ator, c := range map[string]seed.Conta{atorTania: seed.Tecnica, atorRui: seed.Cooperado, atorOlga: seed.Gestora, atorBeto: seed.Inadimplente} {
		tok, err := e.srv.Tokens.IssueAccess(rc.Usuarios[c.Email], c.Tipo)
		require.NoError(t, err)
		e.tokens[ator] = tok
	}
	return &ccEnv{env: e, gw: gw, mail: m, rc: rc}
}

func (e *ccEnv) id(c seed.Conta) uuid.UUID { return e.rc.Usuarios[c.Email] }

func (e *ccEnv) webhook(token string, body string) resp {
	e.t.Helper()
	req := httptest.NewRequest("POST", "/api/v1/cobranca/webhooks/fake", strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("asaas-access-token", token)
	}
	w := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(w, req)
	return resp{Code: w.Code, Body: w.Body.Bytes()}
}

func registrar(e *env, email, perfil string, extra map[string]interface{}) resp {
	b := map[string]interface{}{"nome": "Pessoa Teste", "email": email, "telefone": "49999990000", "senha": "senha-forte-123",
		"aceite_privacidade_versao": privacidade.VersaoAviso, "aceite_termo_uso_versao": privacidade.VersaoTermoUso}
	if perfil != "" {
		b["perfil"] = perfil
	}
	for k, v := range extra {
		b[k] = v
	}
	return e.do("POST", "/api/v1/auth/register", "", b)
}

func (e *env) loginToken(email, senha string) string {
	e.t.Helper()
	r := e.login(email, senha)
	require.Equal(e.t, http.StatusOK, r.Code, string(r.Body))
	return r.data(e.t)["access_token"].(string)
}

func listaCC(t *testing.T, r resp) []interface{} {
	t.Helper()
	l, _ := r.json(t)["data"].([]interface{})
	return l
}

// D80, D83: cadastro publico com perfil e aceites registrados.
func TestCadastro_PerfilETermos(t *testing.T) {
	e := newCC(t)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/termos/uso", "", nil).Code)
	assert.Len(t, listaCC(t, e.do("GET", "/api/v1/planos", "", nil)), 4, "planos padrao publicos")

	r := registrar(e.env, "tec.novo@granjex.dev", "tecnico", nil)
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	assert.Equal(t, "tecnico", r.data(t)["usuario"].(map[string]interface{})["tipo"])

	r = registrar(e.env, "adm.falso@granjex.dev", "admin", nil)
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code, "admin nunca nasce no cadastro publico")

	r = e.do("POST", "/api/v1/auth/register", "", map[string]interface{}{"nome": "Sem Termo", "email": "sem.termo@granjex.dev",
		"telefone": "49999990000", "senha": "senha-forte-123", "aceite_privacidade_versao": privacidade.VersaoAviso})
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code)

	r = registrar(e.env, "prod.novo@granjex.dev", "", nil)
	require.Equal(t, http.StatusCreated, r.Code)
	var u model.Usuario
	require.NoError(t, e.db.First(&u, "email = ?", "prod.novo@granjex.dev").Error)
	var aceites, assin int64
	e.db.Raw(`SELECT count(*) FROM aceites_termos WHERE usuario_id = ? AND documento IN ('termo_uso','aviso_privacidade')`, u.ID).Scan(&aceites)
	e.db.Raw(`SELECT count(*) FROM assinaturas WHERE usuario_id = ? AND status = 'trial'`, u.ID).Scan(&assin)
	assert.EqualValues(t, 2, aceites, "aceite do termo e do aviso com prova")
	assert.EqualValues(t, 1, assin, "produtor nasce em teste")

	tok := e.loginToken("prod.novo@granjex.dev", "senha-forte-123")
	st := e.doBearer("GET", "/api/v1/conta/plano", tok, nil)
	require.Equal(t, http.StatusOK, st.Code)
	assert.Equal(t, "trial", st.data(t)["situacao"])
	assert.Equal(t, true, st.data(t)["escrita_liberada"])
}

// D81, D82: tecnico cria o cooperado, administra antes do aceite e mantem a
// gestao depois; o produtor ativa pelo convite e pode reduzir ou revogar.
func TestCooperado_ConviteEPosse(t *testing.T) {
	e := newCC(t)
	corpo := map[string]interface{}{
		"produtor": map[string]interface{}{"nome": "Ana Cooperada", "email": "Ana.Cooperada@granjex.dev", "telefone": "(49) 98888-7777"},
		"granja":   map[string]interface{}{"nome": "Granja Nova Esperança", "cidade": "Chapecó", "estado": "sc"},
		"galpoes":  []map[string]interface{}{{"nome": "Galpão A", "capacidade": 20000}, {"nome": "Galpão B"}},
	}
	r := e.do("POST", "/api/v1/tecnico/cooperados", atorTania, corpo)
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code, "sem a declaracao de autorizacao do produtor")

	corpo["declaracao_autorizacao"] = true
	r = e.do("POST", "/api/v1/tecnico/cooperados", atorTania, corpo)
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	conv := r.data(t)["convite"].(map[string]interface{})
	coop := r.data(t)["cooperado"].(map[string]interface{})
	link := conv["link"].(string)
	assert.Contains(t, link, "/#/convite/")
	assert.Contains(t, conv["whatsapp_url"], "https://wa.me/5549988887777?text=")
	assert.Equal(t, true, conv["email_enviado"])
	assert.Equal(t, "convidado", coop["situacao"])
	assert.EqualValues(t, 2, coop["galpoes_total"])
	assert.Contains(t, strings.Join(e.mail.envio, ","), "ana.cooperada@granjex.dev|Convite para o Granjex")
	pid := coop["produtor_id"].(string)
	granjaID := coop["granjas"].([]interface{})[0].(map[string]interface{})["id"].(string)

	r = e.do("POST", "/api/v1/tecnico/cooperados", atorTania, corpo)
	assert.Equal(t, http.StatusConflict, r.Code, "e-mail repetido")

	// Antes do aceite: o tecnico escreve e administra.
	assert.Equal(t, http.StatusCreated, e.do("POST", "/api/v1/galpaos", atorTania, map[string]interface{}{"granja_id": granjaID, "nome": "Galpão C"}).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/granjas/"+granjaID+"/colaboradores", atorTania, nil).Code)
	// O convidado nao entra com senha nem pede redefinicao.
	assert.Equal(t, http.StatusUnauthorized, e.login("ana.cooperada@granjex.dev", "qualquer-senha").Code)

	token := link[strings.LastIndex(link, "/")+1:]
	r = e.do("GET", "/api/v1/convites/"+token, "", nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, "Tânia Técnica", r.data(t)["tecnico_nome"])
	assert.Len(t, r.data(t)["granjas"], 1)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/convites/token-que-nao-existe-0000000", "", nil).Code)

	aceite := map[string]interface{}{"senha": "curta", "aceite_privacidade_versao": privacidade.VersaoAviso, "aceite_termo_uso_versao": privacidade.VersaoTermoUso}
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/convites/"+token+"/aceitar", "", aceite).Code)
	aceite["senha"] = "Minha@Senha2026"
	aceite["aceite_termo_uso_versao"] = "1999-01-01"
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/convites/"+token+"/aceitar", "", aceite).Code)
	aceite["aceite_termo_uso_versao"] = privacidade.VersaoTermoUso
	r = e.do("POST", "/api/v1/convites/"+token+"/aceitar", "", aceite)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.NotEmpty(t, r.data(t)["access_token"])
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/convites/"+token, "", nil).Code, "convite e de uso unico")
	prodTok := e.loginToken("ana.cooperada@granjex.dev", "Minha@Senha2026")

	// Depois do aceite: o produtor e o dono; o tecnico escreve mas nao administra.
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/granjas/"+granjaID+"/colaboradores", atorTania, nil).Code)
	assert.Equal(t, http.StatusCreated, e.do("POST", "/api/v1/galpaos", atorTania, map[string]interface{}{"granja_id": granjaID, "nome": "Galpão D"}).Code)
	assert.Equal(t, http.StatusOK, e.doBearer("GET", "/api/v1/granjas/"+granjaID+"/colaboradores", prodTok, nil).Code)

	tecs := listaCC(t, e.doBearer("GET", "/api/v1/conta/tecnicos", prodTok, nil))
	require.Len(t, tecs, 1)
	assert.Equal(t, "gestao", tecs[0].(map[string]interface{})["acesso"])
	tid := s(e.id(seed.Tecnica))
	r = e.doBearer("PATCH", "/api/v1/conta/tecnicos/"+tid, prodTok, map[string]string{"acesso": "leitura"})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/galpaos", atorTania, map[string]interface{}{"granja_id": granjaID, "nome": "Galpão E"}).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/granjas/"+granjaID, atorTania, nil).Code, "leitura continua")
	require.Equal(t, http.StatusNoContent, e.doBearer("DELETE", "/api/v1/conta/tecnicos/"+tid, prodTok, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/granjas/"+granjaID, atorTania, nil).Code, "revogado: nada")
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/tecnico/cooperados/"+pid+"/convite", atorTania, nil).Code)
}

// Autorizacao negativa: tecnico sem vinculo, produtor de outra conta, papel errado.
func TestCooperado_AuthzNegativa(t *testing.T) {
	e := newCC(t)
	lia := s(e.id(seed.Convidada))
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/tecnico/cooperados/"+lia+"/convite", atorTecX, nil).Code, "tecnico sem vinculo")
	assert.Equal(t, http.StatusNotFound, e.do("DELETE", "/api/v1/tecnico/cooperados/"+lia+"/convite", atorTecX, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/granjas/"+s(e.rc.GranjaLia), atorTecX, nil).Code)
	assert.Empty(t, listaCC(t, e.do("GET", "/api/v1/tecnico/cooperados", atorTecX, nil)))
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/tecnico/cooperados", atorA, nil).Code, "produtor nao usa a area do tecnico")
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/conta/tecnicos", atorTania, nil).Code, "tecnico nao gere acessos de produtor")
	assert.Equal(t, http.StatusNotFound, e.do("PATCH", "/api/v1/conta/tecnicos/"+s(e.id(seed.Tecnica)), atorA, map[string]string{"acesso": "gestao"}).Code,
		"produtor de outra conta nao mexe no vinculo alheio")
	// Tecnico de leitura (vinculado pelo admin) continua sem escrever.
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/galpaos", atorTec, map[string]interface{}{"granja_id": s(e.seed.GranjaA), "nome": "X"}).Code)

	r := e.do("POST", "/api/v1/tecnico/cooperados/"+lia+"/convite", atorTania, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	require.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/convites/"+seed.ConviteLiaToken, "", nil).Code, "reenvio invalida o link anterior")
	assert.Equal(t, http.StatusConflict, e.do("POST", "/api/v1/tecnico/cooperados/"+s(e.id(seed.Cooperado))+"/convite", atorTania, nil).Code, "ja ativo")
}

// D89: a faixa de galpoes e aplicada no backend, com convite ao upgrade.
func TestLimiteGalpoes_UpgradeDowngrade(t *testing.T) {
	e := newCC(t)
	var ate2, ate5 cobranca.Plano
	require.NoError(t, e.db.First(&ate2, "codigo = 'ate-2'").Error)
	require.NoError(t, e.db.First(&ate5, "codigo = 'ate-5'").Error)
	require.Equal(t, http.StatusCreated, registrar(e.env, "limite@granjex.dev", "produtor", map[string]interface{}{"plano_id": ate2.ID}).Code)
	tok := e.loginToken("limite@granjex.dev", "senha-forte-123")
	r := e.doBearer("POST", "/api/v1/granjas", tok, map[string]string{"nome": "Granja Limite"})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	gid := r.data(t)["id"].(string)
	for _, n := range []string{"G1", "G2"} {
		require.Equal(t, http.StatusCreated, e.doBearer("POST", "/api/v1/galpaos", tok, map[string]string{"granja_id": gid, "nome": n}).Code)
	}
	r = e.doBearer("POST", "/api/v1/galpaos", tok, map[string]string{"granja_id": gid, "nome": "G3"})
	require.Equal(t, http.StatusPaymentRequired, r.Code, string(r.Body))
	assert.Equal(t, "LIMITE_GALPOES", r.errCode(t))
	det := r.json(t)["error"].(map[string]interface{})["details"].(map[string]interface{})
	assert.EqualValues(t, 2, det["limite"])
	assert.Equal(t, "ate-5", det["plano_sugerido"].(map[string]interface{})["codigo"])
	assert.Contains(t, r.json(t)["error"].(map[string]interface{})["message"], "R$ 99,90")

	r = e.doBearer("PATCH", "/api/v1/conta/plano", tok, map[string]interface{}{"plano_id": ate5.ID})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.EqualValues(t, 5, r.data(t)["limite_galpoes"])
	require.Equal(t, http.StatusCreated, e.doBearer("POST", "/api/v1/galpaos", tok, map[string]string{"granja_id": gid, "nome": "G3"}).Code)

	r = e.doBearer("PATCH", "/api/v1/conta/plano", tok, map[string]interface{}{"plano_id": ate2.ID})
	assert.Equal(t, http.StatusConflict, r.Code)
	assert.Equal(t, "PLANO_INSUFICIENTE", r.errCode(t))

	// Assinar durante o teste: a primeira fatura vence depois do teste (dias preservados).
	r = e.doBearer("POST", "/api/v1/conta/plano/assinar", tok, map[string]interface{}{"plano_id": ate5.ID, "forma_pagamento": "pix"})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, "ativa", r.data(t)["situacao"])
	fat := r.data(t)["fatura_em_aberto"].(map[string]interface{})
	assert.EqualValues(t, 9990, fat["valor_centavos"])
	assert.Contains(t, fat["pix_copia_cola"], "GRANJEX SANDBOX", "cobranca criada no gateway")
	trial := e.srv.cobranca.Hoje().AddDate(0, 0, ate2.TrialDias+1).Format("2006-01-02")
	assert.Equal(t, trial, fat["vencimento"])
	assert.Equal(t, http.StatusConflict, e.doBearer("POST", "/api/v1/conta/plano/assinar", tok, map[string]interface{}{"plano_id": ate5.ID, "forma_pagamento": "pix"}).Code)

	// Ciclo: periodo vencido gera a fatura seguinte (recorrencia do Granjex).
	require.NoError(t, e.db.Exec(`UPDATE assinaturas SET periodo_fim = ? WHERE usuario_id = (SELECT id FROM usuarios WHERE email = 'limite@granjex.dev')`,
		e.srv.cobranca.Hoje().AddDate(0, 0, -1)).Error)
	n, err := e.srv.cobranca.Ciclo(context.Background())
	require.NoError(t, err)
	assert.Equal(t, 1, n)
	assert.Len(t, listaCC(t, e.doBearer("GET", "/api/v1/conta/faturas", tok, nil)), 2)

	r = e.doBearer("POST", "/api/v1/conta/plano/cancelar", tok, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, "cancelada", r.data(t)["assinatura"].(map[string]interface{})["status"])
}

// D88, D97, D99: inadimplencia bloqueia so escrita; o webhook libera de novo
// de forma idempotente.
func TestInadimplencia_BloqueiaSoEscrita(t *testing.T) {
	e := newCC(t)
	st := e.do("GET", "/api/v1/conta/plano", atorBeto, nil)
	require.Equal(t, http.StatusOK, st.Code)
	assert.Equal(t, "bloqueada", st.data(t)["situacao"])
	assert.Equal(t, false, st.data(t)["escrita_liberada"])
	assert.Contains(t, st.data(t)["aviso"], "consulta e exportação")

	var galpao uuid.UUID
	require.NoError(t, e.db.Raw(`SELECT id FROM galpaos WHERE granja_id = ?`, e.rc.GranjaBeto).Row().Scan(&galpao))
	lote := map[string]interface{}{"galpao_id": galpao, "data_alojamento": time.Now().Format("2006-01-02"), "data_prevista_abate": time.Now().AddDate(0, 0, 42).Format("2006-01-02"), "quantidade": 1000, "linhagem": "Cobb 500", "tipo": "Misto"}
	r := e.do("POST", "/api/v1/lotes", atorBeto, lote)
	require.Equal(t, http.StatusPaymentRequired, r.Code, string(r.Body))
	assert.Equal(t, "ESCRITA_BLOQUEADA", r.errCode(t))
	assert.Equal(t, http.StatusPaymentRequired, e.do("POST", "/api/v1/granjas", atorBeto, map[string]string{"nome": "Outra"}).Code)
	assert.Equal(t, http.StatusPaymentRequired, e.do("POST", "/api/v1/galpaos", atorBeto, map[string]interface{}{"granja_id": e.rc.GranjaBeto, "nome": "G2"}).Code)

	// Leitura e exportacao sempre livres.
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/granjas/"+s(e.rc.GranjaBeto), atorBeto, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/granjas", atorBeto, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/auth/account/export", atorBeto, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/sync/pull", atorBeto, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/conta/faturas", atorBeto, nil).Code)

	// Sync: a operacao fica "blocked" (o aparelho guarda e reenvia depois).
	op := map[string]interface{}{"op_id": uuid.New(), "entity": "lote", "action": "upsert", "id": uuid.New(), "payload": lote}
	r = e.do("POST", "/api/v1/sync/push", atorBeto, map[string]interface{}{"device_id": uuid.New().String(), "ops": []interface{}{op}})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	res := r.data(t)["results"].([]interface{})[0].(map[string]interface{})
	assert.Equal(t, "blocked", res["status"])
	assert.Equal(t, "ESCRITA_BLOQUEADA", res["error"].(map[string]interface{})["code"])

	// Webhook: token errado, gateway desconhecido, depois o pagamento.
	var cob string
	require.NoError(t, e.db.Raw(`SELECT gateway_cobranca_id FROM faturas WHERE id = ?`, e.rc.FaturaBeto).Scan(&cob).Error)
	body := `{"id":"evt_beto_1","event":"PAYMENT_RECEIVED","payment":{"id":"` + cob + `","paymentDate":"` + time.Now().Format("2006-01-02") + `"}}`
	assert.Equal(t, http.StatusUnauthorized, e.webhook("errado", body).Code)
	assert.Equal(t, http.StatusUnauthorized, e.webhook("", body).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/cobranca/webhooks/asaas", "", map[string]string{}).Code)
	r = e.webhook(tokenWebhookTeste, body)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, false, r.data(t)["duplicado"])
	r = e.webhook(tokenWebhookTeste, body)
	assert.Equal(t, true, r.data(t)["duplicado"], "reenvio do mesmo evento nao faz nada")
	var eventos int64
	e.db.Raw(`SELECT count(*) FROM gateway_eventos WHERE evento_id = 'evt_beto_1'`).Scan(&eventos)
	assert.EqualValues(t, 1, eventos)

	st = e.do("GET", "/api/v1/conta/plano", atorBeto, nil)
	assert.Equal(t, "ativa", st.data(t)["situacao"])
	r = e.do("POST", "/api/v1/sync/push", atorBeto, map[string]interface{}{"device_id": uuid.New().String(), "ops": []interface{}{op}})
	res = r.data(t)["results"].([]interface{})[0].(map[string]interface{})
	assert.NotEqual(t, "blocked", res["status"], "regularizado: a mesma operacao passa da cobranca")
	assert.NotEqual(t, http.StatusPaymentRequired, e.do("POST", "/api/v1/lotes", atorBeto, lote).Code)
}

// D86: patrocinio da organizacao com faixa pelo total e fatura consolidada.
func TestPatrocinio_Organizacao(t *testing.T) {
	e := newCC(t)
	org := s(e.rc.Organizacao)
	r := e.do("GET", "/api/v1/organizacoes/"+org+"/patrocinios", atorOlga, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Len(t, r.data(t)["patrocinados"], 1)
	assert.Equal(t, "ate-5", r.data(t)["plano"].(map[string]interface{})["codigo"])

	st := e.do("GET", "/api/v1/conta/plano", atorRui, nil)
	assert.Equal(t, "patrocinada", st.data(t)["situacao"])
	assert.Equal(t, seed.OrgNome, st.data(t)["patrocinio"].(map[string]interface{})["patrocinador_nome"])
	assert.Nil(t, st.data(t)["limite_galpoes"], "patrocinado nao tem teto proprio")
	for _, n := range []string{"G4", "G5", "G6"} {
		require.Equal(t, http.StatusCreated, e.do("POST", "/api/v1/galpaos", atorRui, map[string]interface{}{"granja_id": e.rc.GranjaRui, "nome": n}).Code)
	}

	// Patrocina tambem a Lia (membro produtor): 6 + 2 = 8 galpoes -> faixa ate-15.
	lia := e.id(seed.Convidada)
	r = e.do("POST", "/api/v1/organizacoes/"+org+"/patrocinios", atorOlga, map[string]interface{}{"produtor_ids": []uuid.UUID{lia}})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.EqualValues(t, 8, r.data(t)["galpoes_patrocinados"])
	assert.Equal(t, "ate-15", r.data(t)["plano"].(map[string]interface{})["codigo"])
	fat := r.data(t)["fatura_em_aberto"].(map[string]interface{})
	assert.EqualValues(t, 19990, fat["valor_centavos"], "fatura do periodo refeita com a nova faixa")
	assert.Len(t, fat["itens"], 3, "um item da faixa + um por cooperado")

	// Encerrar o patrocinio do Rui: dados ficam, carencia para assinar.
	r = e.do("DELETE", "/api/v1/organizacoes/"+org+"/patrocinios/"+s(e.id(seed.Cooperado)), atorOlga, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	st = e.do("GET", "/api/v1/conta/plano", atorRui, nil)
	assert.Equal(t, "carencia", st.data(t)["situacao"])
	assert.Equal(t, true, st.data(t)["escrita_liberada"])
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/granjas/"+s(e.rc.GranjaRui), atorRui, nil).Code)

	// Negativos: nao membro, membro sem gestao, produtor fora da organizacao.
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/organizacoes/"+org+"/patrocinios", atorOlga,
		map[string]interface{}{"produtor_ids": []uuid.UUID{e.seed.Usuarios[seed.Produtor2.Email]}}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/organizacoes/"+org+"/patrocinios", atorTania,
		map[string]interface{}{"produtor_ids": []uuid.UUID{lia}}).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/organizacoes/"+org+"/patrocinios", atorTania, nil).Code, "membro le")
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/organizacoes/"+org+"/patrocinios", atorA, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/organizacoes/"+org+"/faturas", atorA, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/organizacoes/"+org+"/faturas", atorTania, nil).Code)
	assert.Len(t, listaCC(t, e.do("GET", "/api/v1/organizacoes/"+org+"/faturas", atorOlga, nil)), 1, "faturas refeitas (canceladas) nao aparecem")
}

// D84: organizacoes, membros e isolamento entre organizacoes.
func TestOrganizacao_MembrosEIsolamento(t *testing.T) {
	e := newCC(t)
	org := s(e.rc.Organizacao)
	p := e.do("GET", "/api/v1/auth/profile", atorOlga, nil)
	orgs := p.data(t)["organizacoes"].([]interface{})
	require.Len(t, orgs, 1)
	assert.Equal(t, "gestor", orgs[0].(map[string]interface{})["papel"])

	r := e.do("POST", "/api/v1/admin/organizacoes", atorAdmin, map[string]interface{}{"nome": "Integradora Sul", "tipo": "integradora", "gestor_email": "ninguem@granjex.dev"})
	assert.Equal(t, http.StatusNotFound, r.Code)
	assert.Equal(t, "USUARIO_NAO_ENCONTRADO", r.errCode(t))
	r = e.do("POST", "/api/v1/admin/organizacoes", atorAdmin, map[string]interface{}{"nome": "Integradora Sul", "tipo": "integradora",
		"cpf_cnpj": "11.222.333/0001-81", "gestor_email": seed.Produtor2.Email})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	org2 := r.data(t)["id"].(string)
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/admin/organizacoes", atorOlga, map[string]interface{}{"nome": "X"}).Code)

	// Org alheia: a gestora da org 2 nao ve nem mexe na org 1, e vice-versa.
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/organizacoes/"+org, atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/organizacoes/"+org+"/membros", atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/organizacoes/"+org+"/membros", atorB, map[string]string{"email": seed.Produtor1.Email, "papel": "produtor"}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("DELETE", "/api/v1/organizacoes/"+org+"/membros/"+s(e.id(seed.Cooperado)), atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/organizacoes/"+org2+"/membros", atorOlga, nil).Code)

	// Membros: papel conforme o tipo da conta; ultimo gestor protegido.
	r = e.do("POST", "/api/v1/organizacoes/"+org+"/membros", atorOlga, map[string]string{"email": seed.Produtor1.Email, "papel": "tecnico"})
	assert.Equal(t, "PAPEL_INVALIDO", r.errCode(t))
	r = e.do("POST", "/api/v1/organizacoes/"+org+"/membros", atorOlga, map[string]string{"email": seed.Produtor1.Email, "papel": "produtor"})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/organizacoes/"+org+"/membros", atorTania, map[string]string{"email": seed.Produtor2.Email, "papel": "produtor"}).Code)
	r = e.do("DELETE", "/api/v1/organizacoes/"+org+"/membros/"+s(e.id(seed.Gestora)), atorOlga, nil)
	assert.Equal(t, "ULTIMO_GESTOR", r.errCode(t))
	r = e.do("PATCH", "/api/v1/organizacoes/"+org+"/membros/"+s(e.id(seed.Gestora)), atorOlga, map[string]string{"papel": "tecnico"})
	assert.Equal(t, "ULTIMO_GESTOR", r.errCode(t))
	// Membro nao recebe acesso aos dados das granjas (minimizacao).
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/granjas/"+s(e.rc.GranjaRui), atorOlga, nil).Code)
	// Remover produtor patrocinado encerra o patrocinio com carencia.
	require.Equal(t, http.StatusNoContent, e.do("DELETE", "/api/v1/organizacoes/"+org+"/membros/"+s(e.id(seed.Cooperado)), atorOlga, nil).Code)
	assert.Equal(t, "carencia", e.do("GET", "/api/v1/conta/plano", atorRui, nil).data(t)["situacao"])
}

// Patrocinio pelo tecnico e acesso as faturas.
func TestPatrocinio_TecnicoEFaturas(t *testing.T) {
	e := newCC(t)
	lia, rui := e.id(seed.Convidada), e.id(seed.Cooperado)
	r := e.do("POST", "/api/v1/tecnico/patrocinios", atorTania, map[string]interface{}{"produtor_ids": []uuid.UUID{e.seed.Usuarios[seed.Produtor1.Email]}})
	assert.Equal(t, http.StatusNotFound, r.Code, "produtor sem vinculo com a tecnica")
	r = e.do("POST", "/api/v1/tecnico/patrocinios", atorTania, map[string]interface{}{"produtor_ids": []uuid.UUID{rui}})
	assert.Equal(t, http.StatusConflict, r.Code)
	assert.Equal(t, "JA_PATROCINADO", r.errCode(t))
	r = e.do("POST", "/api/v1/tecnico/patrocinios", atorTania, map[string]interface{}{"produtor_ids": []uuid.UUID{lia}})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, "ate-2", r.data(t)["plano"].(map[string]interface{})["codigo"])
	fat := r.data(t)["fatura_em_aberto"].(map[string]interface{})
	fid := fat["id"].(string)
	assert.Equal(t, "Tânia Técnica", fat["pagador_nome"])

	coops := listaCC(t, e.do("GET", "/api/v1/tecnico/cooperados", atorTania, nil))
	require.Len(t, coops, 2)
	for _, c := range coops {
		m := c.(map[string]interface{})
		pt := m["patrocinio"].(map[string]interface{})
		if m["produtor_id"] == s(lia) {
			assert.Equal(t, true, pt["meu"])
			assert.NotNil(t, m["convite"])
		} else {
			assert.Equal(t, false, pt["meu"])
		}
	}

	// Faturas: pagador, admin; outros 404.
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/faturas/"+fid, atorTania, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", "/api/v1/faturas/"+fid, atorAdmin, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/faturas/"+fid, atorA, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/faturas/"+fid, atorTecX, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/faturas/"+s(e.rc.FaturaBeto), atorRui, nil).Code)
	pdf := e.do("GET", "/api/v1/faturas/"+s(e.rc.FaturaBeto)+"/pdf", atorBeto, nil)
	require.Equal(t, http.StatusOK, pdf.Code)
	assert.True(t, strings.HasPrefix(string(pdf.Body), "%PDF"))
	r = e.do("POST", "/api/v1/faturas/"+s(e.rc.FaturaBeto)+"/segunda-via", atorBeto, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, http.StatusConflict, e.do("POST", "/api/v1/faturas/"+s(e.rc.FaturaJoao)+"/segunda-via", atorA, nil).Code, "fatura paga")

	r = e.do("DELETE", "/api/v1/tecnico/patrocinios/"+s(lia), atorTania, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Empty(t, r.data(t)["patrocinados"])
	assert.Equal(t, http.StatusNotFound, e.do("DELETE", "/api/v1/tecnico/patrocinios/"+s(lia), atorTania, nil).Code)
}

// Admin: planos, parametros e assinaturas.
func TestAdmin_PlanosParametrosAssinaturas(t *testing.T) {
	e := newCC(t)
	assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/admin/planos", atorOlga, nil).Code)
	r := e.do("POST", "/api/v1/admin/planos", atorAdmin, map[string]interface{}{"codigo": "ate-40", "nome": "Até 40 galpões", "max_galpoes": 40, "preco_centavos": 29990, "trial_dias": 30, "ordem": 35})
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	pid := r.data(t)["id"].(string)
	assert.Equal(t, http.StatusConflict, e.do("POST", "/api/v1/admin/planos", atorAdmin, map[string]interface{}{"codigo": "ate-40", "nome": "Dup", "preco_centavos": 1}).Code)
	r = e.do("PATCH", "/api/v1/admin/planos/"+pid, atorAdmin, map[string]interface{}{"max_galpoes": nil, "ativo": false})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Nil(t, r.data(t)["max_galpoes"])
	assert.Len(t, listaCC(t, e.do("GET", "/api/v1/planos", "", nil)), 4, "inativo some da lista publica")
	assert.Len(t, listaCC(t, e.do("GET", "/api/v1/admin/planos", atorAdmin, nil)), 5)

	as := listaCC(t, e.do("GET", "/api/v1/admin/assinaturas?q=beto", atorAdmin, nil))
	require.Len(t, as, 1)
	assert.Equal(t, "bloqueada", as[0].(map[string]interface{})["situacao"])

	r = e.do("PATCH", "/api/v1/admin/cobranca/parametros", atorAdmin, map[string]interface{}{"carencia_inadimplencia_dias": 30})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, "fake", r.data(t)["gateway"])
	st := e.do("GET", "/api/v1/conta/plano", atorBeto, nil)
	assert.Equal(t, "aviso_pagamento", st.data(t)["situacao"], "carencia maior libera a escrita")
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PATCH", "/api/v1/admin/cobranca/parametros", atorAdmin, map[string]interface{}{"dias_vencimento": 99}).Code)
}
