package server

import (
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"gorm.io/gorm"
)

// Testes de integracao do P2-E com o roteador de producao e Postgres real.

func list(t *testing.T, r resp) []interface{} {
	t.Helper()
	l, ok := r.json(t)["data"].([]interface{})
	require.True(t, ok, string(r.Body))
	return l
}

// ── LGPD: aviso, aceite no cadastro, consentimentos ──────────────────────

func TestAviso_PublicoEVersionado(t *testing.T) {
	e := newEnv(t)
	res := e.do("GET", "/api/v1/privacidade/aviso", "", nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Equal(t, privacidade.VersaoAviso, res.data(t)["versao"])
	assert.NotEmpty(t, res.data(t)["secoes"])
}

func TestCadastro_ExigeAceiteDaVersaoVigente(t *testing.T) {
	e := newEnv(t)
	corpo := func(versao interface{}) map[string]interface{} {
		m := map[string]interface{}{"nome": "Novo Produtor", "email": "novo@x.com", "telefone": "49999990000", "senha": "senha-forte-123",
			"aceite_termo_uso_versao": privacidade.VersaoTermoUso}
		if versao != nil {
			m["aceite_privacidade_versao"] = versao
		}
		return m
	}
	res := e.do("POST", "/api/v1/auth/register", "", corpo(nil))
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code, "sem aceite")

	res = e.do("POST", "/api/v1/auth/register", "", corpo("1999-01-01"))
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)
	assert.Equal(t, "AVISO_PRIVACIDADE_NAO_ACEITO", res.errCode(t), "versao antiga")

	res = e.do("POST", "/api/v1/auth/register", "", corpo(privacidade.VersaoAviso))
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))

	var u model.Usuario
	require.NoError(t, e.db.First(&u, "email = ?", "novo@x.com").Error)
	require.NotNil(t, u.TermosVersao)
	assert.Equal(t, privacidade.VersaoAviso, *u.TermosVersao)
	assert.NotNil(t, u.TermosAceitosEm, "o aceite grava quem, quando e qual versao")
}

