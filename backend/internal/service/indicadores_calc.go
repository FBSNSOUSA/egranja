package service

import (
	"fmt"
	"math"
	"sort"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
)

// Este arquivo concentra as formulas zootecnicas (especificacao §5.1) como
// funcoes puras, sem banco (DOM-023). O IndicadoresService so carrega os dados
// e chama CalcularIndices; os testes chamam estas funcoes com os casos A-H.
//
// Regras de dominio aplicadas:
//   - D20: CA = racao consumida / peso vivo total (PM x aves vivas), IEP da spec.
//   - D21: GPD, desvio, CA e IEP na data da ultima pesagem (idade, consumo e
//     aves vivas daquela data). O peso de hoje sai so como projecao.
//   - D24: CV e uniformidade so na pesagem ave a ave.
//   - D25: eliminacoes entram na mortalidade total e na viabilidade.
//   - D27: "hoje" e o dia civil no fuso da granja.
//   - D28: estoque pelo consumo medio dos ultimos 3 dias registrados.

// DiaValor e um total diario (kg de racao ou litros de agua).
type DiaValor struct {
	Data  time.Time
	Valor float64
}

// BaixaDia soma as baixas de um dia por tipo (D25, D110). Retiradas sao aves
// vivas retiradas para consumo proprio (D113): reduzem as aves vivas, mas nao
// entram em Total() nem na mortalidade.
type BaixaDia struct {
	Data        time.Time
	Mortes      int
	Eliminacoes int
	Retiradas   int
}

// Total devolve mortes + eliminacoes.
func (b BaixaDia) Total() int { return b.Mortes + b.Eliminacoes }

// PesagemDado e o resumo de uma pesagem.
type PesagemDado struct {
	Data            time.Time
	CriadaEm        time.Time
	PesoMedioG      float64
	Quantidade      int
	IdadeProgramada *int // idade da ficha (D115)
	Metodo          string
	CVPct           *float64
	UniformidadePct *float64
}

// DadosLote reune tudo o que as formulas precisam. Datas sao datas civis
// (meia-noite UTC), como o banco devolve colunas DATE.
type DadosLote struct {
	Hoje              time.Time // dia civil de hoje no fuso da granja
	DataAlojamento    time.Time
	DataPrevistaAbate time.Time
	DataFinalizacao   *time.Time
	Quantidade        int
	PesoInicialG      float64
	Linhagem          string
	Sexo              string
	Baixas            []BaixaDia
	ConsumoRacao      []DiaValor // kg por dia
	RecebidoRacaoKg   float64    // entradas - transferido entre criadores (D112)
	SobraRacaoKg      float64    // movimento sobra_final
	EntradasRacao     []DiaValor // entradas liquidas por data (sem a sobra final)
	Agua              []DiaValor // litros por dia
	Pesagens          []PesagemDado
	AreaM2            *float64
}

func diaChave(t time.Time) string { return t.Format("2006-01-02") }

// agregarDias soma valores do mesmo dia e ordena por data crescente.
func agregarDias(v []DiaValor) []DiaValor {
	m := map[string]*DiaValor{}
	for _, x := range v {
		k := diaChave(x.Data)
		if d, ok := m[k]; ok {
			d.Valor += x.Valor
		} else {
			c := DiaValor{Data: model.DataCivil(x.Data, time.UTC), Valor: x.Valor}
			m[k] = &c
		}
	}
	out := make([]DiaValor, 0, len(m))
	for _, d := range m {
		out = append(out, *d)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Data.Before(out[j].Data) })
	return out
}

func somaAte(v []DiaValor, ate time.Time) float64 {
	s := 0.0
	for _, x := range v {
		if !x.Data.After(ate) {
			s += x.Valor
		}
	}
	return s
}

func soma(v []DiaValor) float64 {
	s := 0.0
	for _, x := range v {
		s += x.Valor
	}
	return s
}

