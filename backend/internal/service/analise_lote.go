package service

import (
	"errors"
	"fmt"
	"math"
	"sort"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
)

// REQ-007: predicao de peso e deteccao de anomalias. A regra e estatistica e
// vive aqui, em funcoes puras e testadas; o texto da IA (analise_service.go) e
// so uma explicacao opcional por cima destes numeros.

// ErrDadosInsuficientes indica que nao ha pesagem aproveitavel para prever.
var ErrDadosInsuficientes = errors.New("analise: dados insuficientes")

// Niveis de confianca da predicao.
const (
	ConfiancaAlta  = "alta"
	ConfiancaMedia = "media"
	ConfiancaBaixa = "baixa"
)

// PontoPeso e uma pesagem (peso medio do dia) na idade em dias.
type PontoPeso struct {
	Idade int
	PesoG float64
	Peso  float64 // ponderacao por quantidade pesada; 0 vale 1
}

// PontoCurva e um ponto da curva prevista.
type PontoCurva struct {
	Idade     int      `json:"idade"`
	PesoG     float64  `json:"peso_g"`
	PadraoG   *float64 `json:"padrao_g,omitempty"`
	Observado bool     `json:"observado"`
}

// PredicaoPeso e o resultado de PreverPeso. Pesos em gramas.
type PredicaoPeso struct {
	IdadeAlvo       int          `json:"idade_alvo"`
	PesoPrevistoG   float64      `json:"peso_previsto_g"`
	BandaMinG       float64      `json:"banda_min_g"`
	BandaMaxG       float64      `json:"banda_max_g"`
	PesoPadraoG     *float64     `json:"peso_padrao_g,omitempty"`
	DesvioPadraoPct *float64     `json:"desvio_padrao_pct,omitempty"`
	FatorAjuste     float64      `json:"fator_ajuste"` // peso real / padrao (1 = igual ao benchmark)
	Confianca       string       `json:"confianca"`
	ConfiancaPct    int          `json:"confianca_pct"`
	PesagensUsadas  int          `json:"pesagens_usadas"`
	UltimaIdade     int          `json:"ultima_idade"`
	Metodo          string       `json:"metodo"`
	Curva           []PontoCurva `json:"curva"`
}

type razao struct {
	idade int
	r     float64
	w     float64
}

type razaoAcc struct{ soma, w float64 }

