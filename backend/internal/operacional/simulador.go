package operacional

import (
	"math"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
)

// RotuloSimulacao acompanha todo resultado do simulador.
const RotuloSimulacao = "Simulação com as premissas informadas, não é garantia de resultado."

// Premissas do simulador (L2). Pesos em gramas, dinheiro em reais.
type Premissas struct {
	AvesAlojadas   int     `json:"aves_alojadas" validate:"gt=0"`
	IdadeAbateDias int     `json:"idade_abate_dias" validate:"gt=0,lte=70"`
	PesoFinalG     float64 `json:"peso_final_g" validate:"gt=0,lte=6000"`
	CA             float64 `json:"ca" validate:"gt=0,lte=5"`
	MortalidadePct float64 `json:"mortalidade_pct" validate:"gte=0,lt=100"`
	PrecoRacaoKg   float64 `json:"preco_racao_kg" validate:"gte=0"`
	CustosFixos    float64 `json:"custos_fixos" validate:"gte=0"` // outros custos previstos
	CustosLancados float64 `json:"custos_lancados" validate:"gte=0"`
	Remuneracao    Regra   `json:"remuneracao"`
	Linhagem       string  `json:"linhagem" validate:"omitempty,max=50"`
	Origem         *Origem `json:"origem,omitempty"`
}

// Origem diz de onde veio cada premissa preenchida automaticamente.
type Origem struct {
	Base string `json:"base"` // "lote" ou "informado"
	Nota string `json:"nota,omitempty"`
}

// ResultadoSimulacao e o resultado financeiro e zootecnico.
type ResultadoSimulacao struct {
	AvesFinais       int      `json:"aves_finais"`
	PesoTotalKg      float64  `json:"peso_total_kg"`
	ConsumoRacaoKg   float64  `json:"consumo_racao_kg"`
	CustoRacao       float64  `json:"custo_racao"`
	CustosPrevistos  float64  `json:"custos_previstos"`
	CustosLancados   float64  `json:"custos_lancados"`
	CustoTotal       float64  `json:"custo_total"`
	Receita          float64  `json:"receita"`
	Resultado        float64  `json:"resultado"`
	MargemPorKg      float64  `json:"margem_por_kg"`
	MargemPorAve     float64  `json:"margem_por_ave"`
	MargemPct        float64  `json:"margem_pct"`
	GPDG             float64  `json:"gpd_g"`
	ViabilidadePct   float64  `json:"viabilidade_pct"`
	IEP              *float64 `json:"iep,omitempty"`
	ClassificacaoIEP *string  `json:"classificacao_iep,omitempty"`
	PesoPadraoG      *float64 `json:"peso_padrao_g,omitempty"`
	CAPadrao         *float64 `json:"ca_padrao,omitempty"`
	SemRegra         bool     `json:"sem_regra_de_remuneracao"`
	// Pendencias lista premissas em branco que zeram parte da conta.
	Pendencias []string `json:"pendencias,omitempty"`
	Aviso      string   `json:"aviso"`
}

// Simular calcula o resultado do lote com as premissas. Reutiliza as formulas
// oficiais do dominio (service.CalcularIEP, ClassificarIEP, benchmark): nenhuma
// formula de indicador e duplicada aqui.
func Simular(p Premissas) (*ResultadoSimulacao, error) {
	if err := validate.Struct(p); err != nil {
		return nil, invalido("Premissas invalidas: confira aves, idade, peso final (g), CA e mortalidade.")
	}
	aves := int(math.Round(float64(p.AvesAlojadas) * (1 - p.MortalidadePct/100)))
	if aves <= 0 {
		return nil, invalido("Com essa mortalidade não sobram aves para entregar.")
	}
	pesoKg := float64(aves) * p.PesoFinalG / 1000
	consumo := p.CA * pesoKg // D20: CA = racao / peso vivo total
	custoRacao := Centavos(consumo * p.PrecoRacaoKg)
	custoTotal := Centavos(custoRacao + p.CustosFixos + p.CustosLancados)

	gpd := p.PesoFinalG / float64(p.IdadeAbateDias)
	viab := 100 - p.MortalidadePct
	iep := service.CalcularIEP(gpd, viab, p.CA)

	r := &ResultadoSimulacao{
		AvesFinais: aves, PesoTotalKg: Centavos(pesoKg), ConsumoRacaoKg: Centavos(consumo),
		CustoRacao: custoRacao, CustosPrevistos: Centavos(p.CustosFixos), CustosLancados: Centavos(p.CustosLancados), CustoTotal: custoTotal, GPDG: Centavos(gpd), ViabilidadePct: Centavos(viab),
		Aviso: RotuloSimulacao,
	}
	if iep != nil {
		v := Centavos(*iep)
		r.IEP = &v
		cl := service.ClassificarIEP(*iep)
		r.ClassificacaoIEP = &cl
	}
	if p.Linhagem != "" {
		r.PesoPadraoG = benchmark.GetPesoPadrao(p.Linhagem, p.IdadeAbateDias)
		r.CAPadrao = benchmark.GetCAPadrao(p.Linhagem, p.IdadeAbateDias)
	}
	r.SemRegra = p.Remuneracao.Tipo == ""
	if !r.SemRegra {
		rec, err := Remunerar(p.Remuneracao, EntradaRemuneracao{PesoKg: pesoKg, Aves: aves, IEP: iep})
		if err != nil {
			return nil, err
		}
		r.Receita = rec
	}
	if p.PrecoRacaoKg == 0 {
		r.Pendencias = append(r.Pendencias, "Informe o preço da ração: sem ele o custo da ração fica zerado.")
	}
	if !r.SemRegra && r.Receita == 0 {
		r.Pendencias = append(r.Pendencias, "Informe o valor da remuneração: sem ele a receita fica zerada.")
	}
	r.Resultado = Centavos(r.Receita - custoTotal)
	r.MargemPorKg = Centavos(r.Resultado / pesoKg)
	r.MargemPorAve = Centavos(r.Resultado / float64(aves))
	if r.Receita > 0 {
		r.MargemPct = Centavos(r.Resultado / r.Receita * 100)
	}
	return r, nil
}

