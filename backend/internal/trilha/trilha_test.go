package trilha_test

import (
	"context"
	"encoding/json"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"
)

// ── Unidade (sem banco): usam CalculaHash e Verificar de producao ──────────

var loteX = uuid.MustParse("11111111-1111-1111-1111-111111111111")

// montar encadeia elos pelo mesmo caminho da producao: Canonicalizar +
// CalculaHash, com seq e hash anterior preenchidos.
func montar(t *testing.T, eventos ...map[string]interface{}) []model.RastreabilidadeChain {
	t.Helper()
	var out []model.RastreabilidadeChain
	base := time.Date(2026, 3, 1, 10, 0, 0, 123456789, time.UTC) // nanos serao truncados em us
	for i, dados := range eventos {
		canon, err := trilha.Canonicalizar(dados)
		require.NoError(t, err)
		e := model.RastreabilidadeChain{
			LoteID: loteX, Seq: int64(i + 1), Evento: fmt.Sprintf("evento%d", i+1),
			Dados: json.RawMessage(canon), DadosCanonicos: canon,
			CreatedAt: base.Add(time.Duration(i) * time.Minute).Truncate(time.Microsecond),
		}
		if i > 0 {
			h := out[i-1].HashAtual
			e.HashAnterior = &h
		}
		e.HashAtual = e.CalculaHash()
		out = append(out, e)
	}
	return out
}

func tresEventos(t *testing.T) []model.RastreabilidadeChain {
	return montar(t,
		map[string]interface{}{"quantidade": 10000, "tipo": "Misto"},
		map[string]interface{}{"quantidade": 12, "causa": "Ascite"},
		map[string]interface{}{"aves_entregues": 9500},
	)
}

func codigos(r trilha.Resultado) []string {
	var out []string
	for _, p := range r.Problemas {
		out = append(out, p.Codigo)
	}
	return out
}

func TestCanonicalizar_OrdenaChavesEPreservaNumeros(t *testing.T) {
	a, err := trilha.Canonicalizar(map[string]interface{}{"b": 1, "a": map[string]interface{}{"z": 1.5, "y": "x"}})
	require.NoError(t, err)
	b, err := trilha.Canonicalizar(json.RawMessage(`{ "a": {"y":"x","z":1.5}, "b": 1 }`))
	require.NoError(t, err)
	assert.Equal(t, a, b, "mesma semantica, mesmos bytes")
	assert.Equal(t, `{"a":{"y":"x","z":1.5},"b":1}`, a)

	grande, err := trilha.Canonicalizar(map[string]interface{}{"n": json.Number("12345678901234567890")})
	require.NoError(t, err)
	assert.Equal(t, `{"n":12345678901234567890}`, grande, "numeros nao passam por float64")
}

func TestCalculaHash_DeterministicoETruncaMicrossegundos(t *testing.T) {
	cadeia := tresEventos(t)
	e := cadeia[1]
	assert.Equal(t, e.CalculaHash(), e.CalculaHash())
	assert.Len(t, e.HashAtual, 64)

	// O mesmo instante com nanossegundos extras produz o mesmo hash: o banco
	// guarda microssegundos, e o recalculo na verificacao precisa bater.
	com := e
	com.CreatedAt = e.CreatedAt.Add(789 * time.Nanosecond)
	assert.Equal(t, e.CalculaHash(), com.CalculaHash())

	// Qualquer campo que entra no hash o altera.
	mudou := e
	mudou.Seq++
	assert.NotEqual(t, e.CalculaHash(), mudou.CalculaHash())
	mudou = e
	mudou.Evento = "outro"
	assert.NotEqual(t, e.CalculaHash(), mudou.CalculaHash())
	mudou = e
	mudou.DadosCanonicos = `{"quantidade":13,"causa":"Ascite"}`
	assert.NotEqual(t, e.CalculaHash(), mudou.CalculaHash())
	mudou = e
	h := "x"
	mudou.HashAnterior = &h
	assert.NotEqual(t, e.CalculaHash(), mudou.CalculaHash())
}

func TestVerificar_CadeiaIntegra(t *testing.T) {
	r := trilha.Verificar(loteX, tresEventos(t))
	assert.True(t, r.Integra, "%v", r.Problemas)
	assert.Equal(t, 3, r.TotalElos)
	assert.NotEmpty(t, r.HashRaiz)
	assert.NotEqual(t, r.HashRaiz, r.HashFinal)

	vazia := trilha.Verificar(loteX, nil)
	assert.True(t, vazia.Integra)
	assert.Equal(t, 0, vazia.TotalElos)
}

