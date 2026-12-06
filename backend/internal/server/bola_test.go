package server

import (
	"fmt"
	"net/http"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Testes BOLA/IDOR com Postgres real e o roteador de producao (QA-004).
// Cobrem cada grupo de rotas: produtor A x recursos de B, tecnico sem vinculo,
// tecnico vinculado e visualizador tentando escrever.

type rota struct {
	method string
	path   string // %s = ID do recurso (lote, granja ou galpao)
	acao   string // read | write | chat | manage
}

// rotasLote: todas as rotas /lotes/:id registradas em routes.go.
var rotasLote = []rota{
	{"GET", "/api/v1/lotes/%s/predicao-peso", "read"},
	{"GET", "/api/v1/lotes/%s/anomalias", "read"},
	{"GET", "/api/v1/lotes/%s", "read"},
	{"PATCH", "/api/v1/lotes/%s/finalizar", "write"},
	{"GET", "/api/v1/lotes/%s/indicadores", "read"},
	{"GET", "/api/v1/lotes/%s/pesagens", "read"},
	{"POST", "/api/v1/lotes/%s/pesagens", "write"},
	{"GET", "/api/v1/lotes/%s/mortalidades", "read"},
	{"POST", "/api/v1/lotes/%s/mortalidades", "write"},
	{"GET", "/api/v1/lotes/%s/feed_receipts", "read"},
	{"POST", "/api/v1/lotes/%s/feed_receipts", "write"},
	{"GET", "/api/v1/lotes/%s/feed_consumptions", "read"},
	{"POST", "/api/v1/lotes/%s/feed_consumptions", "write"},
	{"GET", "/api/v1/lotes/%s/racao/saldo", "read"},
	{"GET", "/api/v1/lotes/%s/water_consumptions", "read"},
	{"POST", "/api/v1/lotes/%s/water_consumptions", "write"},
	{"GET", "/api/v1/lotes/%s/ambiencia", "read"},
	{"POST", "/api/v1/lotes/%s/ambiencia", "write"},
	{"GET", "/api/v1/lotes/%s/checklists", "read"},
	{"POST", "/api/v1/lotes/%s/checklists", "write"},
	{"PATCH", "/api/v1/lotes/%s/checklists/2026-01-01", "write"},
	{"GET", "/api/v1/lotes/%s/mensagens", "read"},
	{"POST", "/api/v1/lotes/%s/mensagens", "chat"},
	{"POST", "/api/v1/lotes/%s/visitas", "chat"},
	{"GET", "/api/v1/lotes/%s/alertas", "read"},
	{"GET", "/api/v1/lotes/%s/alertas/historico", "read"}, // P2-A
	{"GET", "/api/v1/lotes/%s/whatsapp_recipients", "read"},
	{"POST", "/api/v1/lotes/%s/whatsapp_recipients", "write"},
	{"DELETE", "/api/v1/lotes/%s/whatsapp_recipients/00000000-0000-0000-0000-000000000000", "write"},
	{"POST", "/api/v1/lotes/%s/whatsapp_recipients/00000000-0000-0000-0000-000000000000/convite", "write"},
	{"GET", "/api/v1/lotes/%s/whatsapp/previa?tipo=pesagem", "read"},
	{"POST", "/api/v1/lotes/%s/whatsapp/compartilhamentos", "write"},
	{"POST", "/api/v1/lotes/%s/whatsapp/envios", "write"},
	{"GET", "/api/v1/lotes/%s/whatsapp/historico", "read"},
	{"GET", "/api/v1/lotes/%s/vacinacoes", "read"},
	{"POST", "/api/v1/lotes/%s/vacinacoes", "write"},
	{"GET", "/api/v1/lotes/%s/medicamentos", "read"},
	{"POST", "/api/v1/lotes/%s/medicamentos", "write"},
	{"GET", "/api/v1/lotes/%s/gta", "read"},
	{"GET", "/api/v1/lotes/%s/rastreabilidade", "read"},
	{"GET", "/api/v1/lotes/%s/custos", "read"},
	{"POST", "/api/v1/lotes/%s/custos", "write"},
	{"DELETE", "/api/v1/lotes/%s/custos/00000000-0000-0000-0000-000000000000", "write"},
	{"POST", "/api/v1/lotes/%s/remuneracao", "write"},
	{"GET", "/api/v1/lotes/%s/financeiro/resumo", "read"},
	{"GET", "/api/v1/lotes/%s/financeiro/relatorio", "read"},
	{"GET", "/api/v1/lotes/%s/relatorio/fechamento", "read"},
	{"GET", "/api/v1/lotes/%s/relatorio/comparativo", "read"},
	{"GET", "/api/v1/lotes/%s/relatorio/pesagens", "read"},
	{"GET", "/api/v1/lotes/%s/relatorio/mortalidade", "read"},
	{"GET", "/api/v1/lotes/%s/relatorio/conversao", "read"},
	{"GET", "/api/v1/lotes/%s/relatorio/consumo", "read"},
	{"GET", "/api/v1/lotes/%s/exportar/csv", "read"},
	{"POST", "/api/v1/lotes/%s/ia/consultar", "chat"},
	{"POST", "/api/v1/lotes/%s/ia/analisar", "chat"},
	{"GET", "/api/v1/lotes/%s/ia/historico", "read"},
	{"GET", "/api/v1/lotes/%s/ia/status", "read"},
	{"GET", "/api/v1/lotes/%s/rastreabilidade/completa", "read"},
	{"GET", "/api/v1/lotes/%s/rastreabilidade/verificar", "read"},
	{"GET", "/api/v1/lotes/%s/rastreabilidade/certificado", "read"},
	{"POST", "/api/v1/lotes/%s/gta", "write"},
	{"GET", "/api/v1/lotes/%s/vacinas-programadas", "read"},
	{"POST", "/api/v1/lotes/%s/vacinas-programadas", "write"},
	{"PATCH", "/api/v1/lotes/%s/vacinas-programadas/00000000-0000-0000-0000-000000000000/cancelar", "write"},
}

var rotasGranja = []rota{
	{"GET", "/api/v1/granjas/%s", "read"},
	{"GET", "/api/v1/granjas/%s/colaboradores", "manage"},
	{"POST", "/api/v1/granjas/%s/colaboradores", "manage"},
	{"DELETE", "/api/v1/granjas/%s/colaboradores/00000000-0000-0000-0000-000000000000", "manage"},
	{"GET", "/api/v1/granjas/%s/visitantes", "read"},
	{"POST", "/api/v1/granjas/%s/visitantes", "write"},
	{"GET", "/api/v1/granjas/%s/biosseguranca", "read"},
	{"POST", "/api/v1/granjas/%s/biosseguranca", "write"},
	{"PATCH", "/api/v1/granjas/%s/visitantes/00000000-0000-0000-0000-000000000000/saida", "write"},
}

var rotasGalpao = []rota{
	{"GET", "/api/v1/galpoes/%s/iot/readings", "read"},
	{"GET", "/api/v1/galpoes/%s/iot/latest", "read"},
	{"GET", "/api/v1/galpoes/%s/iot/historico?from=2026-01-01T00:00:00&to=2026-01-02T00:00:00", "read"},
	{"GET", "/api/v1/galpoes/%s/clima/previsao", "read"},
	{"GET", "/api/v1/galpoes/%s/clima/alertas", "read"},
}

// permitido indica se o ator pode executar a acao no recurso do produtor A.
func permitido(ator, acao string) bool {
	switch ator {
	case atorA:
		return true
	case atorTec:
		return acao == "read" || acao == "chat"
	case atorVis:
		return acao == "read"
	default: // atorB, atorTecX, atorAdmin
		return false
	}
}

// esperado: sem leitura -> 404; le mas nao pode a acao -> 403; permitido ->
// qualquer status que nao seja a negacao do authz.
func checaRota(t *testing.T, e *env, r rota, id, ator string) {
	t.Helper()
	path := fmt.Sprintf(r.path, id)
	res := e.do(r.method, path, ator, map[string]interface{}{})
	nome := fmt.Sprintf("%s %s como %s", r.method, r.path, ator)
	switch {
	case permitido(ator, r.acao):
		assert.NotEqual(t, http.StatusForbidden, res.Code, nome)
		if r.method == "GET" {
			assert.Less(t, res.Code, 300, "%s: leitura permitida deveria responder 2xx (%s)", nome, res.Body)
		}
	case permitido(ator, "read"):
		assert.Equal(t, http.StatusForbidden, res.Code, nome)
		assert.Equal(t, "FORBIDDEN", res.errCode(t), nome)
	default:
		assert.Equal(t, http.StatusNotFound, res.Code, nome)
	}
}

func TestBOLA_MatrizDeRotas(t *testing.T) {
	e := newEnv(t)
	atores := []string{atorB, atorTecX, atorAdmin, atorVis, atorTec, atorA}

	// Rotas de escrita do dono alteram dados; o dono e testado por ultimo
	// e o finalizar fica no lote finalizado (nao altera o lote ativo).
	for _, ator := range atores {
		for _, r := range rotasLote {
			id := s(e.seed.LoteAtivoA)
			if ator == atorA && r.method != "GET" {
				id = s(e.seed.LoteFinalA)
			}
			checaRota(t, e, r, id, ator)
		}
		for _, r := range rotasGranja {
			checaRota(t, e, r, s(e.seed.GranjaA), ator)
		}
		for _, r := range rotasGalpao {
			checaRota(t, e, r, s(e.seed.GalpaoA1), ator)
		}
	}
}

func TestBOLA_IDInvalidoNaRota(t *testing.T) {
	e := newEnv(t)
	res := e.do("GET", "/api/v1/lotes/nao-e-uuid", atorA, nil)
	assert.Equal(t, http.StatusBadRequest, res.Code)
	res = e.do("GET", "/api/v1/lotes/00000000-0000-0000-0000-00000000dead", atorA, nil)
	assert.Equal(t, http.StatusNotFound, res.Code)
}

// SEC-009: a pesagem de outro lote nao e lida pelo path do proprio lote.
func TestIDOR_PesagemDeOutroLote(t *testing.T) {
	e := newEnv(t)
	res := e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/pesagens/"+s(e.seed.PesagemB), atorA, nil)
	assert.Equal(t, http.StatusNotFound, res.Code)
	res = e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/pesagens/"+s(e.seed.PesagemA), atorA, nil)
	assert.Equal(t, http.StatusOK, res.Code)
}

// SEC-010 / GO-001: custo de outro produtor nao e apagado.
func TestIDOR_CustoDeOutroLote(t *testing.T) {
	e := newEnv(t)
	res := e.do("DELETE", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/custos/"+s(e.seed.CustoB), atorA, nil)
	assert.Equal(t, http.StatusNotFound, res.Code)
	var n int64
	e.db.Model(&model.CustoLote{}).Where("id = ?", e.seed.CustoB).Count(&n)
	assert.Equal(t, int64(1), n, "custo de B continua existindo")

	res = e.do("DELETE", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/custos/"+s(e.seed.CustoA), atorA, nil)
	assert.Equal(t, http.StatusOK, res.Code)
}

// WA-002 / SEC-011: destinatario de outro lote nao e apagado nem usado.
func TestIDOR_WhatsappDeOutroLote(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	res := e.do("DELETE", base+"/whatsapp_recipients/"+s(e.seed.RecipientB), atorA, nil)
	assert.Equal(t, http.StatusNotFound, res.Code)
	var n int64
	e.db.Model(&model.WhatsappRecipient{}).Where("id = ?", e.seed.RecipientB).Count(&n)
	assert.Equal(t, int64(1), n)

	res = e.do("POST", base+"/whatsapp/compartilhamentos", atorA, map[string]interface{}{
		"recipient_id": e.seed.RecipientB, "tipo_envio": "pesagem", "mensagem": "oi",
	})
	assert.Equal(t, http.StatusNotFound, res.Code)

	res = e.do("POST", base+"/whatsapp/compartilhamentos", atorA, map[string]interface{}{
		"recipient_id": e.seed.RecipientA, "tipo_envio": "pesagem", "mensagem": "oi", "pesagem_id": e.seed.PesagemB,
	})
	assert.Equal(t, http.StatusNotFound, res.Code, "pesagem de outro lote")

	res = e.do("POST", base+"/whatsapp/compartilhamentos", atorA, map[string]interface{}{
		"recipient_id": e.seed.RecipientA, "tipo_envio": "pesagem", "mensagem": "oi", "pesagem_id": e.seed.PesagemA,
	})
	assert.Equal(t, http.StatusCreated, res.Code, string(res.Body))

	res = e.do("DELETE", base+"/whatsapp_recipients/"+s(e.seed.RecipientA), atorA, nil)
	assert.Equal(t, http.StatusOK, res.Code, "apagar destinatario com historico nao da 500 (DB-005)")
}

// SEC-012: saida de visitante de outra granja.
func TestIDOR_VisitanteDeOutraGranja(t *testing.T) {
	e := newEnv(t)
	res := e.do("PATCH", "/api/v1/granjas/"+s(e.seed.GranjaA)+"/visitantes/"+s(e.seed.VisitanteB)+"/saida", atorA, nil)
	assert.Equal(t, http.StatusNotFound, res.Code)
	var v model.Visitante
	require.NoError(t, e.db.First(&v, "id = ?", e.seed.VisitanteB).Error)
	assert.Nil(t, v.DataSaida)

	res = e.do("PATCH", "/api/v1/granjas/"+s(e.seed.GranjaA)+"/visitantes/"+s(e.seed.VisitanteA)+"/saida", atorA, nil)
	assert.Equal(t, http.StatusOK, res.Code)
}

// SEC-025: marcar mensagem como lida exige acesso ao lote e nao vale para o remetente.
func TestMensagemLida(t *testing.T) {
	e := newEnv(t)
	path := "/api/v1/mensagens/" + s(e.seed.MensagemA) + "/lida"
	assert.Equal(t, http.StatusNotFound, e.do("PATCH", path, atorB, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("PATCH", path, atorTecX, nil).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PATCH", path, atorTec, nil).Code, "remetente")
	assert.Equal(t, http.StatusOK, e.do("PATCH", path, atorA, nil).Code)
}

// Recursos que vem no corpo: galpao_id (lote) e granja_id (galpao).
func TestBOLA_RecursoNoCorpo(t *testing.T) {
	e := newEnv(t)
	lote := map[string]interface{}{
		"galpao_id": e.seed.GalpaoB1, "data_alojamento": "2026-01-01", "data_prevista_abate": "2026-02-12",
		"quantidade": 1000, "tipo": "Misto",
	}
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/lotes", atorA, lote).Code)

	lote["galpao_id"] = e.seed.GalpaoA1
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/lotes", atorVis, lote).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/lotes", atorTec, lote).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/lotes", atorTecX, lote).Code)

	galpao := map[string]interface{}{"granja_id": e.seed.GranjaB, "nome": "Intruso"}
	assert.Equal(t, http.StatusNotFound, e.do("POST", "/api/v1/galpaos", atorA, galpao).Code)
	galpao["granja_id"] = e.seed.GranjaA
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/galpaos", atorVis, galpao).Code)
	res := e.do("POST", "/api/v1/galpaos", atorA, galpao)
	assert.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/galpaos", atorA, map[string]interface{}{"nome": "Sem granja"}).Code)
}

// Editor (colaborador) cria lote na granja de A; o lote pertence ao dono.
func TestEditorCriaLoteDoDono(t *testing.T) {
	e := newEnv(t)
	require.NoError(t, e.db.Create(&model.GranjaColaborador{
		GranjaID: e.seed.GranjaA, UsuarioID: e.seed.Usuarios["maria.produtora@egranja.dev"],
		Permissao: "editor", ConvidadoPor: e.seed.Usuarios["joao.produtor@egranja.dev"],
	}).Error)
	res := e.do("POST", "/api/v1/lotes", atorB, map[string]interface{}{
		"galpao_id": e.seed.GalpaoA1, "data_alojamento": "2026-01-01", "data_prevista_abate": "2026-02-12",
		"quantidade": 1000, "tipo": "Misto",
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, e.seed.Usuarios["joao.produtor@egranja.dev"].String(), res.data(t)["usuario_id"])
}

// Listagens respeitam o escopo (proprio + colaborado + tecnico vinculado).
func TestListagensComEscopo(t *testing.T) {
	e := newEnv(t)
	ids := func(ator string) []string {
		res := e.do("GET", "/api/v1/lotes?page_size=100", ator, nil)
		require.Equal(t, http.StatusOK, res.Code)
		var out []string
		for _, it := range res.json(t)["data"].([]interface{}) {
			out = append(out, it.(map[string]interface{})["id"].(string))
		}
		return out
	}
	assert.NotContains(t, ids(atorB), s(e.seed.LoteAtivoA))
	assert.Contains(t, ids(atorB), s(e.seed.LoteAtivoB))
	assert.Contains(t, ids(atorTec), s(e.seed.LoteAtivoA), "tecnico ve lotes do produtor vinculado")
	assert.NotContains(t, ids(atorTec), s(e.seed.LoteAtivoB))
	assert.Contains(t, ids(atorVis), s(e.seed.LoteAtivoA))
	assert.Empty(t, ids(atorTecX))

	res := e.do("GET", "/api/v1/granjas", atorTec, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Contains(t, string(res.Body), s(e.seed.GranjaA))
	assert.NotContains(t, string(res.Body), s(e.seed.GranjaB))
}

// SEC-001 / GO-002 / IOT-003: WebSocket por ticket de uso unico e com authz.
func TestWebSocket_TicketEAutorizacao(t *testing.T) {
	e := newEnv(t)
	ticket := func(ator string) string {
		res := e.do("POST", "/api/v1/ws/ticket", ator, nil)
		require.Equal(t, http.StatusCreated, res.Code)
		return res.data(t)["ticket"].(string)
	}
	ws := func(tk string) int {
		return e.do("GET", "/ws/lotes/"+s(e.seed.LoteAtivoA)+"?ticket="+tk, "", nil).Code
	}

	assert.Equal(t, http.StatusUnauthorized, ws(""), "sem ticket")
	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/ws/lotes/"+s(e.seed.LoteAtivoA)+"?token="+e.tokens[atorA], "", nil).Code,
		"JWT na URL nao e mais aceito")
	assert.Equal(t, http.StatusNotFound, ws(ticket(atorTecX)), "tecnico sem vinculo")
	assert.Equal(t, http.StatusNotFound, ws(ticket(atorB)))

	tk := ticket(atorTec)
	// O httptest nao faz upgrade: 400 do gorilla prova que o authz deixou passar.
	assert.Equal(t, http.StatusBadRequest, ws(tk), "tecnico vinculado passa no authz")
	assert.Equal(t, http.StatusUnauthorized, ws(tk), "ticket e de uso unico")

	assert.Equal(t, http.StatusUnauthorized, e.do("POST", "/api/v1/ws/ticket", "", nil).Code)
}

// SEC-002: alertas exigem vinculo do tecnico.
func TestAlertas_TecnicoPrecisaDeVinculo(t *testing.T) {
	e := newEnv(t)
	path := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/alertas"
	assert.Equal(t, http.StatusNotFound, e.do("GET", path, atorTecX, nil).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", path, atorTec, nil).Code)
}

// O detalhe do lote devolve o papel de quem pediu, para a UI esconder as acoes
// de escrita de quem so le.
func TestLoteGet_DevolvePermissao(t *testing.T) {
	e := newEnv(t)
	path := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	for ator, papel := range map[string]string{atorA: "proprietario", atorVis: "visualizador", atorTec: "tecnico"} {
		res := e.do("GET", path, ator, nil)
		require.Equal(t, http.StatusOK, res.Code, ator)
		assert.Equal(t, papel, res.data(t)["permissao"], ator)
	}
}
