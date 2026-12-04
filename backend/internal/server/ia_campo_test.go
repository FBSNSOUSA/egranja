package server

import (
	"bytes"
	"context"
	"fmt"
	"net/http"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/iacampo"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/storage"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// fakeInferencia simula o servico Python: fila de respostas JSON por tipo.
type fakeInferencia struct {
	mu        sync.Mutex
	fora      bool
	respostas map[string][]string
}

func (f *fakeInferencia) responder(tipo, js string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.respostas == nil {
		f.respostas = map[string][]string{}
	}
	f.respostas[tipo] = append(f.respostas[tipo], js)
}

func (f *fakeInferencia) setFora(v bool) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.fora = v
}

func (f *fakeInferencia) Analisar(_ context.Context, tipo string, arquivo []byte, _, _ string, _ map[string]string) (*iacampo.Resposta, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.fora {
		return nil, iacampo.ErrIndisponivel
	}
	if len(arquivo) == 0 {
		return nil, iacampo.ErrEntradaInvalida
	}
	fila := f.respostas[tipo]
	if len(fila) == 0 {
		return nil, iacampo.ErrEntradaInvalida
	}
	js := fila[0]
	f.respostas[tipo] = fila[1:]
	return iacampo.DecodificarResposta([]byte(js))
}

func (f *fakeInferencia) Saude(context.Context) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.fora {
		return iacampo.ErrIndisponivel
	}
	return nil
}

type iaCampoEnv struct {
	*p2cEnv
	infer *fakeInferencia
	lote  string
}

func newIACampo(t *testing.T) *iaCampoEnv {
	st := storage.NewMemory()
	p, a, m := &fakePush{}, &fakeAssinante{}, &fakeMail{}
	f := &fakeInferencia{}
	e := newEnvWith(t, []Option{WithStorage(st), WithNotificacaoDeps(p, a, m, true), WithInferencia(f)})
	e.srv.IACampo().ComSaudeTTL(0)
	return &iaCampoEnv{p2cEnv: &p2cEnv{env: e, store: st, push: p, ass: a, mail: m}, infer: f, lote: s(e.seed.LoteAtivoA)}
}

func (r resp) dataList(t *testing.T) []interface{} {
	t.Helper()
	d, _ := r.json(t)["data"].([]interface{})
	return d
}

func formatF(v float64) string { return strconv.FormatFloat(v, 'f', -1, 64) }

var wavBytes = append([]byte("RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00"), bytes.Repeat([]byte{1}, 64)...)

func (e *iaCampoEnv) ligar(cama, peso, som bool) {
	e.t.Helper()
	r := e.do("PUT", "/api/v1/granjas/"+s(e.seed.GranjaA)+"/ia-campo/config", atorA,
		map[string]bool{"cama_habilitada": cama, "peso_habilitada": peso, "som_habilitada": som})
	require.Equal(e.t, http.StatusOK, r.Code, string(r.Body))
}

func (e *iaCampoEnv) consentir(ator string) {
	e.t.Helper()
	r := e.do("PUT", "/api/v1/privacidade/consentimentos/audio_imagem", ator, map[string]bool{"concedido": true})
	require.Equal(e.t, http.StatusOK, r.Code, string(r.Body))
}

func (e *iaCampoEnv) midia(ator, tipo string) string {
	e.t.Helper()
	if tipo == iacampo.TipoSom {
		return e.midiaID(e.upload(ator, e.lote, "ia_campo", "a.wav", "audio/wav", wavBytes))
	}
	return e.midiaID(e.upload(ator, e.lote, "ia_campo", "f.png", "image/png", pngBytes))
}

func (e *iaCampoEnv) capturar(ator string, corpo map[string]interface{}) resp {
	e.t.Helper()
	return e.do("POST", "/api/v1/lotes/"+e.lote+"/ia-campo/capturas", ator, corpo)
}

// nova cria a captura do tipo (com midia propria) e devolve o id.
func (e *iaCampoEnv) nova(ator, tipo string, extra map[string]interface{}) string {
	e.t.Helper()
	id := uuid.NewString()
	corpo := map[string]interface{}{"id": id, "midia_id": e.midia(ator, tipo), "tipo": tipo}
	for k, v := range extra {
		corpo[k] = v
	}
	r := e.capturar(ator, corpo)
	require.Equal(e.t, http.StatusCreated, r.Code, string(r.Body))
	return id
}