func TestVerificar_DetectaAdulteracao(t *testing.T) {
	t.Run("dados canonicos alterados", func(t *testing.T) {
		c := tresEventos(t)
		c[1].DadosCanonicos = `{"causa":"Ascite","quantidade":1}`
		r := trilha.Verificar(loteX, c)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(r), trilha.ProblemaHash)
	})
	t.Run("copia jsonb alterada com hash intacto", func(t *testing.T) {
		c := tresEventos(t)
		c[0].Dados = json.RawMessage(`{"quantidade":99999,"tipo":"Misto"}`)
		r := trilha.Verificar(loteX, c)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(r), trilha.ProblemaDados)
	})
	t.Run("hash do elo trocado", func(t *testing.T) {
		c := tresEventos(t)
		c[1].HashAtual = c[0].HashAtual
		r := trilha.Verificar(loteX, c)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(r), trilha.ProblemaHash)
		assert.Contains(t, codigos(r), trilha.ProblemaEncadeamento, "o proximo elo aponta para o hash antigo")
	})
	t.Run("elo removido do meio", func(t *testing.T) {
		c := tresEventos(t)
		c = []model.RastreabilidadeChain{c[0], c[2]}
		r := trilha.Verificar(loteX, c)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(r), trilha.ProblemaSequencia)
		assert.Contains(t, codigos(r), trilha.ProblemaEncadeamento)
	})
	t.Run("elos reordenados", func(t *testing.T) {
		c := tresEventos(t)
		c[0], c[1] = c[1], c[0]
		assert.False(t, trilha.Verificar(loteX, c).Integra)
	})
	t.Run("data do elo alterada", func(t *testing.T) {
		c := tresEventos(t)
		c[2].CreatedAt = c[2].CreatedAt.Add(time.Hour)
		assert.Contains(t, codigos(trilha.Verificar(loteX, c)), trilha.ProblemaHash)
	})
	t.Run("elo de outro lote", func(t *testing.T) {
		c := tresEventos(t)
		assert.False(t, trilha.Verificar(uuid.New(), c).Integra)
	})
	t.Run("primeiro elo com hash anterior", func(t *testing.T) {
		c := tresEventos(t)
		h := "abc"
		c[0].HashAnterior = &h
		assert.False(t, trilha.Verificar(loteX, c).Integra)
	})
}

// ── Integracao (Postgres real) ──────────────────────────────────────────

type amb struct {
	db   *gorm.DB
	svc  *trilha.Service
	lote uuid.UUID
}

func novoAmb(t *testing.T) *amb {
	t.Helper()
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)
	return &amb{db: db, svc: trilha.New(db, logging.Discard()), lote: res.LoteFinalA}
}

// adulterar executa SQL sem os triggers (superusuario com replica role), como
// faria quem tem acesso direto ao banco.
func (a *amb) adulterar(t *testing.T, sql string, args ...interface{}) {
	t.Helper()
	require.NoError(t, a.db.Transaction(func(tx *gorm.DB) error {
		if err := tx.Exec(`SET LOCAL session_replication_role = replica`).Error; err != nil {
			return err
		}
		return tx.Exec(sql, args...).Error
	}))
}

func (a *amb) verificar(t *testing.T) *trilha.Resultado {
	t.Helper()
	r, _, err := a.svc.Verificar(context.Background(), a.lote)
	require.NoError(t, err)
	return r
}

func TestTrilha_RegistrarEVerificar(t *testing.T) {
	a := novoAmb(t)
	require.NoError(t, a.svc.RegistrarEvento(a.lote, "vacinacao", map[string]interface{}{"vacina": "Gumboro", "data": "2026-03-10"}))
	require.NoError(t, a.svc.RegistrarEvento(a.lote, "mortalidade", map[string]interface{}{"quantidade": 7}))

	cadeia, err := a.svc.Cadeia(context.Background(), a.lote)
	require.NoError(t, err)
	require.GreaterOrEqual(t, len(cadeia), 2)
	for i, c := range cadeia {
		assert.Equal(t, int64(i+1), c.Seq)
	}
	assert.True(t, a.verificar(t).Integra, "hashes gravados pelo banco batem com o recalculo (microssegundos)")
}

// GO-006: duas gravacoes simultaneas nao criam fork.
func TestTrilha_ConcorrenciaNaoCriaFork(t *testing.T) {
	a := novoAmb(t)
	const n = 25
	var wg sync.WaitGroup
	erros := make(chan error, n)
	for i := 0; i < n; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			erros <- a.svc.RegistrarEvento(a.lote, "evento", map[string]interface{}{"i": i})
		}(i)
	}
	wg.Wait()
	close(erros)
	for err := range erros {
		require.NoError(t, err)
	}

	cadeia, err := a.svc.Cadeia(context.Background(), a.lote)
	require.NoError(t, err)
	seqs := map[int64]bool{}
	for _, c := range cadeia {
		assert.False(t, seqs[c.Seq], "seq %d duplicada", c.Seq)
		seqs[c.Seq] = true
	}
	r := a.verificar(t)
	assert.True(t, r.Integra, "%v", r.Problemas)
	assert.Equal(t, len(cadeia), int(cadeia[len(cadeia)-1].Seq), "sem buracos")
}

