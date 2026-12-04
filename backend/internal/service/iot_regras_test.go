package service

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestValidarLeitura(t *testing.T) {
	agora := time.Date(2026, 6, 1, 12, 0, 0, 0, time.UTC)
	assert.NoError(t, ValidarLeitura("temperatura", 25, agora, agora))
	assert.ErrorIs(t, ValidarLeitura("temperatura", 900, agora, agora), ErrLeituraImplausvel)
	assert.ErrorIs(t, ValidarLeitura("umidade", -5, agora, agora), ErrLeituraImplausvel)
	assert.ErrorIs(t, ValidarLeitura("co2", 100, agora, agora), ErrLeituraImplausvel)
	assert.ErrorIs(t, ValidarLeitura("radiacao", 1, agora, agora), ErrLeituraTipo)
	assert.ErrorIs(t, ValidarLeitura("temperatura", 25, agora.Add(-25*time.Hour), agora), ErrLeituraForaJanela)
	assert.ErrorIs(t, ValidarLeitura("temperatura", 25, agora.Add(6*time.Minute), agora), ErrLeituraForaJanela)
	assert.NoError(t, ValidarLeitura("temperatura", 25, agora.Add(4*time.Minute), agora))
}

// IOT-019 / DOM-014: limiar de temperatura pela faixa ideal da idade (§5.5).
func TestLimitesSensor_PorIdade(t *testing.T) {
	pinto, _ := LimitesSensor("temperatura", 3) // ideal 32-33
	r, lim := pinto.Violacao(25)                // frio critico para pintinho
	assert.Equal(t, "baixo", r)
	assert.Equal(t, 28.0, lim)
	r, _ = pinto.Violacao(34) // normal para pintinho
	assert.Empty(t, r)

	semana3, _ := LimitesSensor("temperatura", 18) // ideal 25-27
	assert.Equal(t, 30.0, *semana3.Alto)
	assert.Equal(t, 21.0, *semana3.Baixo)

	adulto, _ := LimitesSensor("temperatura", 40) // ideal 18-21
	r, lim = adulto.Violacao(31)                  // estresse: antes nao alertava
	assert.Equal(t, "alto", r)
	assert.Equal(t, 24.0, lim)
	r, _ = adulto.Violacao(20)
	assert.Empty(t, r)

	for idade := 8; idade <= 60; idade++ {
		l, _ := LimitesSensor("temperatura", idade)
		assert.LessOrEqual(t, *l.Alto, 33.0, "especificacao: nunca acima de 33 C (idade %d)", idade)
	}

	semLote, _ := LimitesSensor("temperatura", -1)
	r, _ = semLote.Violacao(5)
	assert.Empty(t, r, "sem lote nao ha alerta de frio")
	r, lim = semLote.Violacao(34)
	assert.Equal(t, "alto", r)
	assert.Equal(t, 33.0, lim)

	nh3, _ := LimitesSensor("nh3", 10)
	r, _ = nh3.Violacao(21)
	assert.Equal(t, "alto", r)
	_, ok := LimitesSensor("luminosidade", 10)
	assert.False(t, ok)
}

func TestLimite_Histerese(t *testing.T) {
	l, _ := LimitesSensor("temperatura", 30) // ideal 20-22: alto 25, histerese 1
	assert.False(t, l.Normalizou("alto", 24.5), "ainda dentro da histerese")
	assert.True(t, l.Normalizou("alto", 24))
	l2, _ := LimitesSensor("temperatura", 3) // baixo 28
	assert.False(t, l2.Normalizou("baixo", 28.5))
	assert.True(t, l2.Normalizou("baixo", 29))
}