func (e *iaCampoEnv) processar() bool {
	e.t.Helper()
	ok, err := e.srv.IACampo().ProcessarProximo(context.Background())
	require.NoError(e.t, err)
	return ok
}

func (e *iaCampoEnv) captura(id string) map[string]interface{} {
	e.t.Helper()
	r := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/capturas/"+id, atorA, nil)
	require.Equal(e.t, http.StatusOK, r.Code, string(r.Body))
	return r.data(e.t)
}

func TestIACampo_ConfigPorGranjaSoODonoAltera(t *testing.T) {
	e := newIACampo(t)
	url := "/api/v1/granjas/" + s(e.seed.GranjaA) + "/ia-campo/config"
	r := e.do("GET", url, atorTec, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, false, r.data(t)["cama_habilitada"], "Beta nasce desligado")

	corpo := map[string]bool{"cama_habilitada": true}
	assert.Equal(t, http.StatusForbidden, e.do("PUT", url, atorTec, corpo).Code)
	assert.Equal(t, http.StatusForbidden, e.do("PUT", url, atorVis, corpo).Code)
	assert.Equal(t, http.StatusNotFound, e.do("PUT", url, atorB, corpo).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", url, atorB, nil).Code)

	r = e.do("PUT", url, atorA, corpo)
	require.Equal(t, http.StatusOK, r.Code)
	assert.Equal(t, true, r.data(t)["cama_habilitada"])
	assert.Equal(t, false, r.data(t)["som_habilitada"])
}

func TestIACampo_CapturaExigeRecursoLigadoEConsentimento(t *testing.T) {
	e := newIACampo(t)
	e.ligar(true, false, false)
	foto := e.midia(atorA, iacampo.TipoCama)
	id := uuid.NewString()
	corpo := map[string]interface{}{"id": id, "midia_id": foto, "tipo": "cama", "regiao": "frente-esq", "escore_manual": 3}

	r := e.capturar(atorA, map[string]interface{}{"id": uuid.NewString(), "midia_id": foto, "tipo": "peso"})
	assert.Equal(t, http.StatusConflict, r.Code)
	assert.Equal(t, "IA_CAMPO_DESLIGADO", r.errCode(t))

	r = e.capturar(atorA, corpo)
	assert.Equal(t, http.StatusForbidden, r.Code)
	assert.Equal(t, "CONSENTIMENTO_NECESSARIO", r.errCode(t))

	e.consentir(atorA)
	r = e.capturar(atorA, corpo)
	require.Equal(t, http.StatusCreated, r.Code, string(r.Body))
	d := r.data(t)
	assert.Equal(t, "pendente", d["status"])
	assert.Equal(t, iacampo.SeloBeta, d["selo"])
	rots := d["rotulos"].([]interface{})
	require.Len(t, rots, 1, "escore manual vira rotulo")
	assert.Equal(t, "produtor", rots[0].(map[string]interface{})["papel"])

	assert.Equal(t, http.StatusOK, e.capturar(atorA, corpo).Code, "idempotente pelo id do aparelho")
	assert.Equal(t, http.StatusNotFound, e.capturar(atorB, corpo).Code)
	assert.Equal(t, http.StatusForbidden, e.capturar(atorVis, corpo).Code)

	chat := e.midiaID(e.upload(atorA, e.lote, "chat", "c.png", "image/png", pngBytes))
	r = e.capturar(atorA, map[string]interface{}{"id": uuid.NewString(), "midia_id": chat, "tipo": "cama"})
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code)
	assert.Equal(t, "MIDIA_INVALIDA", r.errCode(t))
	r = e.capturar(atorA, map[string]interface{}{"id": uuid.NewString(), "midia_id": foto, "tipo": "cama", "escore_manual": 9})
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code)

	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoB)+"/ia-campo/capturas/"+id, atorA, nil).Code)
}