func TestTrilha_BancoRecusaForkEUpdate(t *testing.T) {
	a := novoAmb(t)
	require.NoError(t, a.svc.RegistrarEvento(a.lote, "x", map[string]interface{}{"a": 1}))

	// UNIQUE (lote_id, seq): um segundo elo com o mesmo seq e recusado.
	err := a.db.Exec(`INSERT INTO rastreabilidade_chain (lote_id, seq, evento, dados, dados_canonicos, hash_atual)
	                  VALUES (?, 1, 'fork', '{}', '{}', 'h')`, a.lote).Error
	assert.Error(t, err, "fork com o mesmo seq")

	// Somente insercao: UPDATE e DELETE sao recusados.
	assert.Error(t, a.db.Exec(`UPDATE rastreabilidade_chain SET evento = 'y' WHERE lote_id = ?`, a.lote).Error)
	assert.Error(t, a.db.Exec(`DELETE FROM rastreabilidade_chain WHERE lote_id = ?`, a.lote).Error)
}

// SEC-019: teste de adulteracao no banco.
func TestTrilha_AdulteracaoNoBancoEDetectada(t *testing.T) {
	novo := func(t *testing.T) *amb {
		a := novoAmb(t)
		for i := 0; i < 3; i++ {
			require.NoError(t, a.svc.RegistrarEvento(a.lote, "evento", map[string]interface{}{"quantidade": 100 + i}))
		}
		require.True(t, a.verificar(t).Integra)
		return a
	}
	meio := `(SELECT id FROM rastreabilidade_chain WHERE lote_id = ? ORDER BY seq DESC LIMIT 1 OFFSET 1)`

	t.Run("altera so o jsonb dos dados", func(t *testing.T) {
		a := novo(t)
		a.adulterar(t, `UPDATE rastreabilidade_chain SET dados = '{"quantidade": 1}' WHERE id = `+meio, a.lote)
		r := a.verificar(t)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(*r), trilha.ProblemaDados)
	})
	t.Run("altera os dados canonicos sem refazer o hash", func(t *testing.T) {
		a := novo(t)
		a.adulterar(t, `UPDATE rastreabilidade_chain SET dados_canonicos = '{"quantidade":1}', dados = '{"quantidade":1}' WHERE id = `+meio, a.lote)
		r := a.verificar(t)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(*r), trilha.ProblemaHash)
	})
	t.Run("apaga um elo do meio", func(t *testing.T) {
		a := novo(t)
		a.adulterar(t, `DELETE FROM rastreabilidade_chain WHERE id = `+meio, a.lote)
		r := a.verificar(t)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(*r), trilha.ProblemaSequencia)
	})
	t.Run("refaz o hash do elo alterado mas nao o dos seguintes", func(t *testing.T) {
		a := novo(t)
		cadeia, err := a.svc.Cadeia(context.Background(), a.lote)
		require.NoError(t, err)
		alvo := cadeia[len(cadeia)-2]
		alvo.DadosCanonicos = `{"quantidade":1}`
		alvo.Dados = json.RawMessage(alvo.DadosCanonicos)
		alvo.HashAtual = alvo.CalculaHash()
		a.adulterar(t, `UPDATE rastreabilidade_chain SET dados = ?::jsonb, dados_canonicos = ?, hash_atual = ? WHERE id = ?`,
			alvo.DadosCanonicos, alvo.DadosCanonicos, alvo.HashAtual, alvo.ID)
		r := a.verificar(t)
		assert.False(t, r.Integra)
		assert.Contains(t, codigos(*r), trilha.ProblemaEncadeamento, "o elo seguinte aponta para o hash antigo")
	})
}

func TestTrilha_RegistrarNaTransacaoDoChamador(t *testing.T) {
	a := novoAmb(t)
	before, _ := a.svc.Cadeia(context.Background(), a.lote)

	// Se a transacao do negocio falha, o evento some junto (nada de buraco).
	err := a.db.Transaction(func(tx *gorm.DB) error {
		if err := a.svc.RegistrarEventoTx(tx, a.lote, "x", map[string]interface{}{"a": 1}); err != nil {
			return err
		}
		return fmt.Errorf("falha do negocio")
	})
	require.Error(t, err)
	depois, _ := a.svc.Cadeia(context.Background(), a.lote)
	assert.Len(t, depois, len(before))
	assert.True(t, a.verificar(t).Integra)
}
