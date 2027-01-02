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
	"github.com/google/uuid"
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

// pngLargura e um PNG com a largura que escolhe a leitura simulada do mock.
func pngLargura(largura int) []byte {
	img := image.NewGray(image.Rect(0, 0, largura, 10))
	for i := range img.Pix {
		img.Pix[i] = uint8(i * 7)
	}
	var b bytes.Buffer
	_ = png.Encode(&b, img)
	return b.Bytes()
}

// sem tira as chaves que so servem a tela (conferencia).
func sem(m map[string]interface{}, chaves ...string) map[string]interface{} {
	out := map[string]interface{}{}
	for k, v := range m {
		out[k] = v
	}
	for _, k := range append(chaves, "confira", "marca") {
		delete(out, k)
	}
	return out
}

// D137: as paginas da ficha e a e-GTA pelo mock (sem IA real), com o tipo
// decidido pelo cabecalho e cada proposta aceita pelo sync como veio.
func TestFotoAnotacao_PaginasDaFichaEGTA(t *testing.T) {
	e := newEnvWith(t, nil, devIA)
	loteID := e.seed.LoteAtivoA
	lote := s(loteID)
	uid := e.seed.Usuarios[seed.Produtor1.Email]
	for _, c := range []string{consentimento.AudioImagem, consentimento.IAExterna} {
		require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, c, true, "v1"))
	}
	ler := func(largura int) map[string]interface{} {
		return expect(t, e.doFoto(atorA, lote, pngLargura(largura), map[string]string{"data": e.hoje()}), http.StatusOK).data(t)
	}
	aplicado := func(res []map[string]interface{}) {
		t.Helper()
		for _, r := range res {
			require.Equal(t, "applied", r["status"], "%v", r)
		}
	}

	// e-GTA de entrada.
	d := ler(mock.LarguraGTASimulada)
	assert.Equal(t, "gta", d["tipo"])
	assert.Equal(t, "e-GTA", d["modelo"])
	g := d["gta"].(map[string]interface{})
	assert.Equal(t, "entrada", g["direcao"])
	assert.Equal(t, "PR", g["procedencia_uf"])
	assert.EqualValues(t, 4000, g["quantidade"])
	payload := sem(g)
	payload["lote_id"] = lote
	aplicado(e.pushOps(atorA, syncOp("gta", uuid.New(), payload)))
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM gtas WHERE lote_id = ? AND numero = 'PR 167292 AF' AND direcao = 'entrada' AND femeas = 4000`, loteID))

	// Recebimento dos pintos (pagina 1/4, tipo pelo cabecalho).
	d = ler(mock.LarguraRecebimentoPintosSimulada)
	assert.Equal(t, "recebimento_pintos", d["tipo"])
	assert.EqualValues(t, 1, d["pagina_ficha"])
	rp := d["recebimento_pintos"].(map[string]interface{})
	assert.EqualValues(t, 47, rp["peso_medio_pinto_g"])
	var recID uuid.UUID
	require.NoError(t, e.db.Raw(`SELECT id FROM lote_recebimentos WHERE lote_id = ?`, loteID).Row().Scan(&recID))
	payload = sem(rp, "data", "lido")
	payload["lote_id"] = lote
	aplicado(e.pushOps(atorA, syncOp("lote_recebimento", recID, payload)))
	assert.EqualValues(t, 15, e.count(`SELECT mortos_chegada FROM lote_recebimentos WHERE id = ?`, recID))

	// Cloro e pH (pagina 2/4): o app grava medido_em a partir da data.
	d = ler(mock.LarguraCloroSimulada)
	assert.Equal(t, "cloro_ph", d["tipo"])
	var galpao uuid.UUID
	require.NoError(t, e.db.Raw(`SELECT galpao_id FROM lotes WHERE id = ?`, loteID).Row().Scan(&galpao))
	for _, x := range d["cloro_ph"].([]interface{}) {
		c := sem(x.(map[string]interface{}), "data")
		c["galpao_id"] = s(galpao)
		c["medido_em"] = x.(map[string]interface{})["data"].(string) + "T08:00:00-03:00"
		aplicado(e.pushOps(atorA, syncOp("medicao_cloro", uuid.New(), c)))
	}

	// Hidrometro (pagina 3/4) e medicamento.
	d = ler(mock.LarguraHidrometroSimulada)
	assert.Equal(t, "hidrometro", d["tipo"])
	assert.Len(t, d["hidrometro"], 3)
	d = ler(mock.LarguraMedicamentoSimulada)
	assert.Equal(t, "medicamento", d["tipo"])
	med := sem(d["medicamentos"].([]interface{})[0].(map[string]interface{}))
	med["lote_id"] = lote
	aplicado(e.pushOps(atorA, syncOp("medicamento", uuid.New(), med)))
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM medicamentos WHERE lote_id = ? AND medicamento = 'Enrofloxacina 10%' AND unidade = 'L'`, loteID))

	// Avaliacao tecnica (pagina 4/4): visita com a matriz e as orientacoes.
	d = ler(mock.LarguraAvaliacaoSimulada)
	assert.Equal(t, "avaliacao_tecnica", d["tipo"])
	av := d["avaliacao_tecnica"].(map[string]interface{})
	v := av["visitas"].([]interface{})[0].(map[string]interface{})
	itens := []interface{}{}
	for _, it := range v["avaliacoes"].([]interface{}) {
		itens = append(itens, sem(it.(map[string]interface{})))
	}
	visita := uuid.New()
	aplicado(e.pushOps(atorA, syncOp("visita_tecnica", visita, map[string]interface{}{"lote_id": lote, "modelo": av["modelo"],
		"realizada_em": v["realizada_em"], "avaliacoes": itens})))
	assert.EqualValues(t, 6, e.count(`SELECT count(*) FROM visita_avaliacoes WHERE visita_id = ?`, visita))
	for _, o := range av["orientacoes"].([]interface{}) {
		om := sem(o.(map[string]interface{}))
		om["lote_id"], om["visita_id"] = lote, s(visita)
		aplicado(e.pushOps(atorA, syncOp("orientacao_tecnica", uuid.New(), om)))
	}

	// Grade de mortalidade (pagina 2/4) nos 4 tipos da ficha.
	d = ler(mock.LarguraGradeMortalidadeSimulada)
	assert.Equal(t, "mortalidade", d["tipo"])
	grupos := map[string]bool{}
	for _, x := range d["mortalidades"].([]interface{}) {
		m := x.(map[string]interface{})
		grupos[m["grupo"].(string)] = true
		p := sem(m, "grupo", "causa_lida")
		p["lote_id"] = lote
		aplicado(e.pushOps(atorA, syncOp("mortalidade", uuid.New(), p)))
	}
	assert.Len(t, grupos, 4)
}