func TestIACampo_FuncionaComInferenciaDesligada(t *testing.T) {
	e := newIACampo(t)
	e.ligar(true, false, false)
	e.consentir(atorA)
	e.infer.setFora(true)
	id := e.nova(atorA, iacampo.TipoCama, nil)

	assert.False(t, e.processar(), "servico fora: o job volta para a fila")
	c := e.captura(id)
	assert.Equal(t, "pendente", c["status"])
	assert.Contains(t, c["aviso"], "desligado")
	st := e.do("GET", "/api/v1/ia-campo/status", atorA, nil).data(t)
	assert.Equal(t, false, st["disponivel"])
	assert.NotEmpty(t, st["mensagem"])

	var job iacampo.Job
	require.NoError(t, e.db.First(&job, "captura_id = ?", id).Error)
	assert.Equal(t, "pendente", job.Status)
	assert.Zero(t, job.Tentativas, "indisponibilidade nao gasta tentativa")

	// Volta o servico: o job so roda depois do proximo_em; antecipa para o teste.
	e.infer.setFora(false)
	require.NoError(t, e.db.Exec(`UPDATE ia_campo_jobs SET proximo_em = now() - interval '1 second'`).Error)
	e.infer.responder("cama", `{"modelo":"heuristica-cama-v1","escore":1.2,"confianca":0.35,"qualidade":{"ok":true,"motivos":[]}}`)
	assert.True(t, e.processar())
	assert.Equal(t, "processada", e.captura(id)["status"])
	assert.False(t, e.processar(), "fila vazia")
}

