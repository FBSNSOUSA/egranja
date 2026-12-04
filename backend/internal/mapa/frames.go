package mapa

import (
	"errors"
	"time"
)

// Qualidade do manifest: normal ou baixa (modo internet ruim).
type Qualidade string

// Qualidades aceitas.
const (
	QualidadeNormal Qualidade = "normal"
	QualidadeBaixa  Qualidade = "baixa"
)

// ParseQualidade aceita "baixa"; qualquer outro valor vira normal.
func ParseQualidade(s string) Qualidade {
	if s == string(QualidadeBaixa) {
		return QualidadeBaixa
	}
	return QualidadeNormal
}

// Perfil reune os parametros que mudam com a qualidade.
type Perfil struct {
	FramesNuvens    int           // quantos frames de satelite
	PassoNuvens     time.Duration // multiplo do intervalo da GIBS
	MaxZoomNuvens   int           // zoom maximo pedido a GIBS
	MaxZoomBase     int
	GradeN          int // pontos por lado da grade
	GradeRaioGraus  float64
	HorasPassado    int
	HorasPrevisao   int
	Particulas      bool
	Animar          bool
	MaxFramesAnimar int
}

// PerfilDe devolve o perfil da qualidade. maxBase e o zoom maximo do mapa base.
func PerfilDe(q Qualidade, intervalo time.Duration, maxBase int) Perfil {
	if q == QualidadeBaixa {
		return Perfil{
			FramesNuvens: 4, PassoNuvens: 3 * intervalo, MaxZoomNuvens: 5, MaxZoomBase: min(maxBase, 13),
			GradeN: 5, GradeRaioGraus: 1.2, HorasPassado: 2, HorasPrevisao: 12,
			Particulas: false, Animar: false, MaxFramesAnimar: 6,
		}
	}
	return Perfil{
		FramesNuvens: 12, PassoNuvens: intervalo, MaxZoomNuvens: 7, MaxZoomBase: maxBase,
		GradeN: 7, GradeRaioGraus: 1.5, HorasPassado: 6, HorasPrevisao: 24,
		Particulas: true, Animar: true, MaxFramesAnimar: 36,
	}
}

// FramesGIBS devolve os instantes dos frames de satelite, do mais antigo ao
// mais novo. O mais novo e now - latencia arredondado para baixo ao intervalo.
func FramesGIBS(now time.Time, latencia, intervalo, passo time.Duration, n int) []time.Time {
	if intervalo <= 0 || n <= 0 {
		return nil
	}
	if passo < intervalo {
		passo = intervalo
	}
	ultimo := now.UTC().Add(-latencia).Truncate(intervalo)
	out := make([]time.Time, n)
	for i := 0; i < n; i++ {
		out[n-1-i] = ultimo.Add(-time.Duration(i) * passo)
	}
	return out
}

// JanelaTempoGIBS e o passado maximo aceito pelo proxy de nuvens (evita que
// o cache seja enchido com instantes arbitrarios).
const JanelaTempoGIBS = 24 * time.Hour

// ErrTempoInvalido indica instante fora da grade ou da janela aceita.
var ErrTempoInvalido = errors.New("mapa: instante invalido")

// ValidarTempoGIBS aceita so instantes alinhados ao intervalo, no passado e
// dentro de JanelaTempoGIBS.
func ValidarTempoGIBS(s string, now time.Time, intervalo time.Duration) (time.Time, error) {
	t, err := time.Parse(time.RFC3339, s)
	if err != nil {
		return time.Time{}, ErrTempoInvalido
	}
	t = t.UTC()
	if intervalo > 0 && !t.Truncate(intervalo).Equal(t) {
		return time.Time{}, ErrTempoInvalido
	}
	if t.After(now) || now.Sub(t) > JanelaTempoGIBS {
		return time.Time{}, ErrTempoInvalido
	}
	return t, nil
}