// D144: o formulario pede a leitura com tipo_esperado.
func TestFotoAnotacao_TipoEsperado(t *testing.T) {
	e := newEnv(t, devIA)
	uid := e.seed.Usuarios[seed.Produtor1.Email]
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.AudioImagem, true, "v1"))
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.IAExterna, true, "v1"))
	lote := s(e.seed.LoteAtivoA)

	assert.Equal(t, http.StatusUnprocessableEntity,
		e.doFoto(atorA, lote, pngDocumento(""), map[string]string{"tipo_esperado": "gta"}).Code, "so os 3 formularios")

	d := expect(t, e.doFoto(atorA, lote, pngDocumento("racao"), map[string]string{"tipo_esperado": "recebimento_racao"}), http.StatusOK).data(t)
	assert.Equal(t, "recebimento_racao", d["tipo"])
	assert.Equal(t, "recebimento_racao", d["tipo_esperado"])
	assert.Equal(t, true, d["legivel"])
	assert.Equal(t, false, d["tipo_diferente"])

	// Nota de racao no formulario de mortalidade: outro tipo, nada para preencher.
	d = expect(t, e.doFoto(atorA, lote, pngDocumento("racao"), map[string]string{"tipo_esperado": "mortalidade"}), http.StatusOK).data(t)
	assert.Equal(t, "mortalidade", d["tipo"])
	assert.Equal(t, false, d["legivel"])
	assert.Equal(t, true, d["tipo_diferente"])
	assert.Contains(t, d["aviso"], "não parece ser de mortalidade")

	// Sem tipo_esperado: como antes.
	d = expect(t, e.doFoto(atorA, lote, pngDocumento("racao"), nil), http.StatusOK).data(t)
	assert.Equal(t, "recebimento_racao", d["tipo"])
	assert.Equal(t, false, d["tipo_diferente"])
	_, tem := d["tipo_esperado"]
	assert.False(t, tem)
}

// D144: a folha com muitas caixas chega inteira ao formulario de pesagem.
func TestFotoAnotacao_PesagemEmCaixas(t *testing.T) {
	e := newEnv(t, devIA)
	uid := e.seed.Usuarios[seed.Produtor1.Email]
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.AudioImagem, true, "v1"))
	require.NoError(t, e.srv.Consentimentos().Definir(context.Background(), uid, consentimento.IAExterna, true, "v1"))
	img := image.NewGray(image.Rect(0, 0, mock.LarguraPesagemLoteSimulada, 10))
	var b bytes.Buffer
	require.NoError(t, png.Encode(&b, img))
	d := expect(t, e.doFoto(atorA, s(e.seed.LoteAtivoA), b.Bytes(), map[string]string{"tipo_esperado": "pesagem"}), http.StatusOK).data(t)
	assert.Equal(t, "pesagem", d["tipo"])
	p := d["pesagem"].(map[string]interface{})
	assert.Len(t, p["grupos"], 12)
	assert.EqualValues(t, 1200, p["tara_g"])
	assert.EqualValues(t, 10, p["aves_por_grupo"])
	g := p["grupos"].([]interface{})[0].(map[string]interface{})
	assert.EqualValues(t, 25400, g["peso_total_g"])
}