// PremissasDoLote preenche as premissas a partir dos indicadores do lote
// (projecao de peso do P2-A e CA/mortalidade reais) e dos custos ja lancados.
// Campos omitidos pelo usuario ficam com estes valores.
func PremissasDoLote(l *model.Lote, ind *dto.LoteIndicadoresResponse, custosLancados float64) Premissas {
	p := Premissas{
		AvesAlojadas:   l.Quantidade,
		IdadeAbateDias: int(math.Round(l.DataPrevistaAbate.Sub(l.DataAlojamento).Hours() / 24)),
		MortalidadePct: 0, CustosLancados: custosLancados,
		Origem: &Origem{Base: "lote"},
	}
	if l.Linhagem != nil {
		p.Linhagem = *l.Linhagem
	}
	if ind == nil {
		return p
	}
	p.MortalidadePct = Centavos(ind.MortalidadePct)
	if ind.ProjecaoPeso != nil {
		p.PesoFinalG = Centavos(ind.ProjecaoPeso.PesoEstimadoG)
	} else if ind.UltimoPesoMedio != nil {
		p.PesoFinalG = Centavos(*ind.UltimoPesoMedio)
	}
	if ind.ICA != nil {
		p.CA = Centavos(*ind.ICA)
	}
	return p
}

// AbaterEmDias projeta peso e CA para abater daqui a n dias ("e se eu abater
// daqui a N dias?"): o peso segue o ritmo (GPD) da projecao do P2-A e a CA
// acompanha a variacao da curva padrao da linhagem entre a idade atual e a
// idade de abate, ambos do pacote benchmark.
func AbaterEmDias(base Premissas, ind *dto.LoteIndicadoresResponse, n int) (Premissas, error) {
	if ind == nil || n < 0 {
		return base, invalido("Sem indicadores do lote para projetar o abate.")
	}
	idade := ind.DiasDeVida + n
	if idade <= 0 || idade > 70 {
		return base, invalido("A idade de abate projetada fica fora de 1 a 70 dias.")
	}
	gpd := 0.0
	if ind.ProjecaoPeso != nil {
		gpd = ind.ProjecaoPeso.GPDG
	} else if ind.GPD != nil {
		gpd = *ind.GPD
	}
	if ind.UltimoPesoMedio == nil || gpd <= 0 {
		return base, invalido("É preciso ao menos uma pesagem para projetar o peso.")
	}
	idadePesagem := ind.DiasDeVida
	if ind.IdadePesagem != nil {
		idadePesagem = *ind.IdadePesagem
	}
	out := base
	out.IdadeAbateDias = idade
	out.PesoFinalG = Centavos(*ind.UltimoPesoMedio + gpd*float64(idade-idadePesagem))
	if out.Linhagem != "" && base.CA > 0 {
		hoje := benchmark.GetCAPadrao(out.Linhagem, ind.DiasDeVida)
		alvo := benchmark.GetCAPadrao(out.Linhagem, idade)
		if hoje != nil && alvo != nil {
			out.CA = Centavos(base.CA + (*alvo - *hoje))
		}
	}
	return out, nil
}