func TestIACampo_CamaRotulagemConcordanciaEAlerta(t *testing.T) {
	e := newIACampo(t)
	e.ligar(true, false, false)
	e.consentir(atorA)
	c1 := e.nova(atorA, iacampo.TipoCama, map[string]interface{}{"regiao": "frente-esq", "escore_manual": 2})
	e.infer.responder("cama", `{"modelo":"heuristica-cama-v1","escore":3.4,"confianca":0.35,"qualidade":{"ok":true,"motivos":[]}}`)
	require.True(t, e.processar())
	d := e.captura(c1)
	assert.Equal(t, "processada", d["status"])
	assert.InDelta(t, 3.4, d["resultado"].(map[string]interface{})["valor"], 0.001)

	// Fila do tecnico: a captura aparece, ele corrige para 3 e ela sai da fila.
	r := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/rotulagem?tipo=cama", atorTec, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Equal(t, "tecnico", r.data(t)["papel"])
	assert.Len(t, r.data(t)["itens"], 1)
	url := "/api/v1/lotes/" + e.lote + "/ia-campo/capturas/" + c1 + "/rotulos"
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", url, atorTec, map[string]interface{}{"confirmado": false}).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", url, atorTec, map[string]interface{}{"confirmado": false, "valor": 7}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", url, atorVis, map[string]interface{}{"confirmado": true}).Code)
	r = e.do("POST", url, atorTec, map[string]interface{}{"confirmado": false, "valor": 3})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	assert.Len(t, e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/rotulagem", atorTec, nil).data(t)["itens"], 0)

	// Veterinario (habilitacao no cadastro) confirma: o rotulo dele vale mais.
	require.NoError(t, e.db.Exec(`UPDATE usuarios SET habilitacao = 'veterinario' WHERE id = ?`, e.seed.Usuarios["joao.produtor@egranja.dev"]).Error)
	r = e.do("POST", url, atorA, map[string]interface{}{"confirmado": true})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	papeis := map[string]bool{}
	for _, x := range r.data(t)["rotulos"].([]interface{}) {
		papeis[x.(map[string]interface{})["papel"].(string)] = true
	}
	assert.True(t, papeis["veterinario"] && papeis["tecnico"])

	des := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/desempenho", atorA, nil).data(t)
	cama := des["cama"].(map[string]interface{})
	assert.EqualValues(t, 1, cama["n_rotulos"])
	assert.InDelta(t, 0, cama["mae"], 0.001, "vale o rotulo do veterinario (confirmou 3,4)")

	// Segunda regiao umida nas ultimas 24 h -> alerta cama_umida (uma vez) e notificacao.
	e.nova(atorA, iacampo.TipoCama, map[string]interface{}{"regiao": "fundo-dir"})
	e.infer.responder("cama", `{"modelo":"heuristica-cama-v1","escore":3.6,"confianca":0.35,"qualidade":{"ok":true,"motivos":[]}}`)
	require.True(t, e.processar())
	al := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/alertas", atorA, nil).dataList(t)
	require.Len(t, al, 1)
	assert.Equal(t, iacampo.AlertaCamaUmida, al[0].(map[string]interface{})["tipo"])
	var n int64
	e.db.Model(&model.Notificacao{}).Where("usuario_id = ? AND titulo LIKE ?", e.seed.Usuarios["joao.produtor@egranja.dev"], "Cama%").Count(&n)
	assert.EqualValues(t, 1, n)
}

func TestIACampo_PesoCalibradoPelaBalancaComMAPE(t *testing.T) {
	e := newIACampo(t)
	e.ligar(false, true, false)
	e.consentir(atorA)
	urlRot := func(id string) string { return "/api/v1/lotes/" + e.lote + "/ia-campo/capturas/" + id + "/rotulos" }
	resp := func(peso float64) string {
		return fmt.Sprintf(`{"modelo":"heuristica-peso-v1","peso_medio_g":%g,"intervalo_inf_g":%g,"intervalo_sup_g":%g,`+
			`"cv_pct":8,"contagem":12,"confianca":0.4,"qualidade":{"ok":true,"motivos":[]}}`, peso, peso*0.95, peso*1.05)
	}
	ids := []string{}
	for i, bruto := range []float64{1000, 1100, 1200} {
		id := e.nova(atorA, iacampo.TipoPeso, map[string]interface{}{"capturado_em": time.Now().Add(time.Duration(i-3) * time.Hour)})
		ids = append(ids, id)
		e.infer.responder("peso", resp(bruto))
		require.True(t, e.processar())
		if i < 2 { // tecnico informa o peso da balanca: vies constante de +20%
			r := e.do("POST", urlRot(id), atorTec, map[string]interface{}{"confirmado": false, "valor": bruto * 1.2})
			require.Equal(t, http.StatusOK, r.Code, string(r.Body))
		}
	}
	res := e.captura(ids[2])["resultado"].(map[string]interface{})
	assert.InDelta(t, 1200, res["valor_bruto"], 0.01)
	assert.InDelta(t, 1440, res["valor"], 0.5, "fator 1,2 aprendido nos pares anteriores")
	assert.InDelta(t, 1368, res["intervalo_inf"], 0.5)

	require.Equal(t, http.StatusOK, e.do("POST", urlRot(ids[2]), atorTec, map[string]interface{}{"confirmado": false, "valor": 1440}).Code)
	des := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/desempenho", atorA, nil).data(t)["peso"].(map[string]interface{})
	assert.EqualValues(t, 3, des["n_pares"])
	assert.InDelta(t, 1.2, des["fator"], 1e-6)
	assert.InDelta(t, 0, des["mape_pct"], 1e-6)
	assert.InDelta(t, 16.67, des["mape_bruto_pct"], 0.01)

	var pesagens int64
	e.db.Table("pesagens").Where("lote_id = ?", e.lote).Count(&pesagens)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", urlRot(ids[0]), atorTec, map[string]interface{}{"valor": 9000}).Code)

	// Foto sem marcador: recusada com o motivo, sem resultado.
	id := e.nova(atorA, iacampo.TipoPeso, nil)
	e.infer.responder("peso", `{"modelo":"heuristica-peso-v1","contagem":0,"qualidade":{"ok":false,"motivos":["marcador ArUco nao encontrado"]}}`)
	require.True(t, e.processar())
	c := e.captura(id)
	assert.Equal(t, "rejeitada", c["status"])
	assert.Contains(t, c["mensagem"], "ArUco")
	assert.Nil(t, c["resultado"])
	var depois int64
	e.db.Table("pesagens").Where("lote_id = ?", e.lote).Count(&depois)
	assert.Equal(t, pesagens, depois, "estimativa nunca grava em pesagens")
}

func TestIACampo_SomTendenciaAlertaContextoEVoz(t *testing.T) {
	e := newIACampo(t)
	e.ligar(false, false, true)
	e.consentir(atorA)
	som := func(indice float64, fala bool) string {
		f := "false"
		if fala {
			f = "true"
		}
		return `{"modelo":"heuristica-som-v1","indice_respiratorio":` + formatF(indice) + `,"indice_estresse":30,"fala_s":0,"fala_descartada":` + f +
			`,"duracao_s":45,"confianca":0.3,"qualidade":{"ok":true,"motivos":[]}}`
	}
	agora := time.Now().UTC()
	pontos := []struct {
		em     time.Time
		indice float64
	}{
		{agora.Add(-10 * 24 * time.Hour), 20}, {agora.Add(-9 * 24 * time.Hour), 21}, {agora.Add(-8 * 24 * time.Hour), 20},
		{agora.Add(-7 * 24 * time.Hour), 21}, {agora.Add(-6 * 24 * time.Hour), 20},
		{agora.Add(-24 * time.Hour), 60}, {agora.Add(-time.Minute), 65},
	}
	for _, p := range pontos {
		e.nova(atorA, iacampo.TipoSom, map[string]interface{}{"capturado_em": p.em})
		e.infer.responder("som", som(p.indice, false))
		require.True(t, e.processar())
	}
	url := "/api/v1/galpoes/" + s(e.seed.GalpaoA1) + "/ia-campo/som/tendencia"
	var lote model.Lote
	require.NoError(t, e.db.First(&lote, "id = ?", e.lote).Error)
	if lote.GalpaoID != e.seed.GalpaoA1 {
		url = "/api/v1/galpoes/" + s(lote.GalpaoID) + "/ia-campo/som/tendencia"
	}
	r := e.do("GET", url, atorTec, nil)
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	tend := r.data(t)["tendencia"].(map[string]interface{})
	assert.Equal(t, iacampo.EstadoAtencao, tend["estado"])
	assert.Len(t, tend["pontos"], 7)
	assert.Equal(t, http.StatusNotFound, e.do("GET", url, atorB, nil).Code)

	al := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/alertas", atorA, nil).dataList(t)
	require.Len(t, al, 1)
	alerta := al[0].(map[string]interface{})
	assert.Equal(t, iacampo.AlertaSomRespiratorio, alerta["tipo"])
	assert.Equal(t, "MEDIA", alerta["prioridade"], "Beta: nunca critica so pelo som")
	assert.Contains(t, alerta["mensagem"], "Não é diagnóstico")
	var n int64
	e.db.Model(&model.Notificacao{}).Where("usuario_id = ? AND titulo LIKE ?", e.seed.Usuarios["joao.produtor@egranja.dev"], "Som do galp%").Count(&n)
	assert.EqualValues(t, 1, n)

	// Nova leitura alta na mesma janela: sem alerta duplicado. Com voz: audio apagado.
	id := e.nova(atorA, iacampo.TipoSom, nil)
	var cap struct{ MidiaID uuid.UUID }
	require.NoError(t, e.db.Raw(`SELECT midia_id FROM ia_campo_capturas WHERE id = ?`, id).Scan(&cap).Error)
	midiaID := cap.MidiaID
	var m model.Midia
	require.NoError(t, e.db.First(&m, "id = ?", midiaID).Error)
	e.infer.responder("som", som(70, true))
	require.True(t, e.processar())
	assert.Len(t, e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/alertas", atorA, nil).dataList(t), 1)
	assert.False(t, e.store.Has(m.ObjectKey), "audio com voz humana e apagado depois das features")
	c := e.captura(id)
	assert.Nil(t, c["midia_id"])
	assert.Equal(t, true, c["metadados"].(map[string]interface{})["audio_removido_por_voz"])

	// Feedback do tecnico e precisao exibida.
	r = e.do("PATCH", "/api/v1/lotes/"+e.lote+"/ia-campo/alertas/"+alerta["id"].(string), atorTec, map[string]string{"estado": "falso_positivo"})
	require.Equal(t, http.StatusOK, r.Code, string(r.Body))
	somDes := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo/desempenho", atorA, nil).data(t)["som"].(map[string]interface{})
	assert.EqualValues(t, 1, somDes["falsos_positivos"])
	assert.EqualValues(t, 8, somDes["n_leituras"])

	// Contexto do assistente: linha com selo Beta, sem diagnostico.
	ctx := e.srv.ia.ContextoLote(&lote)
	require.NotEmpty(t, ctx.IACampo)
	assert.Contains(t, ctx.IACampo[0], "Som do galpão (Beta")

	// Resumo da tela do lote.
	res := e.do("GET", "/api/v1/lotes/"+e.lote+"/ia-campo", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	rd := res.data(t)
	assert.Equal(t, iacampo.SeloBeta, rd["selo"])
	assert.NotNil(t, rd["som"])
	assert.Equal(t, true, rd["config"].(map[string]interface{})["som_habilitada"])
}