func valorNoDia(v []DiaValor, dia time.Time) float64 {
	s := 0.0
	k := diaChave(dia)
	for _, x := range v {
		if diaChave(x.Data) == k {
			s += x.Valor
		}
	}
	return s
}

func baixasAte(b []BaixaDia, ate time.Time) int {
	n := 0
	for _, x := range b {
		if !x.Data.After(ate) {
			n += x.Total()
		}
	}
	return n
}

// retiradasAte soma as aves retiradas (consumo proprio) ate a data.
func retiradasAte(b []BaixaDia, ate time.Time) int {
	n := 0
	for _, x := range b {
		if !x.Data.After(ate) {
			n += x.Retiradas
		}
	}
	return n
}

// vivasAte: alojadas menos baixas e retiradas ate a data (nunca negativo).
func vivasAte(d DadosLote, ate time.Time) int {
	v := d.Quantidade - baixasAte(d.Baixas, ate) - retiradasAte(d.Baixas, ate)
	if v < 0 {
		return 0
	}
	return v
}

func baixasEntre(b []BaixaDia, de, ate time.Time) int {
	n := 0
	for _, x := range b {
		if !x.Data.Before(de) && !x.Data.After(ate) {
			n += x.Total()
		}
	}
	return n
}

// ultimaPesagem escolhe a mais recente por data e, no empate, por criacao (DOM-026).
func ultimaPesagem(p []PesagemDado) (ultima *PesagemDado, anterior *PesagemDado) {
	if len(p) == 0 {
		return nil, nil
	}
	s := append([]PesagemDado(nil), p...)
	sort.Slice(s, func(i, j int) bool {
		if !s[i].Data.Equal(s[j].Data) {
			return s[i].Data.After(s[j].Data)
		}
		return s[i].CriadaEm.After(s[j].CriadaEm)
	})
	ultima = &s[0]
	for i := 1; i < len(s); i++ {
		if s[i].Data.Before(s[0].Data) {
			anterior = &s[i]
			break
		}
	}
	return ultima, anterior
}

func ptr[T any](v T) *T { return &v }

// ClassificarIEP aplica a escala da §5.1: <260 Ruim; 260-350 Regular;
// 350-400 Bom; >400 Excelente (400 exato e "Bom", DOM-020).
func ClassificarIEP(iep float64) string {
	switch {
	case iep > 400:
		return "Excelente"
	case iep >= 350:
		return "Bom"
	case iep >= 260:
		return "Regular"
	default:
		return "Ruim"
	}
}

// classificarIEP e mantido para os chamadores antigos.
func classificarIEP(iep float64) string { return ClassificarIEP(iep) }

// CalcularCA aplica D20: consumo (kg) / (peso medio (g) x aves / 1000).
func CalcularCA(consumoKg, pesoMedioG float64, aves int) *float64 {
	pesoTotalKg := pesoMedioG * float64(aves) / 1000
	if consumoKg <= 0 || pesoTotalKg <= 0 {
		return nil
	}
	return ptr(consumoKg / pesoTotalKg)
}

// CalcularIEP aplica a formula da especificacao: GPD(g) x Viab% / (CA x 10).
func CalcularIEP(gpd, viabilidadePct, ca float64) *float64 {
	if ca <= 0 || gpd <= 0 {
		return nil
	}
	return ptr(gpd * viabilidadePct / (ca * 10))
}

// EstatisticaPesagem calcula peso medio, CV (DP amostral / media x 100) e
// uniformidade (% de aves em +-10% da media) de pesos individuais (D24).
// Com menos de 2 aves nao ha CV nem uniformidade.
func EstatisticaPesagem(pesosG []float64) (media float64, cv, uniformidade *float64) {
	n := len(pesosG)
	if n == 0 {
		return 0, nil, nil
	}
	s := 0.0
	for _, p := range pesosG {
		s += p
	}
	media = s / float64(n)
	if n < 2 || media <= 0 {
		return media, nil, nil
	}
	q := 0.0
	dentro := 0
	for _, p := range pesosG {
		q += (p - media) * (p - media)
		if p >= media*0.9 && p <= media*1.1 {
			dentro++
		}
	}
	dp := math.Sqrt(q / float64(n-1))
	cv = ptr(roundTo(dp/media*100, 2))
	uniformidade = ptr(roundTo(float64(dentro)/float64(n)*100, 1))
	return media, cv, uniformidade
}

