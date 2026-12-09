package server

import (
	"bytes"
	"context"
	"image"
	"image/jpeg"
	"image/png"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/ai/mock"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/storage"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// pngDocumento e um PNG valido; o mock escolhe a leitura pela largura (D101):
// "" = pesagem, "mortalidade", "racao" ou "ilegivel".
func pngDocumento(chave string) []byte {
	largura := map[string]int{"mortalidade": mock.LarguraMortalidadeSimulada, "racao": mock.LarguraRacaoSimulada,
		"ilegivel": mock.LarguraIlegivelSimulada}[chave]
	if largura == 0 {
		largura = 40
	}
	img := image.NewGray(image.Rect(0, 0, largura, 10))
	for i := range img.Pix {
		img.Pix[i] = uint8(i * 5)
	}
	var b bytes.Buffer
	_ = png.Encode(&b, img)
	return b.Bytes()
}

// jpegComExif e um JPEG com um segmento Exif que carrega um "GPS".
func jpegComExif(segredo string) []byte {
	var j bytes.Buffer
	_ = jpeg.Encode(&j, image.NewGray(image.Rect(0, 0, 30, 20)), nil)
	exif := append([]byte("Exif\x00\x00"), []byte(segredo)...)
	app1 := append([]byte{0xFF, 0xE1, byte((len(exif) + 2) >> 8), byte(len(exif) + 2)}, exif...)
	return append(append(append([]byte{}, j.Bytes()[:2]...), app1...), j.Bytes()[2:]...)
}

// doFoto envia o multipart da foto de anotacao.
func (e *env) doFoto(ator, loteID string, img []byte, campos map[string]string) resp {
	e.t.Helper()
	var buf bytes.Buffer
	w := multipart.NewWriter(&buf)
	if img != nil {
		h := textproto.MIMEHeader{}
		h.Set("Content-Disposition", `form-data; name="imagem"; filename="anotacao.png"`)
		h.Set("Content-Type", "image/png") // declarado; o servidor confere pelo conteudo
		part, err := w.CreatePart(h)
		require.NoError(e.t, err)
		_, _ = part.Write(img)
	}
	for k, v := range campos {
		_ = w.WriteField(k, v)
	}
	require.NoError(e.t, w.Close())
	req := httptest.NewRequest("POST", "/api/v1/lotes/"+loteID+"/foto-anotacao/propostas", &buf)
	req.RemoteAddr = "192.0.2.10:4000"
	req.Header.Set("Content-Type", w.FormDataContentType())
	if ator != "" {
		req.Header.Set("Authorization", "Bearer "+e.tokens[ator])
	}
	rec := httptest.NewRecorder()
	e.srv.Router.ServeHTTP(rec, req)
	return resp{Code: rec.Code, Body: rec.Body.Bytes()}
}

// D101: foto de anotacao com o provedor mock: consentimentos, limites de
// imagem, leitura por tipo, evidencia pendente e nada gravado.
func TestFotoAnotacao(t *testing.T) {
	st := storage.NewMemory()
	e := newEnvWith(t, []Option{WithStorage(st)}, devIA)
	lote := s(e.seed.LoteAtivoA)
	uid := e.seed.Usuarios[seed.Produtor1.Email]
	pesagensAntes := e.count(`SELECT count(*) FROM pesagens WHERE lote_id = ?`, e.seed.LoteAtivoA)
	mortesAntes := e.count(`SELECT count(*) FROM mortalidades WHERE lote_id = ?`, e.seed.LoteAtivoA)

	// Sem consentimentos: 428 e quais faltam (como no registro por voz).
	r := e.doFoto(atorA, lote, pngDocumento(""), nil)
	assert.Equal(t, http.StatusPreconditionRequired, r.Code, string(r.Body))
	assert.Equal(t, "CONSENTIMENTO_NECESSARIO", r.errCode(t))
	falta := r.json(t)["error"].(map[string]interface{})["details"].(map[string]interface{})["consentimentos_faltando"].([]interface{})
	assert.Len(t, falta, 2)
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.AudioImagem, true, "v1"))
	r = e.doFoto(atorA, lote, pngDocumento(""), nil)
	assert.Equal(t, http.StatusPreconditionRequired, r.Code)
	assert.Equal(t, []interface{}{consentimento.IAExterna},
		r.json(t)["error"].(map[string]interface{})["details"].(map[string]interface{})["consentimentos_faltando"])
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.IAExterna, true, "v1"))

	// Imagem invalida, ausente, grande demais e data invalida.
	assert.Equal(t, http.StatusUnprocessableEntity, e.doFoto(atorA, lote, []byte("isto e um texto, nao uma foto"), nil).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.doFoto(atorA, lote, []byte("ID3\x03\x00\x00\x00\x00\x00\x00audio"), nil).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.doFoto(atorA, lote, nil, nil).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.doFoto(atorA, lote, []byte("RIFF\x24\x00\x00\x00WEBPVP8 \x18\x00\x00\x00"), nil).Code, "WebP fora")
	var enorme bytes.Buffer
	require.NoError(t, png.Encode(&enorme, image.NewGray(image.Rect(0, 0, 4001, 2))))
	r = e.doFoto(atorA, lote, enorme.Bytes(), nil)
	assert.Equal(t, http.StatusUnprocessableEntity, r.Code)
	assert.Contains(t, string(r.Body), "4.000")
	grande := append(pngDocumento(""), bytes.Repeat([]byte{1}, 5<<20)...)
	r = e.doFoto(atorA, lote, grande, nil)
	assert.Equal(t, http.StatusRequestEntityTooLarge, r.Code, string(r.Body))
	assert.Equal(t, "IMAGEM_GRANDE", r.errCode(t))
	assert.Equal(t, http.StatusUnprocessableEntity, e.doFoto(atorA, lote, pngDocumento(""), map[string]string{"data": "08/12/2026"}).Code)
	chamadas := e.count(`SELECT count(*) FROM ai_call_log WHERE finalidade = 'registro_foto'`)
	assert.Zero(t, chamadas, "nada vai a IA antes de validar a imagem")

	// Pesagem (padrao do mock): pesos ave a ave, um duvidoso, evidencia pendente.
	d := expect(t, e.doFoto(atorA, lote, pngDocumento(""), map[string]string{"data": e.hoje()}), http.StatusOK).data(t)
	assert.Equal(t, "pesagem", d["tipo"])
	assert.Equal(t, "ia", d["extracao"])
	assert.Equal(t, true, d["legivel"])
	assert.Equal(t, e.hoje(), d["data"])
	p := d["pesagem"].(map[string]interface{})
	assert.Len(t, p["pesos_g"], 8)
	assert.Equal(t, []interface{}{float64(6)}, p["pesos_confira"])
	assert.Equal(t, e.hoje(), p["data"], "\"hoje\" na folha vira a data de referencia")
	assert.Contains(t, d["aviso"], "Nada foi gravado")
	midiaID, _ := d["midia_id"].(string)
	require.NotEmpty(t, midiaID, "a foto fica como evidencia pendente")
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM midias WHERE id = ? AND contexto = 'documento' AND status = 'pendente' AND lote_id = ?`, midiaID, e.seed.LoteAtivoA))

	// EXIF/GPS nao chega ao storage (nem a IA: o mesmo bytes limpo vai aos dois).
	const segredo = "GPS-SEGREDO-27.1S"
	d = expect(t, e.doFoto(atorA, lote, jpegComExif(segredo), nil), http.StatusOK).data(t)
	var chave string
	require.NoError(t, e.db.Raw(`SELECT object_key FROM midias WHERE id = ?`, d["midia_id"]).Row().Scan(&chave))
	guardada, err := st.ReadPrefix(context.Background(), chave, 10<<20)
	require.NoError(t, err)
	assert.NotContains(t, string(guardada), segredo)
	assert.NotContains(t, string(guardada), "Exif")

	// A chamada de IA fica no log (capacidade de visao, sem o texto do prompt).
	assert.EqualValues(t, 2, e.count(`SELECT count(*) FROM ai_call_log WHERE finalidade = 'registro_foto' AND capacidade = 'vision' AND prompt_nome = 'foto_anotacao' AND sucesso`))

	// Mortalidade: duas linhas com causa da lista unica.
	d = expect(t, e.doFoto(atorA, lote, pngDocumento("mortalidade"), nil), http.StatusOK).data(t)
	assert.Equal(t, "mortalidade", d["tipo"])
	ms := d["mortalidades"].([]interface{})
	require.Len(t, ms, 2)
	assert.Equal(t, "Ascite", ms[0].(map[string]interface{})["causa"])
	assert.Equal(t, []interface{}{"quantidade"}, ms[1].(map[string]interface{})["confira"])

	// Nota de racao: recebimento com tipo a conferir (certeza baixa).
	d = expect(t, e.doFoto(atorA, lote, pngDocumento("racao"), nil), http.StatusOK).data(t)
	assert.Equal(t, "recebimento_racao", d["tipo"])
	assert.Equal(t, true, d["tipo_confira"])
	rc := d["recebimentos"].([]interface{})[0].(map[string]interface{})
	assert.Equal(t, "Inicial", rc["tipo_racao_nome"])
	assert.EqualValues(t, 5000, rc["quantidade_kg"])

	// Ilegivel: responde 200 com legivel=false e mensagem simples.
	d = expect(t, e.doFoto(atorA, lote, pngDocumento("ilegivel"), nil), http.StatusOK).data(t)
	assert.Equal(t, "desconhecido", d["tipo"])
	assert.Equal(t, false, d["legivel"])
	assert.Contains(t, d["aviso"], "Não consegui ler")

	// Nada foi gravado pelas propostas.
	assert.Equal(t, pesagensAntes, e.count(`SELECT count(*) FROM pesagens WHERE lote_id = ?`, e.seed.LoteAtivoA))
	assert.Equal(t, mortesAntes, e.count(`SELECT count(*) FROM mortalidades WHERE lote_id = ?`, e.seed.LoteAtivoA))

	// Confirmar a evidencia pela rota normal de midia a torna ativa.
	c := expect(t, e.do("POST", "/api/v1/midias/"+midiaID+"/confirmar", atorA, nil), http.StatusOK).data(t)
	assert.Equal(t, "ativo", c["status"])

	// O operador (Registro) le e confirma a propria foto.
	opID := e.addOperador()
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), opID, consentimento.AudioImagem, true, "v1"))
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), opID, consentimento.IAExterna, true, "v1"))
	d = expect(t, e.doFoto(atorOperador, lote, pngDocumento(""), nil), http.StatusOK).data(t)
	expect(t, e.do("POST", "/api/v1/midias/"+d["midia_id"].(string)+"/confirmar", atorOperador, nil), http.StatusOK)

	// Autorizacao.
	assert.Equal(t, http.StatusForbidden, e.doFoto(atorVis, lote, pngDocumento(""), nil).Code)
	assert.Equal(t, http.StatusNotFound, e.doFoto(atorB, lote, pngDocumento(""), nil).Code)
	assert.Equal(t, http.StatusUnauthorized, e.doFoto("", lote, pngDocumento(""), nil).Code)
}

// Sem storage a leitura funciona, so sem evidencia.
func TestFotoAnotacao_SemStorage(t *testing.T) {
	e := newEnv(t, devIA)
	uid := e.seed.Usuarios[seed.Produtor1.Email]
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.AudioImagem, true, "v1"))
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.IAExterna, true, "v1"))
	d := expect(t, e.doFoto(atorA, s(e.seed.LoteAtivoA), pngDocumento("mortalidade"), nil), http.StatusOK).data(t)
	assert.Equal(t, "mortalidade", d["tipo"])
	assert.Nil(t, d["midia_id"])
}
