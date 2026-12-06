package cobranca

import (
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

func d(s string) *time.Time {
	t, err := time.Parse("2006-01-02", s)
	if err != nil {
		panic(err)
	}
	return &t
}

func TestAvaliar(t *testing.T) {
	hoje := *d("2026-12-10")
	casos := []struct {
		nome     string
		e        Entrada
		situacao string
		escreve  bool
		aviso    string
	}{
		{"cobranca desligada", Entrada{CobrancaDesligada: true}, SituacaoLivre, true, ""},
		{"trial no prazo", Entrada{Status: StatusTrial, TrialAte: d("2026-12-30")}, SituacaoTrial, true, ""},
		{"trial acabando avisa", Entrada{Status: StatusTrial, TrialAte: d("2026-12-12")}, SituacaoTrial, true, "termina em 3 dias"},
		{"trial ultimo dia", Entrada{Status: StatusTrial, TrialAte: d("2026-12-10")}, SituacaoTrial, true, "1 dia"},
		{"trial acabou na carencia", Entrada{Status: StatusTrial, TrialAte: d("2026-12-05"), CarenciaDias: 7}, SituacaoAvisoPagamento, true, "12/12/2026"},
		{"trial acabou sem carencia", Entrada{Status: StatusTrial, TrialAte: d("2026-12-01"), CarenciaDias: 7}, SituacaoBloqueada, false, "consulta e exportação"},
		{"ativa em dia", Entrada{Status: StatusAtiva}, SituacaoAtiva, true, ""},
		{"ativa fatura vence hoje", Entrada{Status: StatusAtiva, VencidaDesde: d("2026-12-10"), CarenciaDias: 7}, SituacaoAtiva, true, ""},
		{"ativa vencida na carencia", Entrada{Status: StatusAtiva, VencidaDesde: d("2026-12-05"), CarenciaDias: 7}, SituacaoAvisoPagamento, true, "Pague até 12/12/2026"},
		{"ativa vencida no limite da carencia", Entrada{Status: StatusAtiva, VencidaDesde: d("2026-12-03"), CarenciaDias: 7}, SituacaoAvisoPagamento, true, ""},
		{"ativa vencida alem da carencia", Entrada{Status: StatusAtiva, VencidaDesde: d("2026-12-02"), CarenciaDias: 7}, SituacaoBloqueada, false, "fatura vencida"},
		{"carencia zero bloqueia no dia seguinte", Entrada{Status: StatusAtiva, VencidaDesde: d("2026-12-09"), CarenciaDias: 0}, SituacaoBloqueada, false, ""},
		{"patrocinada", Entrada{Status: StatusPatrocinada, Patrocinio: &EntradaPatrocinio{Nome: "Coop"}}, SituacaoPatrocinada, true, ""},
		{"patrocinador vencido na carencia", Entrada{Patrocinio: &EntradaPatrocinio{Nome: "Coop", VencidaDesde: d("2026-12-08")}, CarenciaDias: 7}, SituacaoAvisoPagamento, true, "Coop"},
		{"patrocinador vencido alem", Entrada{Patrocinio: &EntradaPatrocinio{Nome: "Coop", VencidaDesde: d("2026-11-01")}, CarenciaDias: 7}, SituacaoBloqueada, false, "Coop"},
		{"patrocinio ignora fatura propria antiga", Entrada{Status: StatusAtiva, VencidaDesde: d("2026-10-01"), Patrocinio: &EntradaPatrocinio{Nome: "Coop"}}, SituacaoPatrocinada, true, ""},
		{"carencia de patrocinio no prazo", Entrada{Status: StatusCarencia, CarenciaAte: d("2026-12-20")}, SituacaoCarencia, true, "20/12/2026"},
		{"carencia de patrocinio vencida", Entrada{Status: StatusCarencia, CarenciaAte: d("2026-12-09")}, SituacaoBloqueada, false, "patrocínio"},
		{"cancelada dentro do periodo", Entrada{Status: StatusCancelada, PeriodoFim: d("2026-12-20")}, SituacaoAtiva, true, "19/12/2026"},
		{"cancelada fim do periodo", Entrada{Status: StatusCancelada, PeriodoFim: d("2026-12-10")}, SituacaoBloqueada, false, "cancelada"},
		{"cancelada com fatura vencida", Entrada{Status: StatusCancelada, PeriodoFim: d("2026-12-30"), VencidaDesde: d("2026-11-01"), CarenciaDias: 7}, SituacaoBloqueada, false, ""},
	}
	for _, c := range casos {
		t.Run(c.nome, func(t *testing.T) {
			c.e.Hoje = hoje
			r := Avaliar(c.e)
			assert.Equal(t, c.situacao, r.Situacao)
			assert.Equal(t, c.escreve, r.EscritaLiberada)
			if c.aviso != "" {
				assert.Contains(t, r.Aviso, c.aviso)
			}
			if !r.EscritaLiberada {
				// D88: toda mensagem de bloqueio lembra que leitura e exportacao seguem livres.
				assert.True(t, strings.Contains(r.Aviso, "consulta e exportação"), r.Aviso)
			}
		})
	}
}

func TestEscolherFaixa(t *testing.T) {
	i2, i5, i15 := 2, 5, 15
	planos := []PlanoFaixa{
		{ID: "ilim", MaxGalpoes: nil, Preco: 34990},
		{ID: "ate15", MaxGalpoes: &i15, Preco: 19990},
		{ID: "ate2", MaxGalpoes: &i2, Preco: 4990},
		{ID: "ate5", MaxGalpoes: &i5, Preco: 9990},
	}
	cases := map[int]string{0: "ate2", 1: "ate2", 2: "ate2", 3: "ate5", 5: "ate5", 6: "ate15", 15: "ate15", 16: "ilim", 500: "ilim"}
	for n, want := range cases {
		i := EscolherFaixa(planos, n)
		if assert.GreaterOrEqual(t, i, 0, "n=%d", n) {
			assert.Equal(t, want, planos[i].ID, "n=%d", n)
		}
	}
	assert.Equal(t, -1, EscolherFaixa(planos[1:2], 16), "sem plano que comporte")
}

func TestReais(t *testing.T) {
	assert.Equal(t, "R$ 0,00", Reais(0))
	assert.Equal(t, "R$ 49,90", Reais(4990))
	assert.Equal(t, "R$ 1.234,56", Reais(123456))
	assert.Equal(t, "R$ 1.000.000,00", Reais(100000000))
	assert.Equal(t, "-R$ 5,00", Reais(-500))
}

func TestDocumentoValido(t *testing.T) {
	assert.True(t, DocumentoValido("529.982.247-25"))
	assert.True(t, DocumentoValido("11.222.333/0001-81"))
	assert.False(t, DocumentoValido("529.982.247-24"))
	assert.False(t, DocumentoValido("111.111.111-11"))
	assert.False(t, DocumentoValido("11.222.333/0001-80"))
	assert.False(t, DocumentoValido("123"))
	assert.Equal(t, "52998224725", NormalizarDocumento("529.982.247-25"))
}
