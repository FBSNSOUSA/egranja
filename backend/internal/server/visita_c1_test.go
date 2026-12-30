package server

import (
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// midiaDoLote grava uma midia ativa do lote (o storage nao e o foco aqui).
func (e *env) midiaDoLote(lote uuid.UUID, contexto string) uuid.UUID {
	e.t.Helper()
	id := uuid.New()
	require.NoError(e.t, e.db.Exec(`INSERT INTO midias (id, usuario_id, lote_id, contexto, object_key, content_type, tamanho, status, created_at)
	        SELECT ?, usuario_id, ?, ?, 'teste/'||?::text, 'image/png', 10, 'ativo', now() FROM lotes WHERE id = ?`,
		id, lote, contexto, id, lote).Error)
	return id
}

func avaliacoesOK(excecoes map[string]string) []interface{} {
	itens := []string{"pinteira_alojamento", "papel_recebimento", "conforto_termico", "sistema_aquecimento", "cloracao_agua",
		"qualidade_cama", "organizacao", "ventilacao_minima", "iluminacao", "comedouros", "bebedouros", "ventiladores_exaustores",
		"nebulizacao", "limpeza_caixa_agua", "silo", "controle_cascudinho", "controle_roedores", "gas_amonia", "compostagem"}
	out := []interface{}{}
	for _, it := range itens {
		r := "ok"
		if x, ok := excecoes[it]; ok {
			r = x
		}
		out = append(out, map[string]interface{}{"item_codigo": it, "resultado": r})
	}
	return out
}

// D126 a D129: o tecnico com acesso "leitura" registra a visita pelo sync,
// com a idade gravada, as fotos e o visto; o chat recebe o card e a linha do
// tempo le a visita da tabela nova.
func TestVisitaTecnica_SyncVistoChatELinhaDoTempo(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls
	require.NoError(t, e.db.Exec(`DELETE FROM visitas_tecnicas WHERE lote_id = ?`, lote).Error)

	// Catalogo: 19 itens, rotulos da ficha.
	mods := list(t, expect(t, e.do("GET", "/api/v1/visitas/modelos", atorTec, nil), http.StatusOK))
	itens := mods[0].(map[string]interface{})["itens"].([]interface{})
	require.Len(t, itens, 19)
	assert.Equal(t, "Condição na pinteira no alojamento", itens[0].(map[string]interface{})["rotulo"])
	assert.Equal(t, "Compostagem", itens[18].(map[string]interface{})["rotulo"])

	foto := e.midiaDoLote(lote, "visita")
	geral := e.midiaDoLote(lote, "visita")
	dia5 := e.diaDoLote(lote, 5)
	av := avaliacoesOK(map[string]string{"gas_amonia": "nao_conforme", "nebulizacao": "na"})
	av[17] = map[string]interface{}{"item_codigo": "gas_amonia", "resultado": "nao_conforme", "observacao": "Amônia forte", "midia_ids": []string{s(foto)}}
	vid := uuid.New()
	payload := map[string]interface{}{"lote_id": ls, "realizada_em": dia5 + "T10:00:00-03:00", "avaliacoes": av,
		"observacoes": "Cama úmida no fundo", "retirada_racao_em": dia5 + "T08:00:00-03:00", "midia_ids": []string{s(geral)}}
	r := e.pushOps(atorTec, syncOp("visita_tecnica", vid, payload))[0]
	require.Equal(t, "applied", r["status"], "%v", r)
	rec := r["record"].(map[string]interface{})
	assert.EqualValues(t, 5, rec["idade_dias"])
	assert.Len(t, rec["avaliacoes"], 19)
	assert.Len(t, rec["midia_ids"], 1, "foto geral da visita (antes ignorada)")
	assert.Equal(t, "Carlos Técnico", rec["tecnico_nome"])
	assert.Nil(t, rec["visto_em"])

	// Card no chat referenciando a visita.
	var conteudo string
	require.NoError(t, e.db.Raw(`SELECT conteudo FROM mensagens WHERE visita_id = ? AND tipo = 'visita'`, vid).Row().Scan(&conteudo))
	assert.Contains(t, conteudo, "Visita técnica aos 5 dias: 17 OK, 1 não conforme, 1 N.A.")

	// Dar visto (a hora vem do aparelho); depois disso a visita nao muda.
	payload["visto"] = true
	payload["visto_em"] = time.Now().Add(-time.Minute).UTC().Format(time.RFC3339)
	r = e.pushOps(atorTec, syncOp("visita_tecnica", vid, payload))[0]
	require.Equal(t, "applied", r["status"], "%v", r)
	assert.NotNil(t, r["record"].(map[string]interface{})["visto_em"])
	payload["observacoes"] = "mudou"
	r = e.pushOps(atorTec, syncOp("visita_tecnica", vid, payload))[0]
	assert.Equal(t, "rejected", r["status"])
	assert.Equal(t, "VISITA_COM_VISTO", r["error"].(map[string]interface{})["code"])
	del := map[string]interface{}{"op_id": uuid.New(), "entity": "visita_tecnica", "action": "delete", "id": vid}
	assert.Equal(t, "rejected", e.pushOps(atorTec, del)[0]["status"])

	// Item fora do modelo e foto de outro lote sao recusados.
	ruim := map[string]interface{}{"lote_id": ls, "realizada_em": dia5 + "T11:00:00-03:00",
		"avaliacoes": []interface{}{map[string]interface{}{"item_codigo": "xyz", "resultado": "ok"}}}
	assert.Equal(t, "rejected", e.pushOps(atorTec, syncOp("visita_tecnica", uuid.New(), ruim))[0]["status"])
	outra := e.midiaDoLote(e.seed.LoteAtivoB, "visita")
	ruim = map[string]interface{}{"lote_id": ls, "realizada_em": dia5 + "T11:00:00-03:00", "midia_ids": []string{s(outra)}}
	assert.Equal(t, "rejected", e.pushOps(atorTec, syncOp("visita_tecnica", uuid.New(), ruim))[0]["status"])

	// Permissao (D129): operador e visualizador nao registram visita; o tecnico sem vinculo nem ve.
	e.addOperador()
	op := e.pushOps(atorOperador, syncOp("visita_tecnica", uuid.New(), map[string]interface{}{"lote_id": ls, "realizada_em": dia5 + "T12:00:00-03:00"}))[0]
	assert.Equal(t, "rejected", op["status"])
	corpo := map[string]interface{}{"realizada_em": dia5 + "T12:00:00-03:00", "avaliacoes": avaliacoesOK(nil)}
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/visitas", atorVis, corpo).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", base+"/visitas", atorTecX, corpo).Code)

	// REST do tecnico; a lista traz as duas visitas com as avaliacoes.
	v2 := created(t, e.do("POST", base+"/visitas", atorTec, corpo))
	assert.EqualValues(t, 5, v2["idade_dias"])
	vs := list(t, expect(t, e.do("GET", base+"/visitas", atorVis, nil), http.StatusOK))
	require.Len(t, vs, 2)
	assert.Len(t, vs[0].(map[string]interface{})["avaliacoes"], 19)
	expect(t, e.do("DELETE", "/api/v1/visitas/"+v2["id"].(string), atorTec, nil), http.StatusNoContent)

	// Linha do tempo: a visita vem de visitas_tecnicas.
	tl := expect(t, e.do("GET", base+"/linha-do-tempo?page_size=200", atorA, nil), http.StatusOK).json(t)["data"].([]interface{})
	achou := false
	for _, it := range tl {
		m := it.(map[string]interface{})
		if m["ref_id"] == s(vid) {
			achou = true
			assert.Equal(t, "visita", m["tipo"])
			assert.Equal(t, "Visita técnica (5 dias) · 1 não conforme(s)", m["titulo"])
		}
	}
	assert.True(t, achou, "visita na linha do tempo")
}

