package mapa

import (
	"context"
	"net/url"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// limitavel envolve um provedor e devolve ErrLimite (429) quando ligado.
type limitavel struct {
	clima.Provedor
	limite bool
}

func (l *limitavel) Consultar(ctx context.Context, q url.Values) ([]byte, error) {
	if l.limite {
		return nil, clima.ErrLimite
	}
	return l.Provedor.Consultar(ctx, q)
}

func TestGrade_FixtureTemTodasAsVariaveisEFonteSimulada(t *testing.T) {
	om := NovoOpenMeteoComProvedor(clima.NovoFixture(nil), time.Second, time.Hour)
	p := PerfilDe(QualidadeNormal, 10*time.Minute, 19)
	g, err := om.Grade(context.Background(), -27.0964, -52.6183, p)
	require.NoError(t, err)
	assert.Equal(t, clima.FonteFixture, g.Fonte)
	assert.Equal(t, p.GradeN*p.GradeN, g.NX*g.NY)
	require.NotEmpty(t, g.Tempos)
	for _, v := range []string{VarTemperatura, VarUmidade, VarChuva, VarVento, VarU, VarV} {
		require.Len(t, g.Variaveis[v], len(g.Tempos), v)
		for _, x := range g.Variaveis[v][0] {
			require.NotNil(t, x, v)
		}
	}
}

func TestDadosAproximacao_FixtureSemChuva(t *testing.T) {
	om := NovoOpenMeteoComProvedor(clima.NovoFixture(nil), time.Second, time.Hour)
	d, err := om.DadosAproximacao(context.Background(), -27, -52, 50)
	require.NoError(t, err)
	assert.NotEmpty(t, d.Tempos)
	for _, a := range d.Amostras {
		for _, v := range a.MMh {
			require.NotNil(t, v)
			assert.Zero(t, *v)
		}
	}
}

func TestGrade_StaleQuandoProvedorLimitado(t *testing.T) {
	prov := clima.NovoFixture(nil)
	om := NovoOpenMeteoComProvedor(&limitavel{Provedor: prov}, time.Second, time.Hour)
	agora := time.Now()
	om.Now = func() time.Time { return agora }
	p := PerfilDe(QualidadeNormal, 10*time.Minute, 19)
	_, err := om.Grade(context.Background(), -27, -52, p)
	require.NoError(t, err)

	agora = agora.Add(2 * time.Hour) // TTL vencido
	om.Prov.(*limitavel).limite = true
	g, err := om.Grade(context.Background(), -27, -52, p)
	require.NoError(t, err)
	assert.True(t, g.Stale)
}

func TestComFonte(t *testing.T) {
	man := MontarManifest(time.Now(), QualidadeNormal, Local{ID: "g"}, nil, 10*time.Minute, time.Hour, 19, 50)
	assert.Contains(t, man.Atribuicao, AtribuicaoOM)
	novo := comFonte(man, clima.FonteFixture)
	assert.NotContains(t, novo.Atribuicao, AtribuicaoOM)
	assert.Contains(t, novo.Atribuicao, clima.FonteFixture)
	for _, c := range novo.Camadas {
		assert.NotEqual(t, AtribuicaoOM, c.Atribuicao)
	}
	assert.Contains(t, man.Atribuicao, AtribuicaoOM, "o original nao muda")
	assert.Equal(t, man.Atribuicao, comFonte(man, AtribuicaoOM).Atribuicao)
}