// PreverPeso ajusta a curva de benchmark da linhagem as pesagens: calcula a
// razao peso/padrao de cada pesagem, projeta a razao ate a idade alvo
// (media ponderada pela recencia com 1-2 pontos; reta de minimos quadrados
// ponderados, com inclinacao amortecida em 50% alem da ultima pesagem, com 3
// ou mais) e multiplica pela curva padrao da idade alvo. A banda e +-1,64
// desvio-padrao dos residuos (minimo de 2% do padrao). Confianca (0-100) soma:
// pontos (ate 50), recencia da ultima pesagem (ate 30), dispersao (ate 20) e
// desconta a distancia ate o alvo (1 ponto por dia alem de 7).
func PreverPeso(linhagem string, pesagens []PontoPeso, idadeAlvo int) (*PredicaoPeso, error) {
	porDia := map[int]*razaoAcc{}
	for _, p := range pesagens {
		if p.Idade < 1 || p.PesoG <= 0 {
			continue
		}
		pad := benchmark.GetPesoPadrao(linhagem, p.Idade)
		if pad == nil || *pad <= 0 {
			continue
		}
		w := p.Peso
		if w <= 0 {
			w = 1
		}
		a := porDia[p.Idade]
		if a == nil {
			a = &razaoAcc{}
			porDia[p.Idade] = a
		}
		a.soma += p.PesoG / *pad * w
		a.w += w
	}
	if len(porDia) == 0 {
		return nil, ErrDadosInsuficientes
	}
	var rs []razao
	for idade, a := range porDia {
		rs = append(rs, razao{idade: idade, r: a.soma / a.w})
	}
	sort.Slice(rs, func(i, j int) bool { return rs[i].idade < rs[j].idade })
	ultima := rs[len(rs)-1].idade
	// Peso por recencia: cai pela metade a cada 7 dias de distancia da ultima pesagem.
	for i := range rs {
		rs[i].w = math.Pow(2, -float64(ultima-rs[i].idade)/7)
	}

	n := len(rs)
	var fator float64
	metodo := "media ponderada da razao peso/padrao"
	if n < 3 {
		var sw, swr float64
		for _, x := range rs {
			sw += x.w
			swr += x.w * x.r
		}
		fator = swr / sw
	} else {
		metodo = "tendencia da razao peso/padrao (minimos quadrados ponderados)"
		var sw, sx, sy, sxx, sxy float64
		for _, x := range rs {
			xi := float64(x.idade)
			sw += x.w
			sx += x.w * xi
			sy += x.w * x.r
			sxx += x.w * xi * xi
			sxy += x.w * xi * x.r
		}
		den := sw*sxx - sx*sx
		if math.Abs(den) < 1e-9 {
			fator = sy / sw
		} else {
			b := (sw*sxy - sx*sy) / den
			a := (sy - b*sx) / sw
			fator = a + b*float64(ultima) + 0.5*b*float64(idadeAlvo-ultima)
		}
	}
	fator = math.Min(1.6, math.Max(0.4, fator))

	// Dispersao das razoes em torno da media ponderada.
	var sw, mediaR, ss float64
	for _, x := range rs {
		sw += x.w
		mediaR += x.w * x.r
	}
	mediaR /= sw
	for _, x := range rs {
		ss += x.w * (x.r - mediaR) * (x.r - mediaR)
	}
	sigma := 0.0
	if n > 1 {
		sigma = math.Sqrt(ss / sw)
	}
	sigmaBanda := math.Max(sigma, 0.02)

	padAlvo := benchmark.GetPesoPadrao(linhagem, idadeAlvo)
	if padAlvo == nil {
		return nil, ErrDadosInsuficientes
	}
	const z = 1.64
	res := &PredicaoPeso{
		IdadeAlvo:      idadeAlvo,
		PesoPrevistoG:  roundTo(*padAlvo*fator, 0),
		BandaMinG:      roundTo(*padAlvo*(fator-z*sigmaBanda), 0),
		BandaMaxG:      roundTo(*padAlvo*(fator+z*sigmaBanda), 0),
		PesoPadraoG:    ptr(roundTo(*padAlvo, 0)),
		FatorAjuste:    roundTo(fator, 3),
		PesagensUsadas: n,
		UltimaIdade:    ultima,
		Metodo:         metodo,
	}
	res.DesvioPadraoPct = ptr(roundTo((fator-1)*100, 1))

	pts := math.Min(float64(n), 5) / 5 * 50
	rec := 0.0
	dist := idadeAlvo - ultima
	switch {
	case dist <= 2:
		rec = 30
	case dist <= 5:
		rec = 20
	case dist <= 10:
		rec = 10
	}
	disp := 0.0
	switch {
	case n == 1:
		disp = 5
	case sigma < 0.03:
		disp = 20
	case sigma < 0.06:
		disp = 10
	}
	pen := math.Max(0, float64(dist-7))
	c := int(math.Round(math.Min(100, math.Max(0, pts+rec+disp-pen))))
	res.ConfiancaPct = c
	switch {
	case c >= 70:
		res.Confianca = ConfiancaAlta
	case c >= 40:
		res.Confianca = ConfiancaMedia
	default:
		res.Confianca = ConfiancaBaixa
	}

	obs := map[int]float64{}
	for _, x := range rs {
		if pad := benchmark.GetPesoPadrao(linhagem, x.idade); pad != nil {
			obs[x.idade] = roundTo(x.r**pad, 0)
		}
	}
	for d := rs[0].idade; d <= idadeAlvo; d++ {
		pad := benchmark.GetPesoPadrao(linhagem, d)
		if pad == nil {
			continue
		}
		p := PontoCurva{Idade: d, PesoG: roundTo(*pad*fator, 0), PadraoG: ptr(roundTo(*pad, 0))}
		if v, ok := obs[d]; ok {
			p.PesoG, p.Observado = v, true
		}
		res.Curva = append(res.Curva, p)
	}
	return res, nil
}

// ── Anomalias ───────────────────────────────────────────────────────────

// Tipos e severidades de anomalia.
const (
	AnomaliaAguaQueda       = "agua_queda"
	AnomaliaRacaoQueda      = "racao_queda"
	AnomaliaMortalidadeAlta = "mortalidade_alta"
	SeveridadeAtencao       = "atencao"
	SeveridadeCritica       = "critica"

	limiarQuedaAtencaoPct    = 15.0
	limiarQuedaCriticaPct    = 30.0
	janelaBaseConsumoDias    = 3
	minDiasBaseConsumo       = 2
	toleranciaSemRegistroDia = 2
	mortalidadeCriticaDiaPct = 0.5 // §4.2: badge acima de 0,5%/dia
	fatorAtencaoAceitavel    = 2.0
	minMortesAnomalia        = 3
)