// SimulacaoLote e um cenario salvo.
type SimulacaoLote struct {
	ID        uuid.UUID          `gorm:"primaryKey" json:"id"`
	LoteID    uuid.UUID          `json:"lote_id"`
	Nome      string             `json:"nome"`
	Premissas Premissas          `gorm:"serializer:json" json:"premissas"`
	Resultado ResultadoSimulacao `gorm:"serializer:json" json:"resultado"`
	CriadoPor *uuid.UUID         `json:"criado_por,omitempty"`
	CreatedAt time.Time          `json:"created_at"`
}

// TableName da tabela.
func (SimulacaoLote) TableName() string { return "simulacoes_lote" }

// SimulacaoRequest e o corpo de POST /lotes/:id/simulacao[es]. Campos omitidos
// usam os valores do lote.
type SimulacaoRequest struct {
	Nome           string   `json:"nome" validate:"omitempty,max=80"`
	AvesAlojadas   *int     `json:"aves_alojadas"`
	IdadeAbateDias *int     `json:"idade_abate_dias"`
	PesoFinalG     *float64 `json:"peso_final_g"`
	CA             *float64 `json:"ca"`
	MortalidadePct *float64 `json:"mortalidade_pct"`
	PrecoRacaoKg   *float64 `json:"preco_racao_kg"`
	CustosFixos    *float64 `json:"custos_fixos"`
	Remuneracao    *Regra   `json:"remuneracao"`
	AbaterEmDias   *int     `json:"abater_em_dias"`
}

func (r SimulacaoRequest) aplicar(p Premissas) Premissas {
	if r.AvesAlojadas != nil {
		p.AvesAlojadas = *r.AvesAlojadas
	}
	if r.IdadeAbateDias != nil {
		p.IdadeAbateDias = *r.IdadeAbateDias
	}
	if r.PesoFinalG != nil {
		p.PesoFinalG = *r.PesoFinalG
	}
	if r.CA != nil {
		p.CA = *r.CA
	}
	if r.MortalidadePct != nil {
		p.MortalidadePct = *r.MortalidadePct
	}
	if r.PrecoRacaoKg != nil {
		p.PrecoRacaoKg = *r.PrecoRacaoKg
	}
	if r.CustosFixos != nil {
		p.CustosFixos = *r.CustosFixos
	}
	if r.Remuneracao != nil {
		p.Remuneracao = *r.Remuneracao
	}
	return p
}

// MontarSimulacao junta lote, indicadores e custos e calcula o cenario.
func (a *API) MontarSimulacao(l *model.Lote, req SimulacaoRequest) (*Premissas, *ResultadoSimulacao, error) {
	ind, err := a.Indicadores.Calcular(l)
	if err != nil {
		return nil, nil, err
	}
	var custos float64
	if err := a.DB.Raw(`SELECT COALESCE(sum(valor), 0) FROM custos_lote WHERE lote_id = ?`, l.ID).Row().Scan(&custos); err != nil {
		return nil, nil, err
	}
	base := PremissasDoLote(l, ind, custos)
	if req.AbaterEmDias != nil {
		if base, err = AbaterEmDias(req.aplicar(base), ind, *req.AbaterEmDias); err != nil {
			return nil, nil, err
		}
		req.PesoFinalG, req.CA, req.IdadeAbateDias = nil, nil, nil // o abate projetado manda
	}
	p := req.aplicar(base)
	res, err := Simular(p)
	if err != nil {
		return nil, nil, err
	}
	return &p, res, nil
}

// Simular: POST /lotes/:id/simulacao (nao grava)
func (a *API) Simular(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var req SimulacaoRequest
	if !bind(c, &req) {
		return
	}
	p, res, err := a.MontarSimulacao(l, req)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, gin.H{"premissas": p, "resultado": res})
}

// SalvarSimulacao: POST /lotes/:id/simulacoes (cenario nomeado)
func (a *API) SalvarSimulacao(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var req SimulacaoRequest
	if !bind(c, &req) {
		return
	}
	if req.Nome == "" {
		a.responderErro(c, invalido("Informe um nome para o cenário."))
		return
	}
	p, res, err := a.MontarSimulacao(l, req)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	uid := usuario(c)
	s := SimulacaoLote{ID: uuid.New(), LoteID: l.ID, Nome: req.Nome, Premissas: *p, Resultado: *res, CriadoPor: &uid}
	if err := a.DB.Create(&s).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, s)
}

// ListarSimulacoes: GET /lotes/:id/simulacoes
func (a *API) ListarSimulacoes(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	var total int64
	var itens []SimulacaoLote
	q := a.DB.Model(&SimulacaoLote{}).Where("lote_id = ?", l.ID)
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if err := q.Order("created_at DESC").Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	respostaLista(c, itens, page, size, total)
}