// formatarKg formata gramas como kg com virgula decimal (pt-BR).
func formatarKg(g float64) string {
	return strings.Replace(fmt.Sprintf("%.2f", g/1000), ".", ",", 1)
}

// CalcularIndices calcula todos os indicadores de um lote a partir dos dados.
func CalcularIndices(d DadosLote) *dto.LoteIndicadoresResponse {
	r := &dto.LoteIndicadoresResponse{
		AvesAlojadas:   d.Quantidade,
		DataReferencia: d.Hoje,
	}
	ref := d.Hoje
	if d.DataFinalizacao != nil {
		ref = *d.DataFinalizacao
	}
	r.DiasDeVida = model.DiasEntre(d.DataAlojamento, ref)
	if r.DiasDeVida < 0 {
		r.DiasDeVida = 0
	}

	// ── Mortalidade e viabilidade (§5.1, D25) ──────────────────────────
	for _, b := range d.Baixas {
		if b.Data.After(ref) {
			continue
		}
		r.Mortes += b.Mortes
		r.Eliminacoes += b.Eliminacoes
	}
	r.MortalidadeTotal = r.Mortes + r.Eliminacoes
	r.AvesRetiradas = retiradasAte(d.Baixas, ref)
	r.AvesVivas = vivasAte(d, ref)
	if d.Quantidade > 0 {
		r.MortalidadePct = roundTo(float64(r.MortalidadeTotal)/float64(d.Quantidade)*100, 2)
		// D113: retirada para consumo proprio nao e perda de viabilidade.
		r.Viabilidade = roundTo(float64(d.Quantidade-r.MortalidadeTotal)/float64(d.Quantidade)*100, 2)
	}
	r.MortesHoje = baixasEntre(d.Baixas, d.Hoje, d.Hoje)
	r.SemanaDeVida = benchmark.SemanaDeVida(r.DiasDeVida)
	_, aceitavel := benchmark.MortalidadeAceitavel(r.SemanaDeVida)
	r.MortalidadeAceitavelPct = aceitavel

	curva := benchmark.GetCurva(d.Linhagem, d.Sexo)
	if curva != nil {
		r.CurvaReferencia = ptr(curva.Rotulo)
		r.CurvaStatus = ptr(curva.Status)
	}

	// ── Racao (consumo diario agregado) ────────────────────────────────
	racao := agregarDias(d.ConsumoRacao)
	consumoTotal := soma(racao)
	if consumoTotal > 0 {
		r.ConsumoTotalRacaoKg = ptr(roundTo(consumoTotal, 3))
	}
	if d.RecebidoRacaoKg > 0 {
		r.RecebidoTotalRacaoKg = ptr(roundTo(d.RecebidoRacaoKg, 3))
	}
	if d.SobraRacaoKg > 0 {
		r.SobraRacaoKg = ptr(roundTo(d.SobraRacaoKg, 3))
	}
	saldo := d.RecebidoRacaoKg - consumoTotal - d.SobraRacaoKg
	r.SaldoRacaoKg = ptr(roundTo(saldo, 3))
	if r.AvesVivas > 0 && consumoTotal > 0 {
		r.ConsumoRacaoPorAve = ptr(roundTo(consumoTotal/float64(r.AvesVivas), 3))
	}
	// D28: media dos ultimos 3 dias com consumo registrado.
	if n := len(racao); n > 0 {
		k := 3
		if n < k {
			k = n
		}
		s := 0.0
		for _, x := range racao[n-k:] {
			s += x.Valor
		}
		media := s / float64(k)
		r.ConsumoMedioRecenteKg = ptr(roundTo(media, 3))
		if media > 0 && d.DataFinalizacao == nil {
			r.DiasEstoqueRacao = ptr(roundTo(math.Max(saldo, 0)/media, 2))
		}
	}

	// ── Pesagem de referencia (D21) ────────────────────────────────────
	ult, ant := ultimaPesagem(d.Pesagens)
	if ult != nil {
		idade := model.DiasEntre(d.DataAlojamento, ult.Data)
		r.DataPesagem = ptr(ult.Data)
		r.IdadePesagem = ptr(idade)
		r.DiasDesdePesagem = ptr(model.DiasEntre(ult.Data, ref))
		r.UltimoPesoMedio = ptr(roundTo(ult.PesoMedioG, 1))
		r.MetodoPesagem = ptr(ult.Metodo)
		r.CVPct = ult.CVPct
		r.UniformidadePct = ult.UniformidadePct

		if curva != nil {
			if padrao := benchmark.GetPesoPadrao(curva.Linhagem, idade); padrao != nil && *padrao > 0 {
				r.PesoPadraoG = ptr(roundTo(*padrao, 1))
				r.DesvioPesoPct = ptr(roundTo((ult.PesoMedioG-*padrao) / *padrao * 100, 1))
			}
		}

		var gpd *float64
		if idade > 0 {
			gpd = ptr((ult.PesoMedioG - d.PesoInicialG) / float64(idade))
			r.GPD = ptr(roundTo(*gpd, 1))
		}

		vivasP := vivasAte(d, ult.Data)
		r.AvesVivasNaPesagem = ptr(vivasP)
		viabP := 0.0
		if d.Quantidade > 0 {
			viabP = float64(d.Quantidade-baixasAte(d.Baixas, ult.Data)) / float64(d.Quantidade) * 100
			r.ViabilidadeNaPesagem = ptr(roundTo(viabP, 2))
		}
		consumoP := somaAte(racao, ult.Data)
		if consumoP > 0 {
			r.ConsumoAtePesagemKg = ptr(roundTo(consumoP, 3))
		}
		if ca := CalcularCA(consumoP, ult.PesoMedioG, vivasP); ca != nil {
			r.ICA = ptr(roundTo(*ca, 3))
			r.IEA = ptr(roundTo(1 / *ca, 3))
			if gpd != nil {
				if iep := CalcularIEP(*gpd, viabP, *ca); iep != nil {
					v := roundTo(*iep, 1)
					r.IEP = &v
					r.ClassificacaoIEP = ptr(ClassificarIEP(v))
				}
			}
		}

		// Projecao (REQ-003): ritmo entre as duas ultimas pesagens ou, com uma
		// so, o GPD desde o alojamento.
		ritmo := gpd
		if ant != nil {
			dd := model.DiasEntre(ant.Data, ult.Data)
			if dd > 0 {
				ritmo = ptr((ult.PesoMedioG - ant.PesoMedioG) / float64(dd))
			}
		}
		if ritmo != nil && *ritmo > 0 && d.DataFinalizacao == nil {
			r.ProjecaoPeso = projetar(d, ult, *ritmo, gpd)
		}

		// Densidade (DOM-021).
		if d.AreaM2 != nil && *d.AreaM2 > 0 {
			r.DensidadeKgM2 = ptr(roundTo(float64(r.AvesVivas)*ult.PesoMedioG/1000 / *d.AreaM2, 2))
		}
	}
	if d.AreaM2 != nil && *d.AreaM2 > 0 {
		r.DensidadeAvesM2 = ptr(roundTo(float64(r.AvesVivas) / *d.AreaM2, 2))
	}

	// ── Agua (DOM-010, DOM-021) ────────────────────────────────────────
	agua := agregarDias(d.Agua)
	if n := len(agua); n > 0 {
		ultimo := agua[n-1]
		r.DataAgua = ptr(ultimo.Data)
		r.ConsumoAguaDiaL = ptr(roundTo(ultimo.Valor, 3))
		vivasDia := vivasAte(d, ultimo.Data)
		if vivasDia > 0 {
			r.ConsumoAguaMlAve = ptr(roundTo(ultimo.Valor*1000/float64(vivasDia), 1))
		}
		if rac := valorNoDia(racao, ultimo.Data); rac > 0 {
			r.RelacaoAguaRacao = ptr(roundTo(ultimo.Valor/rac, 2))
		}
		if consumoTotal > 0 {
			r.RelacaoAguaRacaoAcumulada = ptr(roundTo(soma(agua)/consumoTotal, 2))
		}
	}
	return r
}