func TestPrivacidade_StatusAceiteEConsentimentos(t *testing.T) {
	e := newEnv(t)
	require.NoError(t, e.db.Exec(`UPDATE usuarios SET termos_versao = NULL, termos_aceitos_em = NULL WHERE email = ?`, seed.Produtor1.Email).Error)

	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/privacidade/status", "", nil).Code)
	res := e.do("GET", "/api/v1/privacidade/status", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Equal(t, false, res.data(t)["aceite_vigente"])

	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", "/api/v1/privacidade/aceite", atorA, map[string]string{"versao": "x"}).Code)
	require.Equal(t, http.StatusOK, e.do("POST", "/api/v1/privacidade/aceite", atorA, map[string]string{"versao": privacidade.VersaoAviso}).Code)
	assert.Equal(t, true, e.do("GET", "/api/v1/privacidade/status", atorA, nil).data(t)["aceite_vigente"])

	res = e.do("PUT", "/api/v1/privacidade/consentimentos/ia_externa", atorA, map[string]bool{"concedido": true})
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.True(t, e.srv.Consentimentos().Tem(t.Context(), e.seed.Usuarios[seed.Produtor1.Email], "ia_externa"))
	assert.False(t, e.srv.Consentimentos().Tem(t.Context(), e.seed.Usuarios[seed.Produtor2.Email], "ia_externa"), "so vale para quem consentiu")

	res = e.do("GET", "/api/v1/privacidade/consentimentos", atorA, nil)
	itens := list(t, res)
	require.Len(t, itens, 3)
	assert.Equal(t, true, itens[0].(map[string]interface{})["concedido"])

	e.do("PUT", "/api/v1/privacidade/consentimentos/ia_externa", atorA, map[string]bool{"concedido": false})
	assert.False(t, e.srv.Consentimentos().Tem(t.Context(), e.seed.Usuarios[seed.Produtor1.Email], "ia_externa"), "revogacao imediata")

	assert.Equal(t, http.StatusNotFound, e.do("PUT", "/api/v1/privacidade/consentimentos/inventado", atorA, map[string]bool{"concedido": true}).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("PUT", "/api/v1/privacidade/consentimentos/whatsapp", atorA, map[string]string{}).Code, "campo concedido e obrigatorio")
}

func TestConta_ExportarEExcluir(t *testing.T) {
	e := newEnv(t)
	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/auth/account/export", "", nil).Code)

	res := e.do("GET", "/api/v1/auth/account/export", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	d := res.data(t)
	assert.Equal(t, "egranja-export-v1", d["formato"])
	assert.Equal(t, seed.Produtor1.Email, d["perfil"].(map[string]interface{})["email"])
	assert.NotContains(t, string(res.Body), "password_digest")
	assert.NotContains(t, string(res.Body), e.seed.LoteAtivoB.String(), "nada do produtor B")

	// Reautenticacao
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("DELETE", "/api/v1/auth/account", atorA, map[string]string{}).Code)
	res = e.do("DELETE", "/api/v1/auth/account", atorA, map[string]string{"senha": "errada"})
	assert.Equal(t, http.StatusForbidden, res.Code)
	assert.Equal(t, "SENHA_INCORRETA", res.errCode(t))
	assert.Equal(t, http.StatusOK, e.login(seed.Produtor1.Email, seed.Produtor1.Senha).Code, "senha errada nao exclui")

	res = e.do("DELETE", "/api/v1/auth/account", atorA, map[string]string{"senha": seed.Produtor1.Senha})
	require.Equal(t, http.StatusOK, res.Code, string(res.Body))
	assert.Equal(t, http.StatusUnauthorized, e.login(seed.Produtor1.Email, seed.Produtor1.Senha).Code, "a conta nao entra mais")
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/auth/account/export", atorA, nil).Code, "exportar conta anonimizada")

	// Admin nao se exclui por aqui; o produtor B continua intacto.
	res = e.do("DELETE", "/api/v1/auth/account", atorAdmin, map[string]string{"senha": seed.Admin.Senha})
	assert.Equal(t, http.StatusConflict, res.Code)
	assert.Equal(t, "ADMIN_NAO_REMOVIVEL", res.errCode(t))
	assert.Equal(t, http.StatusOK, e.login(seed.Produtor2.Email, seed.Produtor2.Senha).Code)
}

// ── Causas de mortalidade (D25) ──────────────────────────────────────────

func TestCausasMortalidade_ListaUnicaEFK(t *testing.T) {
	e := newEnv(t)
	assert.Equal(t, http.StatusUnauthorized, e.do("GET", "/api/v1/causas-mortalidade", "", nil).Code)

	res := e.do("GET", "/api/v1/causas-mortalidade", atorVis, nil)
	require.Equal(t, http.StatusOK, res.Code)
	porCodigo := map[string]string{}
	for _, it := range list(t, res) {
		m := it.(map[string]interface{})
		porCodigo[m["codigo"].(string)] = m["tipos_aceitos"].(string)
	}
	assert.Len(t, porCodigo, 14) // + Caquetico e Eliminado Outros (D110)
	// As 9 do Flutter (Descarte e Outros entram como Descarte e Outra) e as 8 da especificacao.
	for _, c := range []string{"Natural", "Descarte", "Morte Subita", "Ascite", "Problemas Locomotores", "Desidratacao", "Esmagamento", "Onfalite", "Outra",
		"Indefinida", "Refugo", "Infecciosa"} {
		assert.Contains(t, porCodigo, c)
	}
	assert.Equal(t, "eliminado", porCodigo["Refugo"])
	assert.Equal(t, "eliminado", porCodigo["Descarte"])
	assert.Equal(t, "eliminado", porCodigo["Caquetico"])
	assert.Equal(t, "ambos", porCodigo["Problemas Locomotores"])
	assert.Equal(t, "natural", porCodigo["Natural"])

	// FK: o banco aceita as causas da lista e recusa as demais.
	ins := func(causa string) error {
		return e.db.Exec(`INSERT INTO mortalidades (lote_id, data, quantidade, causa) VALUES (?, '2026-01-01', 1, ?)`, e.seed.LoteAtivoA, causa).Error
	}
	assert.NoError(t, ins("Natural"))
	assert.NoError(t, ins("Descarte"))
	assert.Error(t, ins("Causa Inventada"))
}

// ── Visitantes: documento mascarado, placa por papel, alerta de 48 h ─────

func TestVisitantes_DocumentoMascaradoEPlacaPorPapel(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/granjas/" + s(e.seed.GranjaA) + "/visitantes"
	ontem := time.Now().AddDate(0, 0, -1).Format("2006-01-02")
	res := e.do("POST", base, atorA, map[string]interface{}{
		"nome": "Carlos Veterinario", "documento": "123.456.789-01", "placa_veiculo": "ABC1D23",
		"data_entrada": time.Now().Format("2006-01-02T15:04:05"), "ultimo_contato_aves": ontem,
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	d := res.data(t)
	assert.Equal(t, "***.***.*89-01", d["documento"], "o documento nunca volta inteiro")
	assert.Equal(t, "ABC1D23", d["placa_veiculo"], "dono ve a placa inteira")
	assert.Equal(t, true, d["alerta_48h"], "contato com aves ontem: menos de 48 h")
	assert.NotNil(t, d["horas_desde_contato"])

	// No banco o documento e guardado mascarado (D62).
	var v model.Visitante
	require.NoError(t, e.db.First(&v, "id = ?", d["id"]).Error)
	assert.Equal(t, "***.***.*89-01", *v.Documento)
	assert.NotContains(t, *v.Documento, "123.456")

	achar := func(ator string) map[string]interface{} {
		r := e.do("GET", base, ator, nil)
		require.Equal(t, http.StatusOK, r.Code, ator)
		for _, it := range list(t, r) {
			m := it.(map[string]interface{})
			if m["id"] == d["id"] {
				return m
			}
		}
		t.Fatalf("visitante nao listado para %s", ator)
		return nil
	}
	for _, ator := range []string{atorTec, atorVis} {
		m := achar(ator)
		assert.Equal(t, "****D23", m["placa_veiculo"], "%s ve a placa mascarada", ator)
		assert.Equal(t, true, m["mascarado"], ator)
		assert.Equal(t, "***.***.*89-01", m["documento"])
		assert.NotContains(t, strings.ToLower(string(e.do("GET", base, ator, nil).Body)), "abc1d23")
	}
	assert.Equal(t, "ABC1D23", achar(atorA)["placa_veiculo"])

	// Sem contato informado ou fora da janela: sem alerta.
	res = e.do("POST", base, atorA, map[string]interface{}{
		"nome": "Visitante limpo", "data_entrada": time.Now().Format("2006-01-02T15:04:05"),
		"ultimo_contato_aves": time.Now().AddDate(0, 0, -10).Format("2006-01-02"),
	})
	require.Equal(t, http.StatusCreated, res.Code)
	assert.Equal(t, false, res.data(t)["alerta_48h"])

	// Quem nao pode ver a granja, nao ve visitantes.
	assert.Equal(t, http.StatusNotFound, e.do("GET", base, atorB, nil).Code)
	assert.Equal(t, http.StatusForbidden, e.do("POST", base, atorVis, map[string]interface{}{"nome": "x", "data_entrada": "2026-01-01"}).Code)
}

// ── GTA e carencia (D26, DOM-013, REQ-006) ───────────────────────────────

func TestGTA_CarenciaBloqueiaEJustificativaLibera(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	var lote model.Lote
	require.NoError(t, e.db.First(&lote, "id = ?", e.seed.LoteAtivoA).Error)
	abate := lote.DataPrevistaAbate.Format("2006-01-02")
	gta := func(extra map[string]interface{}) map[string]interface{} {
		m := map[string]interface{}{"direcao": "saida", "procedencia_nome": "Granja Sao Joao", "destino_nome": "Frigorifico Seara", "finalidade": "Abate", "quantidade": 500, "data_abate": abate}
		for k, v := range extra {
			m[k] = v
		}
		return m
	}

	// Sem medicamento: emite.
	res := e.do("POST", base+"/gta", atorA, gta(nil))
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	gtaID := res.data(t)["id"].(string)

	// Medicamento em carencia na data de abate (D26: referencia = data prevista de abate).
	res = e.do("POST", base+"/medicamentos", atorA, map[string]interface{}{
		"data_inicio": lote.DataPrevistaAbate.AddDate(0, 0, -6).Format("2006-01-02"),
		"data_fim":    lote.DataPrevistaAbate.AddDate(0, 0, -2).Format("2006-01-02"),
		"medicamento": "Enrofloxacina", "periodo_carencia_dias": 7,
	})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, true, res.data(t)["em_carencia"])

	res = e.do("POST", base+"/gta", atorA, gta(nil))
	assert.Equal(t, http.StatusConflict, res.Code)
	assert.Equal(t, "LOTE_EM_CARENCIA", res.errCode(t))
	assert.Contains(t, string(res.Body), "Enrofloxacina")

	res = e.do("POST", base+"/gta", atorA, gta(map[string]interface{}{"justificativa_carencia": "Laudo do veterinario responsavel"}))
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))

	// Resumo mostra a carencia e as GTAs; a lista de medicamentos marca em_carencia.
	res = e.do("GET", base+"/gta", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	d := res.data(t)
	assert.Equal(t, true, d["em_carencia"])
	// O seed ja traz a GTA de entrada dos pintos (Onda A); contam-se as de saida.
	saidas := 0
	for _, g := range d["gtas"].([]interface{}) {
		if g.(map[string]interface{})["direcao"] == "saida" {
			saidas++
		}
	}
	assert.Equal(t, 2, saidas)
	assert.Len(t, d["carencia"], 1)

	// Quantidade acima das aves vivas
	res = e.do("POST", base+"/gta", atorA, gta(map[string]interface{}{"quantidade": 10000000, "justificativa_carencia": "x"}))
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code)

	// PDF
	res = e.do("GET", base+"/gta/"+gtaID+"/pdf", atorTec, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.True(t, strings.HasPrefix(string(res.Body), "%PDF-1.4"))
	assert.Equal(t, http.StatusNotFound, e.do("GET", base+"/gta/00000000-0000-0000-0000-000000000000/pdf", atorA, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", "/api/v1/lotes/"+s(e.seed.LoteAtivoB)+"/gta/"+gtaID+"/pdf", atorB, nil).Code, "GTA de outro lote")
	assert.Equal(t, http.StatusNotFound, e.do("GET", base+"/gta/"+gtaID+"/pdf", atorB, nil).Code)

	// Autorizacao: visualizador le mas nao emite; tecnico sem vinculo nem le.
	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/gta", atorVis, gta(nil)).Code)
	assert.Equal(t, http.StatusOK, e.do("GET", base+"/gta/"+gtaID+"/pdf", atorVis, nil).Code)
	assert.Equal(t, http.StatusNotFound, e.do("POST", base+"/gta", atorTecX, gta(nil)).Code)
}

// ── Biosseguridade e vacinas programadas ─────────────────────────────────

func TestBiosseguranca_ChecklistComScore(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/granjas/" + s(e.seed.GranjaA) + "/biosseguranca"

	res := e.do("GET", "/api/v1/biosseguranca/itens", atorVis, nil)
	require.Equal(t, http.StatusOK, res.Code)
	itens := list(t, res)
	require.GreaterOrEqual(t, len(itens), 10)

	respostas := func(conformes int) []map[string]interface{} {
		var out []map[string]interface{}
		for i, it := range itens {
			out = append(out, map[string]interface{}{"codigo": it.(map[string]interface{})["codigo"], "conforme": i < conformes})
		}
		return out
	}
	res = e.do("POST", base, atorA, map[string]interface{}{"data": "2026-03-15", "itens": respostas(len(itens) / 2)})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	assert.Equal(t, 50.0, res.data(t)["score"])

	res = e.do("POST", base, atorA, map[string]interface{}{"data": "2026-03-15", "itens": respostas(3)[:2]})
	assert.Equal(t, http.StatusUnprocessableEntity, res.Code, "faltam itens")

	res = e.do("GET", base, atorTec, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Len(t, list(t, res), 1)
	assert.Equal(t, http.StatusForbidden, e.do("POST", base, atorVis, map[string]interface{}{"data": "2026-03-15", "itens": respostas(1)}).Code)
	assert.Equal(t, http.StatusNotFound, e.do("GET", base, atorB, nil).Code)
}

func TestVacinasProgramadas_FluxoHTTP(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	hoje := time.Now().Format("2006-01-02")

	res := e.do("POST", base+"/vacinas-programadas", atorA, map[string]string{"vacina": "Gumboro", "data_prevista": hoje})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	id := res.data(t)["id"].(string)

	assert.Equal(t, http.StatusForbidden, e.do("POST", base+"/vacinas-programadas", atorVis, map[string]string{"vacina": "x", "data_prevista": hoje}).Code)
	assert.Equal(t, http.StatusUnprocessableEntity, e.do("POST", base+"/vacinas-programadas", atorA, map[string]string{"vacina": "x"}).Code)

	// Registrar a vacinacao da a baixa na programada.
	res = e.do("POST", base+"/vacinacoes", atorA, map[string]string{"data": hoje, "vacina": "gumboro"})
	require.Equal(t, http.StatusCreated, res.Code, string(res.Body))
	itens := list(t, e.do("GET", base+"/vacinas-programadas", atorVis, nil))
	require.Len(t, itens, 1)
	assert.Equal(t, "aplicada", itens[0].(map[string]interface{})["status"])

	assert.Equal(t, http.StatusNotFound, e.do("PATCH", base+"/vacinas-programadas/"+id+"/cancelar", atorA, nil).Code, "aplicada nao cancela")

	// A vacinacao entrou na trilha de auditoria.
	res = e.do("GET", base+"/rastreabilidade/completa", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Contains(t, string(res.Body), `"evento":"vacinacao"`)
}

// ── Trilha de auditoria ponta a ponta (D17, SEC-019) ─────────────────────

func adulterarTrilha(t *testing.T, db *gorm.DB, sql string, args ...interface{}) {
	t.Helper()
	require.NoError(t, db.Transaction(func(tx *gorm.DB) error {
		if err := tx.Exec(`SET LOCAL session_replication_role = replica`).Error; err != nil {
			return err
		}
		return tx.Exec(sql, args...).Error
	}))
}

func TestTrilha_VerificacaoECertificadoHonestos(t *testing.T) {
	e := newEnv(t)
	base := "/api/v1/lotes/" + s(e.seed.LoteAtivoA)
	dia := e.diaDoLote(e.seed.LoteAtivoA, 3)
	require.Equal(t, http.StatusCreated, e.do("POST", base+"/mortalidades", atorA, map[string]interface{}{"data": dia, "quantidade": 3}).Code)
	require.Equal(t, http.StatusCreated, e.do("POST", base+"/vacinacoes", atorA, map[string]string{"data": dia, "vacina": "Newcastle"}).Code)

	res := e.do("GET", base+"/rastreabilidade/verificar", atorVis, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Equal(t, true, res.data(t)["integra"])
	assert.Empty(t, res.data(t)["problemas"])

	res = e.do("GET", base+"/rastreabilidade/certificado", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	c := res.data(t)
	assert.Equal(t, "trilha_de_auditoria", c["tipo"])
	assert.Equal(t, true, c["integra"])
	assert.Equal(t, false, c["ancora_externa"], "nao ha ancora externa")
	assert.NotEmpty(t, c["garantias"])
	assert.Contains(t, strings.ToLower(string(res.Body)), "não tem assinatura nem carimbo de tempo de um terceiro")
	assert.NotContains(t, strings.ToLower(string(res.Body)), "blockchain")

	// Adulteracao direta no banco: a verificacao e o certificado passam a acusar.
	adulterarTrilha(t, e.db, `UPDATE rastreabilidade_chain SET dados_canonicos = '{"quantidade":1}', dados = '{"quantidade":1}'
	    WHERE lote_id = ? AND evento = 'mortalidade'`, e.seed.LoteAtivoA)

	res = e.do("GET", base+"/rastreabilidade/verificar", atorA, nil)
	require.Equal(t, http.StatusOK, res.Code)
	assert.Equal(t, false, res.data(t)["integra"])
	assert.Contains(t, string(res.Body), "HASH_DIVERGENTE")
	assert.Equal(t, false, e.do("GET", base+"/rastreabilidade/certificado", atorA, nil).data(t)["integra"])
	assert.Equal(t, false, e.do("GET", base+"/rastreabilidade/completa", atorA, nil).data(t)["integra"])
	assert.Equal(t, false, e.do("GET", base+"/rastreabilidade", atorA, nil).data(t)["integra"])

	assert.Equal(t, http.StatusNotFound, e.do("GET", base+"/rastreabilidade/verificar", atorB, nil).Code)
}