// Anomalia e um desvio detectado na serie diaria do lote.
type Anomalia struct {
	Tipo        string    `json:"tipo"`
	Severidade  string    `json:"severidade"`
	Data        time.Time `json:"data"`
	Valor       float64   `json:"valor"`
	Referencia  float64   `json:"referencia"`
	VariacaoPct float64   `json:"variacao_pct"`
	Unidade     string    `json:"unidade"`
	Mensagem    string    `json:"mensagem"`
}

// DetectarAnomalias avalia o ultimo dia com registro (ate 2 dias antes de
// hoje): queda de consumo de agua ou racao contra a media dos 3 registros
// anteriores (queda >= 15% atencao, >= 30% critica) e mortalidade diaria
// acima do normal (>= 0,5% das aves vivas e critica; acima de 2x o limite
// semanal aceitavel/7 com >= 3 baixas e atencao).
func DetectarAnomalias(d DadosLote) []Anomalia {
	out := []Anomalia{}
	if a := quedaConsumo(d, agregarDias(d.Agua), AnomaliaAguaQueda, "agua", "L"); a != nil {
		out = append(out, *a)
	}
	if a := quedaConsumo(d, agregarDias(d.ConsumoRacao), AnomaliaRacaoQueda, "racao", "kg"); a != nil {
		out = append(out, *a)
	}
	if a := mortalidadeAcimaDoNormal(d); a != nil {
		out = append(out, *a)
	}
	return out
}

func recente(d DadosLote, dia time.Time) bool {
	return model.DiasEntre(dia, d.Hoje) <= toleranciaSemRegistroDia
}

func quedaConsumo(d DadosLote, serie []DiaValor, tipo, nome, un string) *Anomalia {
	var s []DiaValor
	for _, x := range serie {
		if !x.Data.After(d.Hoje) && x.Valor > 0 {
			s = append(s, x)
		}
	}
	if len(s) < minDiasBaseConsumo+1 {
		return nil
	}
	ult := s[len(s)-1]
	if !recente(d, ult.Data) {
		return nil
	}
	ini := len(s) - 1 - janelaBaseConsumoDias
	if ini < 0 {
		ini = 0
	}
	base := s[ini : len(s)-1]
	var soma float64
	for _, x := range base {
		soma += x.Valor
	}
	ref := soma / float64(len(base))
	if ref <= 0 {
		return nil
	}
	queda := (ref - ult.Valor) / ref * 100
	if queda < limiarQuedaAtencaoPct {
		return nil
	}
	sev := SeveridadeAtencao
	if queda >= limiarQuedaCriticaPct {
		sev = SeveridadeCritica
	}
	return &Anomalia{
		Tipo: tipo, Severidade: sev, Data: ult.Data, Valor: roundTo(ult.Valor, 1), Referencia: roundTo(ref, 1),
		VariacaoPct: roundTo(-queda, 1), Unidade: un,
		Mensagem: fmt.Sprintf("Consumo de %s caiu %.0f%% em relacao a media dos ultimos %d registros.", nome, queda, len(base)),
	}
}

func mortalidadeAcimaDoNormal(d DadosLote) *Anomalia {
	dias := append([]BaixaDia(nil), d.Baixas...)
	sort.Slice(dias, func(i, j int) bool { return dias[i].Data.Before(dias[j].Data) })
	var ult *BaixaDia
	for i := len(dias) - 1; i >= 0; i-- {
		if !dias[i].Data.After(d.Hoje) && dias[i].Total() > 0 {
			ult = &dias[i]
			break
		}
	}
	if ult == nil || !recente(d, ult.Data) {
		return nil
	}
	vivas := d.Quantidade - baixasAte(d.Baixas, ult.Data.AddDate(0, 0, -1))
	if vivas <= 0 {
		return nil
	}
	taxa := float64(ult.Total()) / float64(vivas) * 100
	idade := model.DiasEntre(d.DataAlojamento, ult.Data)
	semanal, _ := benchmark.MortalidadeAceitavel(benchmark.SemanaDeVida(idade))
	normalDia := semanal / 7
	sev := ""
	switch {
	case taxa >= mortalidadeCriticaDiaPct:
		sev = SeveridadeCritica
	case ult.Total() >= minMortesAnomalia && taxa > fatorAtencaoAceitavel*normalDia:
		sev = SeveridadeAtencao
	default:
		return nil
	}
	return &Anomalia{
		Tipo: AnomaliaMortalidadeAlta, Severidade: sev, Data: ult.Data, Valor: roundTo(taxa, 2), Referencia: roundTo(normalDia, 2),
		VariacaoPct: roundTo(taxa-normalDia, 2), Unidade: "%",
		Mensagem: fmt.Sprintf("Mortalidade do dia em %.2f%% das aves vivas (normal ate %.2f%%/dia nesta semana de vida).", taxa, normalDia),
	}
}