// projetar estima o peso no abate. Com curva da linhagem, segue a curva
// mantendo a relacao de hoje entre o peso pesado e o padrao da idade: o
// frango acelera o ganho com a idade, e esticar o ritmo atual em linha reta
// subestima o abate e acusa "fora do esperado" num lote que vai bem. Sem
// curva, usa o ritmo entre as pesagens (ou o GPD desde o alojamento).
func projetar(d DadosLote, ult *PesagemDado, ritmo float64, gpd *float64) *dto.ProjecaoPesoDTO {
	diasAteAbate := model.DiasEntre(ult.Data, d.DataPrevistaAbate)
	diasRestantes := model.DiasEntre(d.Hoje, d.DataPrevistaAbate)
	if diasAteAbate <= 0 || diasRestantes < 0 {
		return nil
	}
	p := &dto.ProjecaoPesoDTO{
		DataEstimada:  d.DataPrevistaAbate,
		DiasRestantes: diasRestantes,
		GPDG:          roundTo(ritmo, 1),
		BaseCalculo:   "gpd_desde_alojamento",
	}
	if gpd == nil || math.Abs(*gpd-ritmo) > 1e-9 {
		p.BaseCalculo = "ritmo_entre_pesagens"
	}
	pesoAbate := ult.PesoMedioG + ritmo*float64(diasAteAbate)
	diasHoje := model.DiasEntre(ult.Data, d.Hoje)
	pesoHoje := ult.PesoMedioG + ritmo*float64(diasHoje)

	if curva := benchmark.GetCurva(d.Linhagem, d.Sexo); curva != nil {
		idadeAbate := model.DiasEntre(d.DataAlojamento, d.DataPrevistaAbate)
		padraoAbate := benchmark.GetPesoPadrao(curva.Linhagem, idadeAbate)
		if padraoAbate != nil {
			p.PesoPadraoAbateG = ptr(roundTo(*padraoAbate, 0))
		}
		padraoPesagem := benchmark.GetPesoPadrao(curva.Linhagem, model.DiasEntre(d.DataAlojamento, ult.Data))
		padraoHoje := benchmark.GetPesoPadrao(curva.Linhagem, model.DiasEntre(d.DataAlojamento, d.Hoje))
		if padraoAbate != nil && padraoPesagem != nil && *padraoPesagem > 0 {
			rel := ult.PesoMedioG / *padraoPesagem
			pesoAbate = *padraoAbate * rel
			if padraoHoje != nil {
				pesoHoje = *padraoHoje * rel
			}
			p.BaseCalculo = "curva_padrao"
		}
	}
	p.PesoEstimadoG = roundTo(pesoAbate, 0)
	if diasHoje > 0 {
		p.PesoHojeG = ptr(roundTo(pesoHoje, 0))
	}
	data := d.DataPrevistaAbate.Format("02/01/2006")
	if p.BaseCalculo == "curva_padrao" {
		p.Mensagem = fmt.Sprintf("Mantido o desempenho de hoje, o lote deve chegar a %s kg em %s (%s).",
			formatarKg(pesoAbate), emDias(diasRestantes), data)
	} else {
		p.Mensagem = fmt.Sprintf("Ao ritmo atual (GPD %s g), o lote atingirá %s kg em %s (%s).",
			strings.Replace(fmt.Sprintf("%.1f", ritmo), ".", ",", 1),
			formatarKg(pesoAbate), emDias(diasRestantes), data)
	}
	return p
}