func TestConfirmarViolacao_Debounce(t *testing.T) {
	agora := time.Date(2026, 6, 1, 12, 0, 0, 0, time.UTC)
	s := &IoTService{suspeita: map[string]suspeita{}, now: func() time.Time { return agora }}
	g := uuid.New()
	assert.False(t, s.confirmarViolacao(g, "temperatura", "alto"), "1a leitura nao abre")
	assert.True(t, s.confirmarViolacao(g, "temperatura", "alto"), "2a leitura abre")

	g2 := uuid.New()
	assert.False(t, s.confirmarViolacao(g2, "nh3", "alto"))
	agora = agora.Add(11 * time.Minute)
	delete(s.suspeita, chaveSuspeita(g2, "nh3", "alto"))
	s.suspeita[chaveSuspeita(g2, "nh3", "alto")] = suspeita{desde: agora.Add(-11 * time.Minute), n: 0}
	assert.True(t, s.confirmarViolacao(g2, "nh3", "alto"), "violacao que persiste 10 min abre")
}

func TestParseTopicoEPayload(t *testing.T) {
	g := uuid.New()
	id, suf, err := ParseTopico("egranja/", "egranja/"+g.String()+"/leituras")
	require.NoError(t, err)
	assert.Equal(t, g, id)
	assert.Equal(t, "leituras", suf)
	_, _, err = ParseTopico("egranja/", "egranja/nao-uuid/leituras")
	assert.Error(t, err)
	_, _, err = ParseTopico("egranja/", "outro/"+g.String()+"/leituras")
	assert.Error(t, err)
	_, _, err = ParseTopico("fazenda/egranja/", "fazenda/egranja/"+g.String()+"/temperatura")
	assert.NoError(t, err, "prefixo com mais de um nivel (IOT-009)")

	p, err := PayloadDoTopico("leituras", []byte(`{"temperatura":27.5,"amonia":12,"timestamp":"2026-06-01T12:00:00Z"}`))
	require.NoError(t, err)
	v := p.Valores()
	assert.Equal(t, 27.5, v["temperatura"])
	assert.Equal(t, 12.0, v["nh3"])

	p, err = PayloadDoTopico("umidade", []byte("63.2"))
	require.NoError(t, err)
	assert.Equal(t, 63.2, p.Valores()["umidade"])
	p, err = PayloadDoTopico("co2", []byte(`{"valor":1200,"bateria":80}`))
	require.NoError(t, err)
	assert.Equal(t, 1200.0, p.Valores()["co2"])
	assert.Equal(t, 80, *p.Bateria)
	_, err = PayloadDoTopico("radiacao", []byte("1"))
	assert.Error(t, err)
}

// INT-018: o tipo vem do conteudo.
func TestDetectarTipoMidia(t *testing.T) {
	png := []byte("\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR")
	jpg := []byte("\xff\xd8\xff\xe0\x00\x10JFIF\x00")
	mp3 := []byte("ID3\x03\x00\x00\x00\x00\x00\x00")
	ogg := []byte("OggS\x00\x02\x00\x00\x00\x00\x00\x00\x00\x00")
	m4a := []byte("\x00\x00\x00\x1cftypM4A\x00\x00\x00\x00M4A mp42isom")
	webm := []byte("\x1a\x45\xdf\xa3\x9f\x42\x86\x81\x01\x42\xf7\x81\x01\x42\xf2\x81\x04\x42\xf3\x81\x08\x42\x82\x84webm")
	cases := []struct {
		head []byte
		decl string
		want string
	}{
		{png, "image/jpeg", "image/png"},
		{jpg, "", "image/jpeg"},
		{mp3, "audio/mpeg", "audio/mpeg"},
		{ogg, "audio/ogg", "audio/ogg"},
		{m4a, "audio/mp4", "audio/mp4"},
		{webm, "audio/webm", "audio/webm"},
	}
	for _, c := range cases {
		got, err := DetectarTipoMidia(c.head, c.decl)
		require.NoError(t, err, c.want)
		assert.Equal(t, c.want, got)
	}
	_, err := DetectarTipoMidia([]byte("<html><script>"), "image/png")
	assert.ErrorIs(t, err, ErrMidiaTipo)
	_, err = DetectarTipoMidia([]byte("%PDF-1.4"), "image/png")
	assert.ErrorIs(t, err, ErrMidiaTipo)
	_, err = DetectarTipoMidia(m4a, "video/mp4")
	assert.ErrorIs(t, err, ErrMidiaTipo, "video nao e aceito")
}
