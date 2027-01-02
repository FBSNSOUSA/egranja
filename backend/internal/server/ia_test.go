package server

import (
	"context"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func devIA(c *config.Config) {
	c.AppEnv = config.EnvDevelopment
	c.AIMaxCallsPerUserDay = 100
	c.AIAllowedPrivateHosts = []string{"127.0.0.1"}
}

// O assistente usa o registro: em dev o mock e o 1o provedor (D40).
func TestIA_AssistenteComMockEmDev(t *testing.T) {
	e := newEnv(t, devIA)
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/ia/"

	res := e.do("POST", base+"consultar", atorA, map[string]interface{}{"pergunta": "Como esta o desempenho do lote?"})
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	d := res.data(t)
	assert.Contains(t, d["resposta"], "provedor mock")
	assert.Equal(t, "Mock (desenvolvimento)", d["provedor"])
	assert.Equal(t, false, d["externo"])
	assert.NotEmpty(t, d["ressalva"])

	res = e.do("POST", base+"consultar", atorA, map[string]interface{}{"pergunta": "x"})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)

	// INT-019: a analise proativa e gravada (tipo 'analise') e cacheada.
	res = e.do("POST", base+"analisar", atorTec, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.Equal(t, false, res.data(t)["cache"])
	res = e.do("POST", base+"analisar", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Equal(t, true, res.data(t)["cache"], "2a analise sem registro novo vem do cache")
	var n int64
	e.db.Model(&model.IAInteracao{}).Where("lote_id = ? AND tipo = 'analise'", e.seed.LoteAtivoA).Count(&n)
	assert.Equal(t, int64(1), n)

	res = e.do("GET", base+"historico", atorVis, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Len(t, res.json(t)["data"], 2)

	res = e.do("GET", base+"status", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	st := res.data(t)
	assert.Equal(t, true, st["disponivel"])
	assert.Empty(t, st["provedores_externos"])
	assert.EqualValues(t, 1, st["usadas_hoje"])

	// LGPD: passado o prazo, o log de chamadas perde o vinculo com o usuario.
	e.srv.Retencao().Executar(context.Background(), time.Now().AddDate(2, 0, 0))
	var vinculados int64
	e.db.Table("ai_call_log").Where("usuario_id IS NOT NULL").Count(&vinculados)
	assert.Zero(t, vinculados)
	var total int64
	e.db.Table("ai_call_log").Count(&total)
	assert.Positive(t, total, "metricas de uso ficam")
}

// INT-003: limite diario por usuario tambem no /analisar, aplicado no roteador.
func TestIA_LimiteDiarioNoAnalisarENoConsultar(t *testing.T) {
	e := newEnv(t, devIA)
	res := e.do("PUT", "/api/v1/admin/ai/config", atorAdmin, map[string]interface{}{"limite_diario_usuario": 1})
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))

	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/ia/"
	require.Equal(t, http.StatusOK, e.do("POST", base+"analisar?forcar=true", atorA, nil).Code)
	res = e.do("POST", base+"analisar?forcar=true", atorA, nil)
	assert.Equal(t, http.StatusTooManyRequests, res.Code)
	assert.Equal(t, "IA_LIMITE_DIARIO", res.errCode(t))
	res = e.do("POST", base+"consultar", atorA, map[string]interface{}{"pergunta": "E agora?"})
	assert.Equal(t, http.StatusTooManyRequests, res.Code)
	assert.Equal(t, http.StatusOK, e.do("POST", base+"consultar", atorTec, map[string]interface{}{"pergunta": "E agora?"}).Code,
		"o limite e por usuario")
}

// Fora de dev nao ha mock nem provedor: IA indisponivel (503), nunca 500.
func TestIA_SemProvedor503ESemMockForaDeDev(t *testing.T) {
	e := newEnv(t)
	res := e.do("POST", "/api/v1/lotes/"+s(e.seed.LoteAtivoA)+"/ia/consultar", atorA, map[string]interface{}{"pergunta": "Como esta?"})
	assert.Equal(t, http.StatusServiceUnavailable, res.Code)
	assert.Equal(t, "IA_INDISPONIVEL", res.errCode(t))

	res = e.do("POST", "/api/v1/admin/ai/provedores", atorAdmin, map[string]interface{}{
		"nome": "M", "tipo_adaptador": "mock", "modelo": "m", "capacidades": []string{"text"},
	})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code, "mock so em development")
	res = e.do("GET", "/api/v1/admin/ai/adaptadores", atorAdmin, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.NotContains(t, string(res.Body), `"tipo":"mock"`)
	assert.Contains(t, string(res.Body), "claude-opus-5-5")
}

// Administracao: so admin; cadastro, ordem, testar conexao, uso e auditoria.
func TestIA_AdministracaoDeProvedores(t *testing.T) {
	var mu sync.Mutex
	var corpos []string
	fake := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		mu.Lock()
		corpos = append(corpos, string(b))
		mu.Unlock()
		_, _ = io.WriteString(w, `{"model":"llama-local","choices":[{"message":{"content":"Analise do provedor local."},"finish_reason":"stop"}],"usage":{"prompt_tokens":100,"completion_tokens":20}}`)
	}))
	defer fake.Close()
	e := newEnv(t, devIA)

	for _, ator := range []string{atorA, atorTec, atorVis} {
		assert.Equal(t, http.StatusForbidden, e.do("GET", "/api/v1/admin/ai/provedores", ator, nil).Code, ator)
	}
	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/admin/ai/provedores", "", nil).Code)

	novo := map[string]interface{}{
		"nome": "Ollama local", "tipo_adaptador": "openai_compat", "base_url": fake.URL + "/v1", "modelo": "llama-local",
		"api_key": "sk-local-chave-0000abcd", "capacidades": []string{"text"}, "externo": true,
		"preco_entrada_por_mtok": 1.0, "preco_saida_por_mtok": 2.0, "timeout_ms": 5000, "max_tokens": 500,
	}
	res := e.do("POST", "/api/v1/admin/ai/provedores/testar", atorAdmin, novo)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.Equal(t, true, res.data(t)["ok"])

	res = e.do("POST", "/api/v1/admin/ai/provedores", atorAdmin, novo)
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	p := res.data(t)
	id := p["id"].(string)
	assert.Equal(t, "abcd", p["api_key_last4"])
	assert.Equal(t, true, p["tem_chave"])
	assert.NotContains(t, string(res.Body), "sk-local-chave", "a chave nunca volta na API")

	res = e.do("GET", "/api/v1/admin/ai/provedores", atorAdmin, nil)
	assert.NotContains(t, string(res.Body), "sk-local-chave")

	// Coloca o provedor local em 1o no texto.
	res = e.do("GET", "/api/v1/admin/ai/ordem", atorAdmin, nil)
	require.Equal(t, http.StatusOK, res.Code)
	mockID := res.data(t)["ordem"].(map[string]interface{})["text"].([]interface{})[0].(map[string]interface{})["id"].(string)
	res = e.do("PUT", "/api/v1/admin/ai/ordem", atorAdmin, map[string]interface{}{
		"escopo_tipo": "global", "capacidade": "text", "provider_ids": []string{id, mockID},
	})
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))

	res = e.do("POST", "/api/v1/admin/ai/provedores/"+id+"/testar", atorAdmin, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Equal(t, true, res.data(t)["ok"])

	// O assistente usa o 1o da ordem e o aviso LGPD lista o externo.
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/ia/"
	res = e.do("GET", base+"status", atorA, nil)
	assert.Contains(t, res.data(t)["provedores_externos"], "Ollama local")
	// D60: sem consentimento "ia_externa", o externo nao recebe dados e o mock
	// de desenvolvimento nao responde no lugar dele: o app pede a permissao (428).
	assert.Equal(t, true, e.do("GET", base+"status", atorA, nil).data(t)["consentimento_necessario"])
	res = e.do("POST", base+"consultar", atorA, map[string]interface{}{"pergunta": "Qual a conversao?"})
	require.Equal(t, http.StatusPreconditionRequired, res.Code, string(res.Body))
	assert.Contains(t, string(res.Body), "CONSENTIMENTO_NECESSARIO")
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), e.seed.Usuarios[seed.Produtor1.Email], consentimento.IAExterna, true, "v1"))
	res = e.do("POST", base+"consultar", atorA, map[string]interface{}{"pergunta": "Qual a conversao?"})
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.Equal(t, "Analise do provedor local.", res.data(t)["resposta"])
	assert.Equal(t, true, res.data(t)["externo"])

	// LGPD: o prompt leva so o necessario, sem nome de pessoa nem da granja.
	var granja model.Granja
	require.NoError(t, e.db.First(&granja, "id = ?", e.seed.GranjaA).Error)
	var dono model.Usuario
	require.NoError(t, e.db.First(&dono, "id = ?", granja.UsuarioID).Error)
	mu.Lock()
	ultimo := corpos[len(corpos)-1]
	mu.Unlock()
	assert.Contains(t, ultimo, "\\u003cdados_lote\\u003e")
	assert.NotContains(t, ultimo, granja.Nome)
	assert.NotContains(t, ultimo, dono.Nome)
	assert.NotContains(t, ultimo, dono.Email)

	// Desativar tira da fila: volta ao mock.
	res = e.do("PATCH", "/api/v1/admin/ai/provedores/"+id+"/ativo", atorAdmin, map[string]interface{}{"ativo": false})
	require.Equal(t, http.StatusOK, res.Code)
	res = e.do("POST", base+"consultar", atorA, map[string]interface{}{"pergunta": "E agora?"})
	require.Equal(t, http.StatusOK, res.Code)
	assert.True(t, strings.Contains(res.data(t)["resposta"].(string), "provedor mock"))

	res = e.do("GET", "/api/v1/admin/ai/uso", atorAdmin, nil)
	require.Equal(t, http.StatusOK, res.Code)
	tot := res.data(t)["total"].(map[string]interface{})
	assert.EqualValues(t, 2, tot["chamadas"])
	assert.Greater(t, tot["custo"].(float64), 0.0)

	res = e.do("GET", "/api/v1/admin/ai/auditoria", atorAdmin, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Contains(t, string(res.Body), `"acao":"create"`)
	assert.Contains(t, string(res.Body), `"acao":"reorder"`)
	assert.Contains(t, string(res.Body), `"acao":"deactivate"`)
	assert.NotContains(t, string(res.Body), "sk-local-chave")

	res = e.do("DELETE", "/api/v1/admin/ai/provedores/"+id, atorAdmin, nil)
	assert.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/admin/ai/provedores/"+id, atorAdmin, nil).Code)
}

// D141: o assistente lembra as perguntas anteriores do mesmo usuario no lote
// (a 2a chamada leva a 1a troca como contexto) e o historico volta em ordem.
func TestIA_AssistenteLembraAConversa(t *testing.T) {
	e := newEnv(t, devIA)
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA) + "/ia/"
	for i := 0; i < 2; i++ {
		res := e.do("POST", base+"consultar", atorA, map[string]interface{}{"pergunta": "Como esta o desempenho do lote?"})
		require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	}
	var entradas []int
	e.db.Table("ai_call_log").Where("finalidade = 'chat_assistente'").Order("created_at").Pluck("tokens_entrada", &entradas)
	require.Len(t, entradas, 2)
	assert.Greater(t, entradas[1], entradas[0]+20, "a 2a pergunta leva a 1a troca (pergunta e resposta) como memoria")

	var versoes []int
	e.db.Table("ai_call_log").Where("finalidade = 'chat_assistente'").Pluck("prompt_versao", &versoes)
	assert.Equal(t, []int{2, 2}, versoes)
}