// ── Fechamento (D22) ───────────────────────────────────────────────────

// DadosFechamento sao as informacoes do abate.
type DadosFechamento struct {
	Data          time.Time
	AvesEntregues int
	PesoEntregueG int64
	SobraKg       float64
}

// CalcularFechamento calcula os indicadores oficiais do lote: aves e peso
// entregues, consumo liquido (racao recebida - sobra) e, a partir deles,
// viabilidade, GPD, CA, IEA e IEP. Sem recebimentos registrados, o consumo
// liquido cai para a soma dos consumos diarios.
func CalcularFechamento(d DadosLote, f DadosFechamento) model.LoteFechamento {
	idade := model.DiasEntre(d.DataAlojamento, f.Data)
	fe := model.LoteFechamento{
		DataFechamento:        f.Data,
		IdadeDias:             idade,
		AvesAlojadas:          d.Quantidade,
		AvesEntregues:         f.AvesEntregues,
		MortalidadeRegistrada: baixasAte(d.Baixas, f.Data),
		PesoEntregueG:         f.PesoEntregueG,
		RacaoRecebidaKg:       roundTo(d.RecebidoRacaoKg, 3),
		SobraRacaoKg:          roundTo(f.SobraKg, 3),
	}
	consumo := d.RecebidoRacaoKg - f.SobraKg
	if d.RecebidoRacaoKg <= 0 {
		consumo = soma(agregarDias(d.ConsumoRacao))
	}
	if consumo < 0 {
		consumo = 0
	}
	fe.ConsumoLiquidoKg = roundTo(consumo, 3)
	if f.AvesEntregues > 0 {
		fe.PesoMedioEntregueG = roundTo(float64(f.PesoEntregueG)/float64(f.AvesEntregues), 2)
	}
	viab := 0.0
	if d.Quantidade > 0 {
		viab = float64(f.AvesEntregues) / float64(d.Quantidade) * 100
		fe.ViabilidadePct = roundTo(viab, 2)
		fe.MortalidadePct = roundTo(float64(fe.MortalidadeRegistrada)/float64(d.Quantidade)*100, 2)
	}
	pm := 0.0
	if f.AvesEntregues > 0 {
		pm = float64(f.PesoEntregueG) / float64(f.AvesEntregues)
	}
	var gpd *float64
	if idade > 0 && pm > 0 {
		gpd = ptr((pm - d.PesoInicialG) / float64(idade))
		fe.GPDG = ptr(roundTo(*gpd, 2))
	}
	if ca := CalcularCA(consumo, pm, f.AvesEntregues); ca != nil {
		fe.CA = ptr(roundTo(*ca, 3))
		fe.IEA = ptr(roundTo(1 / *ca, 3))
		if gpd != nil {
			if iep := CalcularIEP(*gpd, viab, *ca); iep != nil {
				v := roundTo(*iep, 1)
				fe.IEP = &v
				fe.ClassificacaoIEP = ptr(ClassificarIEP(v))
			}
		}
	}
	if d.AreaM2 != nil && *d.AreaM2 > 0 {
		fe.DensidadeKgM2 = ptr(roundTo(float64(f.PesoEntregueG)/1000 / *d.AreaM2, 2))
	}
	return fe
}

// roundTo arredonda um float para n casas decimais.
func roundTo(val float64, places int) float64 {
	p := math.Pow(10, float64(places))
	return math.Round(val*p) / p
}

// emDias escreve "1 dia" ou "N dias".
func emDias(n int) string {
	if n == 1 {
		return "1 dia"
	}
	return fmt.Sprintf("%d dias", n)
}