// D130: orientacoes por data com "Gerar tarefa" e ciencia do produtor.
func TestOrientacoes_TarefaECiencia(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	hoje := time.Now().Format("2006-01-02")
	oid := uuid.New()
	r := e.pushOps(atorTec, syncOp("orientacao_tecnica", oid, map[string]interface{}{"lote_id": ls, "data": hoje,
		"texto": "Revisar a altura dos bebedouros", "gerar_tarefa": true, "prazo_tarefa": hoje}))[0]
	require.Equal(t, "applied", r["status"], "%v", r)
	tid, _ := r["record"].(map[string]interface{})["tarefa_id"].(string)
	require.NotEmpty(t, tid)
	var titulo string
	var resp uuid.UUID
	require.NoError(t, e.db.Raw(`SELECT titulo, responsavel_id FROM tarefas WHERE id = ?`, tid).Row().Scan(&titulo, &resp))
	assert.Equal(t, "Orientação técnica: Revisar a altura dos bebedouros", titulo)
	assert.Equal(t, e.seed.Usuarios["joao.produtor@granjex.dev"], resp, "tarefa para o produtor")

	// Reenviar com gerar_tarefa nao duplica a tarefa.
	r = e.pushOps(atorTec, syncOp("orientacao_tecnica", oid, map[string]interface{}{"lote_id": ls, "data": hoje,
		"texto": "Revisar a altura dos bebedouros", "gerar_tarefa": true}))[0]
	require.Equal(t, "applied", r["status"], "%v", r)
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM tarefas WHERE descricao = 'Revisar a altura dos bebedouros'`))

	// O tecnico nao da ciencia; o visualizador e o operador tambem nao.
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/orientacoes/"+s(oid)+"/ciencia", atorTec, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/orientacoes/"+s(oid)+"/ciencia", atorVis, nil).Code)
	e.addOperador()
	op := e.pushOps(atorOperador, syncOp("orientacao_tecnica", oid, map[string]interface{}{"lote_id": ls, "data": hoje, "texto": "x", "ciente": true}))[0]
	assert.Equal(t, "rejected", op["status"])
	// O produtor nao cria orientacao pelo REST... (o dono pode tudo; o visualizador nao)
	assert.Equal(t, http.StatusForbidden, e.do("POST", "/api/v1/lotes/"+ls+"/orientacoes", atorVis, map[string]interface{}{"data": hoje, "texto": "x"}).Code)

	// Ciencia do produtor pelo sync (o aparelho manda o registro com ciente).
	r = e.pushOps(atorA, syncOp("orientacao_tecnica", oid, map[string]interface{}{"lote_id": ls, "data": hoje,
		"texto": "Revisar a altura dos bebedouros", "ciente": true}))[0]
	require.Equal(t, "applied", r["status"], "%v", r)
	assert.NotNil(t, r["record"].(map[string]interface{})["ciente_em"])

	// REST: ciencia e idempotente.
	o2 := created(t, e.do("POST", "/api/v1/lotes/"+ls+"/orientacoes", atorTec, map[string]interface{}{"data": hoje, "texto": "Mortalidade baixa"}))
	c := expect(t, e.do("POST", "/api/v1/orientacoes/"+o2["id"].(string)+"/ciencia", atorA, nil), http.StatusOK).data(t)
	assert.NotNil(t, c["ciente_em"])
	expect(t, e.do("POST", "/api/v1/orientacoes/"+o2["id"].(string)+"/ciencia", atorA, nil), http.StatusOK)
	assert.Len(t, list(t, expect(t, e.do("GET", "/api/v1/lotes/"+ls+"/orientacoes", atorVis, nil), http.StatusOK)), 2+6, "duas novas e as seis do seed")
}

// D131: armadilha de cascudinho com contagem.
func TestPragas_Cascudinho(t *testing.T) {
	e := newEnv(t)
	g := "/api/v1/galpoes/" + s(e.seed.GalpaoA1)
	p := created(t, e.do("POST", g+"/pragas/pontos", atorA, map[string]interface{}{"tipo": "cascudinho", "codigo": "C1", "posicao": "Centro"}))
	i := created(t, e.do("POST", "/api/v1/pragas/pontos/"+p["id"].(string)+"/inspecoes", atorA, map[string]interface{}{"contagem": 37}))
	assert.EqualValues(t, 37, i["contagem"])
	assert.Equal(t, true, i["atividade"])
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/pragas/pontos/"+p["id"].(string)+"/inspecoes", atorA, map[string]interface{}{}).Code)
	pts := list(t, expect(t, e.do("GET", g+"/pragas/pontos", atorA, nil), http.StatusOK))
	var achou bool
	for _, x := range pts {
		m := x.(map[string]interface{})
		if m["codigo"] == "C1" {
			achou = true
			assert.EqualValues(t, 37, m["ultima_contagem"])
		}
	}
	assert.True(t, achou)
}

// D132, D133: ciencia digital do fechamento com hash, estado da ficha,
// comprovante e o aviso do primeiro romaneio.
func TestFechamento_CienciaDossieERomaneio(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	ls := s(lote)
	base := "/api/v1/lotes/" + ls

	// Primeiro romaneio: aviso da ficha; o segundo nao avisa.
	require.NoError(t, e.db.Exec(`DELETE FROM romaneios WHERE lote_id = ?`, lote).Error)
	rom := map[string]interface{}{"data": e.diaDoLote(lote, 20), "aves_carregadas": 1000, "peso_liquido_g": 2500000}
	r1 := created(t, e.do("POST", base+"/romaneios", atorA, rom))
	assert.Contains(t, r1["aviso_ficha"], "envie a Ficha de Acompanhamento do Lote neste caminhão")
	r2 := created(t, e.do("POST", base+"/romaneios", atorA, rom))
	assert.Nil(t, r2["aviso_ficha"])

	d := expect(t, e.do("GET", base+"/fechamento/dossie", atorVis, nil), http.StatusOK).data(t)
	assert.Equal(t, "rascunho", d["estado"])
	assert.Len(t, d["pendentes"], 3)
	hash := d["hash_atual"].(string)
	assert.Len(t, hash, 64)

	// Cada papel da a sua ciencia.
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/fechamento/ciencias", atorA, map[string]interface{}{"papel": "tecnico"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/fechamento/ciencias", atorTec, map[string]interface{}{"papel": "parceiro"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/fechamento/ciencias", atorVis, map[string]interface{}{"papel": "parceiro"}).Code)
	ct := created(t, e.do("POST", base+"/fechamento/ciencias", atorTec, map[string]interface{}{"papel": "tecnico"}))
	assert.Equal(t, "Carlos Técnico", ct["nome"])
	assert.Equal(t, hash, ct["hash_documento"])
	created(t, e.do("POST", base+"/fechamento/ciencias", atorA, map[string]interface{}{"papel": "parceiro"}))
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", base+"/fechamento/ciencias", atorA, map[string]interface{}{"papel": "veterinario", "nome": "Dra. Ana"}).Code)
	cv := created(t, e.do("POST", base+"/fechamento/ciencias", atorTec, map[string]interface{}{"papel": "veterinario", "nome": "Dra. Ana", "crmv": "sc-1234"}))
	assert.Equal(t, "SC-1234", cv["crmv"])

	// Pronta: guarda o hash; uma orientacao nova muda o documento.
	d = expect(t, e.do("PATCH", base+"/fechamento/dossie", atorTec, map[string]interface{}{"estado": "pronto"}), http.StatusOK).data(t)
	assert.Equal(t, "pronto", d["estado"])
	assert.Equal(t, hash, d["hash_documento"])
	assert.Empty(t, d["pendentes"])
	created(t, e.do("POST", base+"/orientacoes", atorTec, map[string]interface{}{"data": time.Now().Format("2006-01-02"), "texto": "Lote atingiu o peso"}))
	d = expect(t, e.do("GET", base+"/fechamento/dossie", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, true, d["documento_alterado"])
	for _, c := range d["ciencias"].([]interface{}) {
		assert.Equal(t, false, c.(map[string]interface{})["vigente"])
	}

	// Comprovante e entrega; entregue nao volta.
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PATCH", base+"/fechamento/dossie", atorA,
		map[string]interface{}{"comprovante_midia_id": s(e.midiaDoLote(lote, "chat"))}).Code)
	foto := e.midiaDoLote(lote, "fechamento")
	d = expect(t, e.do("PATCH", base+"/fechamento/dossie", atorA, map[string]interface{}{"estado": "entregue", "comprovante_midia_id": s(foto)}), http.StatusOK).data(t)
	assert.Equal(t, "entregue", d["estado"])
	assert.Equal(t, s(foto), d["comprovante_midia_id"])
	assert.Equal(t, http.StatusConflict, e.do("PATCH", base+"/fechamento/dossie", atorA, map[string]interface{}{"estado": "pronto"}).Code)
	assert.Equal(t, http.StatusForbidden, e.do("PATCH", base+"/fechamento/dossie", atorVis, map[string]interface{}{"estado": "rascunho"}).Code)
}
