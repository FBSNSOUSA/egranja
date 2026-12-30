package server

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// baixarPDF faz o GET com o token do ator e devolve o corpo e o hash do cabecalho.
func (e *env) baixarPDF(path, ator string) (int, []byte, string, string) {
	e.t.Helper()
	req := httptest.NewRequest("GET", path, nil)
	req.RemoteAddr = "192.0.2.10:4000"
	req.Header.Set("Authorization", "Bearer "+e.tokens[ator])
	w := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(w, req)
	return w.Code, w.Body.Bytes(), w.Header().Get("X-Documento-Hash"), w.Header().Get("Content-Type")
}

// D134, D135: o PDF da ficha (4 paginas) a partir do seed, a permissao de
// gestao, o hash deterministico do canonico (a ciencia nao muda o hash; um
// lancamento novo muda) e a integracao com o dossie. Com FICHA_PDF_SAIDA, o
// PDF de exemplo e gravado para a revisao visual.
func TestFichaPDF_EspelhoHashEDossie(t *testing.T) {
	e := newEnv(t)
	e.addOperador()
	lote := e.seed.LoteAtivoA
	base := "/api/v1/lotes/" + s(lote)

	code, pdf, hash, ct := e.baixarPDF(base+"/ficha.pdf", atorA)
	require.Equal(t, http.StatusOK, code, string(pdf))
	assert.Equal(t, "application/pdf", ct)
	assert.True(t, bytes.HasPrefix(pdf, []byte("%PDF-")))
	assert.Len(t, hash, 64)
	assert.Equal(t, 4, bytes.Count(pdf, []byte("/Type /Page\n")), "4 páginas")
	if out := os.Getenv("FICHA_PDF_SAIDA"); out != "" {
		require.NoError(t, os.WriteFile(out, pdf, 0o644))
	}

	// Permissao: gestao (dono e tecnico); o operador nao baixa.
	c, _, _, _ := e.baixarPDF(base+"/ficha.pdf", atorTec)
	assert.Equal(t, http.StatusOK, c)
	c, _, _, _ = e.baixarPDF(base+"/ficha.pdf", atorOperador)
	assert.Equal(t, http.StatusForbidden, c)
	c, _, _, _ = e.baixarPDF("/api/v1/lotes/"+s(e.seed.LoteAtivoB)+"/ficha.pdf", atorA)
	assert.NotEqual(t, http.StatusOK, c)

	// Deterministico: o mesmo conteudo gera o mesmo hash e os mesmos bytes.
	_, pdf2, hash2, _ := e.baixarPDF(base+"/ficha.pdf", atorA)
	assert.Equal(t, hash, hash2)
	assert.Equal(t, pdf, pdf2)

	// O dossie usa o hash do PDF canonico; a ciencia entra no PDF mas nao no hash.
	d := expect(t, e.do("GET", base+"/fechamento/dossie", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, hash, d["hash_atual"])
	ct2 := created(t, e.do("POST", base+"/fechamento/ciencias", atorTec, map[string]interface{}{"papel": "tecnico"}))
	assert.Equal(t, hash, ct2["hash_documento"])
	_, pdf3, hash3, _ := e.baixarPDF(base+"/ficha.pdf", atorA)
	assert.Equal(t, hash, hash3)
	assert.NotEqual(t, pdf, pdf3, "o PDF final mostra a ciência")

	// Um lancamento novo que aparece na ficha muda o documento.
	created(t, e.do("POST", base+"/orientacoes", atorTec, map[string]interface{}{"data": time.Now().Format("2006-01-02"), "texto": "Conferir a cama"}))
	_, _, hash4, _ := e.baixarPDF(base+"/ficha.pdf", atorA)
	assert.NotEqual(t, hash, hash4)
	d = expect(t, e.do("GET", base+"/fechamento/dossie", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, hash4, d["hash_atual"])
	assert.Equal(t, false, d["ciencias"].([]interface{})[0].(map[string]interface{})["vigente"])
}

// D136, D138: completude por pagina e o alerta "ficha incompleta" perto do abate.
func TestFichaCompletudeEAlerta(t *testing.T) {
	e := newEnv(t)
	lote := e.seed.LoteAtivoA
	base := "/api/v1/lotes/" + s(lote)

	c := expect(t, e.do("GET", base+"/ficha/completude", atorVis, nil), http.StatusOK).data(t)
	paginas := c["paginas"].([]interface{})
	require.Len(t, paginas, 4)
	chaves := map[string]string{}
	for _, p := range paginas {
		for _, it := range p.(map[string]interface{})["itens"].([]interface{}) {
			m := it.(map[string]interface{})
			chaves[m["chave"].(string)] = m["situacao"].(string)
		}
	}
	for _, k := range []string{"identificacao", "recebimento", "formacao", "vacinas", "mortalidade", "racao_recebida",
		"pesagens", "cloro_ph", "hidrometro", "intervalo", "temperatura_umidade", "visitas", "fechamento", "ciencias"} {
		assert.Contains(t, chaves, k)
	}
	assert.Equal(t, "ok", chaves["recebimento"], "o seed tem o recebimento dos pintos")
	assert.Equal(t, "depois", chaves["fechamento"], "lote ativo: fechamento depois")

	// Sem o recebimento e a 3 dias do abate previsto: alerta.
	require.NoError(t, e.db.Exec(`DELETE FROM lote_recebimentos WHERE lote_id = ?`, lote).Error)
	c = expect(t, e.do("GET", base+"/ficha/completude", atorA, nil), http.StatusOK).data(t)
	assert.Greater(t, c["pendentes"].(float64), 0.0)
	require.NoError(t, e.db.Exec(`UPDATE lotes SET data_prevista_abate = CURRENT_DATE + 3 WHERE id = ?`, lote).Error)
	r := expect(t, e.do("GET", base+"/alertas", atorA, nil), http.StatusOK)
	assert.True(t, strings.Contains(string(r.Body), `"ficha_incompleta"`), string(r.Body))
	assert.Contains(t, string(r.Body), "Recebimento dos pintos")

	// Longe do abate: sem o alerta.
	require.NoError(t, e.db.Exec(`UPDATE lotes SET data_prevista_abate = CURRENT_DATE + 20 WHERE id = ?`, lote).Error)
	r = expect(t, e.do("GET", base+"/alertas", atorA, nil), http.StatusOK)
	assert.False(t, strings.Contains(string(r.Body), `"ficha_incompleta"`))
}
