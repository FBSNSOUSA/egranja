package service

import (
	"bytes"
	"encoding/csv"
	"fmt"
	"sort"
	"strconv"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
)

// RelatorioService gerencia a geracao de relatorios.
type RelatorioService struct {
	loteRepo        *repository.LoteRepository
	mortalidadeRepo *repository.MortalidadeRepository
	pesagemRepo     *repository.PesagemRepository
	feedRepo        *repository.FeedRepository
	waterRepo       *repository.WaterRepository
	custoRepo       *repository.CustoRepository
	remuneracaoRepo *repository.RemuneracaoRepository
	indicadores     *IndicadoresService
	logger          *slog.Logger
}

// NewRelatorioService cria uma nova instancia de RelatorioService.
func NewRelatorioService(
	loteRepo *repository.LoteRepository,
	mortalidadeRepo *repository.MortalidadeRepository,
	pesagemRepo *repository.PesagemRepository,
	feedRepo *repository.FeedRepository,
	waterRepo *repository.WaterRepository,
	custoRepo *repository.CustoRepository,
	remuneracaoRepo *repository.RemuneracaoRepository,
	indicadores *IndicadoresService,
	logger *slog.Logger,
) *RelatorioService {
	return &RelatorioService{
		loteRepo:        loteRepo,
		mortalidadeRepo: mortalidadeRepo,
		pesagemRepo:     pesagemRepo,
		feedRepo:        feedRepo,
		waterRepo:       waterRepo,
		custoRepo:       custoRepo,
		remuneracaoRepo: remuneracaoRepo,
		indicadores:     indicadores,
		logger:          logger,
	}
}

// FechamentoData contem os dados do relatorio de fechamento. Em lote
// finalizado, Oficial traz os indicadores do abate (D22); os indicadores
// zootecnicos (Indicadores) sao os da ultima pesagem.
type FechamentoData struct {
	LoteID          string                       `json:"lote_id"`
	Granja          string                       `json:"granja,omitempty"`
	Galpao          string                       `json:"galpao"`
	Linhagem        string                       `json:"linhagem,omitempty"`
	Sexo            string                       `json:"sexo"`
	Status          string                       `json:"status"`
	DataAlojamento  time.Time                    `json:"data_alojamento"`
	DataFinalizacao *time.Time                   `json:"data_finalizacao,omitempty"`
	AvesAlojadas    int                          `json:"aves_alojadas"`
	Indicadores     *dto.LoteIndicadoresResponse `json:"indicadores"`
	Oficial         *model.LoteFechamento        `json:"oficial,omitempty"`
	ConsumoAguaL    float64                      `json:"consumo_agua_l"`
	CustoTotal      float64                      `json:"custo_total"`
	Receita         float64                      `json:"receita"`
	Resultado       float64                      `json:"resultado"`
	Provisorio      bool                         `json:"provisorio"` // true: lote ainda ativo
	GeradoEm        time.Time                    `json:"gerado_em"`
}

// GerarFechamento gera os dados do relatorio de fechamento de lote.
func (s *RelatorioService) GerarFechamento(lote *model.Lote) (*FechamentoData, error) {
	ind, err := s.indicadores.Calcular(lote)
	if err != nil {
		s.logger.Error("Erro ao calcular indicadores para fechamento", slog.Any("error", err))
		return nil, err
	}
	data := &FechamentoData{
		LoteID: lote.ID.String(), Galpao: lote.Galpao.Nome, Sexo: lote.Tipo, Status: lote.Status,
		DataAlojamento: lote.DataAlojamento, DataFinalizacao: lote.DataFinalizacao,
		AvesAlojadas: lote.Quantidade, Indicadores: ind, Provisorio: lote.IsAtivo(),
		GeradoEm: s.indicadores.Agora(),
	}
	if lote.Linhagem != nil {
		data.Linhagem = *lote.Linhagem
	}
	_ = s.loteRepo.DB().Raw(`SELECT g.nome FROM granjas g JOIN galpaos gp ON gp.granja_id = g.id WHERE gp.id = ?`, lote.GalpaoID).Scan(&data.Granja).Error
	if f, err := s.indicadores.Fechamento(lote.ID); err == nil && f != nil {
		data.Oficial = f
	}
	if v, err := s.waterRepo.ConsumoTotal(lote.ID); err == nil {
		data.ConsumoAguaL = v
	}
	if v, err := s.custoRepo.TotalByLote(lote.ID); err == nil {
		data.CustoTotal = v
	}
	if v, err := s.remuneracaoRepo.TotalByLote(lote.ID); err == nil {
		data.Receita = v
	}
	data.Resultado = data.Receita - data.CustoTotal
	return data, nil
}

// GerarRelatorioPDF gera o relatorio de fechamento em PDF de verdade (REQ-004).
func (s *RelatorioService) GerarRelatorioPDF(lote *model.Lote) ([]byte, error) {
	data, err := s.GerarFechamento(lote)
	if err != nil {
		return nil, err
	}
	return RenderizarFechamentoPDF(data)
}

// ExportarCSV exporta os dados brutos do lote em formato CSV (pesos em gramas).
func (s *RelatorioService) ExportarCSV(lote *model.Lote) ([]byte, error) {
	var buf bytes.Buffer
	w := csv.NewWriter(&buf)
	db := s.loteRepo.DB()

	_ = w.Write([]string{"# LOTE", lote.ID.String()})
	_ = w.Write([]string{"# GALPAO", lote.Galpao.Nome})
	_ = w.Write([]string{"# DATA ALOJAMENTO", lote.DataAlojamento.Format("2006-01-02")})
	_ = w.Write([]string{"# QUANTIDADE", strconv.Itoa(lote.Quantidade)})
	_ = w.Write([]string{})

	_ = w.Write([]string{"PESAGENS"})
	_ = w.Write([]string{"Data", "Idade (dias)", "Metodo", "Quantidade", "Peso Total (g)", "Peso Medio (g)", "CV (%)", "Uniformidade (%)"})
	var pes []model.Pesagem
	if err := db.Where("lote_id = ?", lote.ID).Order("data, created_at").Find(&pes).Error; err == nil {
		for _, p := range pes {
			_ = w.Write([]string{
				p.Data.Format("2006-01-02"), strconv.Itoa(model.DiasEntre(lote.DataAlojamento, p.Data)), p.Metodo,
				strconv.Itoa(p.QuantidadeTotal), fmt.Sprintf("%.0f", p.PesoTotal), fmt.Sprintf("%.2f", p.PesoMedio),
				fmtOpt(p.CVPct, 2), fmtOpt(p.UniformidadePct, 1),
			})
		}
	}
	_ = w.Write([]string{})

	_ = w.Write([]string{"MORTALIDADE"})
	_ = w.Write([]string{"Data", "Quantidade", "Categoria", "Causa", "Observacao"})
	if morts, err := s.registrosBaixa(lote.ID); err == nil {
		for _, m := range morts {
			cat := "mortalidade"
			if m.Eliminacao {
				cat = model.CategoriaEliminacao
			}
			_ = w.Write([]string{m.Data.Format("2006-01-02"), strconv.Itoa(m.Quantidade), cat, m.Causa, m.Observacao})
		}
	}
	_ = w.Write([]string{})

	_ = w.Write([]string{"RECEBIMENTOS DE RACAO"})
	_ = w.Write([]string{"Data", "Quantidade (kg)", "Fornecedor", "Origem"})
	var recs []model.FeedReceipt
	if err := db.Where("lote_id = ?", lote.ID).Order("data_recebimento, created_at").Find(&recs).Error; err == nil {
		for _, r := range recs {
			forn := ""
			if r.Fornecedor != nil {
				forn = *r.Fornecedor
			}
			_ = w.Write([]string{r.DataRecebimento.Format("2006-01-02"), fmt.Sprintf("%.3f", r.QuantidadeKg), forn, r.Origem})
		}
	}
	_ = w.Write([]string{})

	_ = w.Write([]string{"CONSUMO DE RACAO"})
	_ = w.Write([]string{"Data", "Quantidade (kg)"})
	var cons []model.FeedConsumption
	if err := db.Where("lote_id = ?", lote.ID).Order("data, created_at").Find(&cons).Error; err == nil {
		for _, c := range cons {
			_ = w.Write([]string{c.Data.Format("2006-01-02"), fmt.Sprintf("%.3f", c.QuantidadeKg)})
		}
	}
	_ = w.Write([]string{})

	_ = w.Write([]string{"CONSUMO DE AGUA"})
	_ = w.Write([]string{"Data", "Quantidade (L)"})
	var aguas []model.WaterConsumption
	if err := db.Where("lote_id = ?", lote.ID).Order("data, created_at").Find(&aguas).Error; err == nil {
		for _, a := range aguas {
			_ = w.Write([]string{a.Data.Format("2006-01-02"), fmt.Sprintf("%.3f", a.QuantidadeLitros)})
		}
	}
	w.Flush()
	if err := w.Error(); err != nil {
		return nil, fmt.Errorf("erro ao gerar CSV: %w", err)
	}
	return buf.Bytes(), nil
}

func fmtOpt(v *float64, casas int) string {
	if v == nil {
		return ""
	}
	return strconv.FormatFloat(*v, 'f', casas, 64)
}

// ComparativoLote compara lotes do mesmo galpao. Em lote finalizado os
// indicadores sao os oficiais do fechamento (D22).
type ComparativoLote struct {
	LoteID         string    `json:"lote_id"`
	Status         string    `json:"status"`
	DataAlojamento time.Time `json:"data_alojamento"`
	DiasDeVida     int       `json:"dias_de_vida"`
	Quantidade     int       `json:"quantidade"`
	Mortalidade    int       `json:"mortalidade"`
	MortPct        float64   `json:"mortalidade_pct"`
	Viabilidade    float64   `json:"viabilidade"`
	PesoMedio      *float64  `json:"peso_medio,omitempty"`
	ICA            *float64  `json:"ica,omitempty"`
	IEP            *float64  `json:"iep,omitempty"`
	GPD            *float64  `json:"gpd,omitempty"`
	Oficial        bool      `json:"oficial"`
}

// GerarComparativo gera dados comparativos entre lotes do mesmo galpao.
func (s *RelatorioService) GerarComparativo(lote *model.Lote) ([]ComparativoLote, error) {
	var lotes []model.Lote
	if err := s.loteRepo.DB().Preload("Galpao").Where("galpao_id = ?", lote.GalpaoID).
		Order("data_alojamento DESC").Limit(10).Find(&lotes).Error; err != nil {
		return nil, err
	}
	out := []ComparativoLote{}
	for i := range lotes {
		l := &lotes[i]
		ind, err := s.indicadores.Calcular(l)
		if err != nil {
			return nil, err
		}
		comp := ComparativoLote{
			LoteID: l.ID.String(), Status: l.Status, DataAlojamento: l.DataAlojamento, DiasDeVida: ind.DiasDeVida,
			Quantidade: l.Quantidade, Mortalidade: ind.MortalidadeTotal, MortPct: ind.MortalidadePct,
			Viabilidade: ind.Viabilidade, PesoMedio: ind.UltimoPesoMedio, ICA: ind.ICA, IEP: ind.IEP, GPD: ind.GPD,
		}
		if f, ok := ind.Fechamento.(*model.LoteFechamento); ok && f != nil {
			comp.Oficial = true
			comp.DiasDeVida = f.IdadeDias
			comp.Viabilidade = f.ViabilidadePct
			comp.PesoMedio = ptr(f.PesoMedioEntregueG)
			comp.ICA, comp.IEP, comp.GPD = f.CA, f.IEP, f.GPDG
		}
		out = append(out, comp)
	}
	return out, nil
}

// ═══════════════════════════════════════════════════════════════════════
// RELATORIO DE PESAGENS (grafico peso x curva, DOM-025, REQ-012)
// ═══════════════════════════════════════════════════════════════════════

// PesagemPonto representa uma pesagem para grafico e lista, em ordem de idade.
type PesagemPonto struct {
	ID              string   `json:"id"`
	Data            string   `json:"data"`
	DiasVida        int      `json:"dias_vida"`
	PesoMedio       float64  `json:"peso_medio"` // g
	Qtd             int      `json:"quantidade"`
	PesoTotal       float64  `json:"peso_total"` // g
	Metodo          string   `json:"metodo"`
	PesoPadraoG     *float64 `json:"peso_padrao_g,omitempty"`
	DesvioPct       *float64 `json:"desvio_pct,omitempty"`
	CVPct           *float64 `json:"cv_pct,omitempty"`
	UniformidadePct *float64 `json:"uniformidade_pct,omitempty"`
}

// RelatorioPesagens retorna as pesagens em ordem crescente de data, com o
// padrao da linhagem na idade de cada uma.
func (s *RelatorioService) RelatorioPesagens(lote *model.Lote) ([]PesagemPonto, error) {
	var pes []model.Pesagem
	if err := s.loteRepo.DB().Where("lote_id = ?", lote.ID).Order("data ASC, created_at ASC").Find(&pes).Error; err != nil {
		return nil, err
	}
	linhagem := ""
	if lote.Linhagem != nil {
		linhagem = *lote.Linhagem
	}
	pontos := []PesagemPonto{}
	for _, p := range pes {
		idade := model.DiasEntre(lote.DataAlojamento, p.Data)
		pt := PesagemPonto{
			ID: p.ID.String(), Data: p.Data.Format("2006-01-02"), DiasVida: idade, PesoMedio: roundTo(p.PesoMedio, 1),
			Qtd: p.QuantidadeTotal, PesoTotal: p.PesoTotal, Metodo: p.Metodo, CVPct: p.CVPct, UniformidadePct: p.UniformidadePct,
		}
		if padrao := benchmark.GetPesoPadrao(linhagem, idade); padrao != nil && *padrao > 0 {
			pt.PesoPadraoG = ptr(roundTo(*padrao, 1))
			pt.DesvioPct = ptr(roundTo((p.PesoMedio-*padrao) / *padrao * 100, 1))
		}
		pontos = append(pontos, pt)
	}
	return pontos, nil
}

// ═══════════════════════════════════════════════════════════════════════
// RELATORIO DE MORTALIDADE (DOM-024)
// ═══════════════════════════════════════════════════════════════════════

// MortalidadePonto e o total de baixas de um dia, com o acumulado.
type MortalidadePonto struct {
	Data        string  `json:"data"`
	DiasVida    int     `json:"dias_vida"`
	Quantidade  int     `json:"quantidade"`
	Mortes      int     `json:"mortes"`
	Eliminacoes int     `json:"eliminacoes"`
	Acumulado   int     `json:"acumulado"`
	Causa       string  `json:"causa"` // causa principal do dia
	PctDia      float64 `json:"percentual_dia"`
	Pct         float64 `json:"percentual"` // acumulado sobre as alojadas
}

// RelatorioMortalidade agrega as baixas por dia, em ordem crescente, e soma o
// acumulado nessa ordem (DOM-024).
func (s *RelatorioService) RelatorioMortalidade(lote *model.Lote) ([]MortalidadePonto, error) {
	regs, err := s.registrosBaixa(lote.ID)
	if err != nil {
		return nil, err
	}
	return AgregarMortalidade(lote.DataAlojamento, lote.Quantidade, regs), nil
}

// RegistroBaixa e um registro de mortalidade com a categoria da causa (D25).
type RegistroBaixa struct {
	Data       time.Time
	Quantidade int
	Causa      string
	Eliminacao bool
	Observacao string
}

// registrosBaixa le as baixas do lote em ordem, com a categoria de
// causas_mortalidade (P2-E).
func (s *RelatorioService) registrosBaixa(loteID interface{}) ([]RegistroBaixa, error) {
	var regs []RegistroBaixa
	err := s.loteRepo.DB().Raw(`SELECT m.data, m.quantidade, m.causa,
			COALESCE(c.categoria = 'eliminacao', false) AS eliminacao, COALESCE(m.observacao, '') AS observacao
		FROM mortalidades m LEFT JOIN causas_mortalidade c ON c.codigo = m.causa
		WHERE m.lote_id = ? AND m.deleted_at IS NULL ORDER BY m.data, m.created_at`, loteID).Scan(&regs).Error
	return regs, err
}

// AgregarMortalidade agrupa os registros por dia (funcao pura, testavel).
func AgregarMortalidade(alojamento time.Time, alojadas int, regs []RegistroBaixa) []MortalidadePonto {
	type dia struct {
		data         time.Time
		mortes, elim int
		porCausa     map[string]int
	}
	m := map[string]*dia{}
	for _, r := range regs {
		k := diaChave(r.Data)
		d, ok := m[k]
		if !ok {
			d = &dia{data: r.Data, porCausa: map[string]int{}}
			m[k] = d
		}
		if r.Eliminacao {
			d.elim += r.Quantidade
		} else {
			d.mortes += r.Quantidade
		}
		d.porCausa[r.Causa] += r.Quantidade
	}
	dias := make([]*dia, 0, len(m))
	for _, d := range m {
		dias = append(dias, d)
	}
	sort.Slice(dias, func(i, j int) bool { return dias[i].data.Before(dias[j].data) })

	out := []MortalidadePonto{}
	acum := 0
	for _, d := range dias {
		total := d.mortes + d.elim
		vivasInicio := alojadas - acum
		acum += total
		causa, max := "", -1
		for c, q := range d.porCausa {
			if q > max || (q == max && c < causa) {
				causa, max = c, q
			}
		}
		p := MortalidadePonto{
			Data: diaChave(d.data), DiasVida: model.DiasEntre(alojamento, d.data), Quantidade: total,
			Mortes: d.mortes, Eliminacoes: d.elim, Acumulado: acum, Causa: causa,
		}
		if vivasInicio > 0 {
			p.PctDia = roundTo(float64(total)/float64(vivasInicio)*100, 3)
		}
		if alojadas > 0 {
			p.Pct = roundTo(float64(acum)/float64(alojadas)*100, 3)
		}
		out = append(out, p)
	}
	return out
}

// ═══════════════════════════════════════════════════════════════════════
// RELATORIO DE CONVERSAO ALIMENTAR (CA por pesagem / semana, §4.5)
// ═══════════════════════════════════════════════════════════════════════

// CAPonto e a CA acumulada na data de uma pesagem, com a CA padrao.
type CAPonto struct {
	Data      string   `json:"data"`
	DiasVida  int      `json:"dias_vida"`
	Semana    int      `json:"semana"`
	PesoMedio float64  `json:"peso_medio"`
	ConsumoKg float64  `json:"consumo_kg"`
	CA        *float64 `json:"ca,omitempty"`
	CAPadrao  *float64 `json:"ca_padrao,omitempty"`
}

// ConversaoAlimentarData contem os dados de conversao alimentar.
type ConversaoAlimentarData struct {
	ConsumoTotalKg float64   `json:"consumo_total_kg"`
	PesoMedio      *float64  `json:"peso_medio"`
	PesoInicialG   float64   `json:"peso_inicial_g"`
	GanhoPesoG     *float64  `json:"ganho_peso_g"`
	ICA            *float64  `json:"ica"`
	IEA            *float64  `json:"iea"`
	GPD            *float64  `json:"gpd"`
	DiasDeVida     int       `json:"dias_de_vida"`
	IdadePesagem   *int      `json:"idade_pesagem,omitempty"`
	AvesVivas      int       `json:"aves_vivas"`
	Pontos         []CAPonto `json:"pontos"`
}

// RelatorioConversaoAlimentar retorna a CA atual (D21) e a evolucao da CA em
// cada pesagem (consumo acumulado ate a data / peso vivo daquela data).
func (s *RelatorioService) RelatorioConversaoAlimentar(lote *model.Lote) (*ConversaoAlimentarData, error) {
	d, _, err := s.indicadores.CarregarDados(lote)
	if err != nil {
		return nil, err
	}
	ind := CalcularIndices(d)
	data := &ConversaoAlimentarData{
		PesoInicialG: lote.PesoInicialG, DiasDeVida: ind.DiasDeVida, AvesVivas: ind.AvesVivas,
		PesoMedio: ind.UltimoPesoMedio, ICA: ind.ICA, IEA: ind.IEA, GPD: ind.GPD, IdadePesagem: ind.IdadePesagem,
		Pontos: EvolucaoCA(d),
	}
	if ind.ConsumoTotalRacaoKg != nil {
		data.ConsumoTotalKg = *ind.ConsumoTotalRacaoKg
	}
	if ind.UltimoPesoMedio != nil {
		data.GanhoPesoG = ptr(roundTo(*ind.UltimoPesoMedio-lote.PesoInicialG, 1))
	}
	return data, nil
}

// EvolucaoCA calcula a CA em cada pesagem (a mais recente de cada dia).
func EvolucaoCA(d DadosLote) []CAPonto {
	racao := agregarDias(d.ConsumoRacao)
	porDia := map[string]PesagemDado{}
	for _, p := range d.Pesagens {
		k := diaChave(p.Data)
		if atual, ok := porDia[k]; !ok || p.CriadaEm.After(atual.CriadaEm) {
			porDia[k] = p
		}
	}
	pes := make([]PesagemDado, 0, len(porDia))
	for _, p := range porDia {
		pes = append(pes, p)
	}
	sort.Slice(pes, func(i, j int) bool { return pes[i].Data.Before(pes[j].Data) })
	curva := benchmark.GetCurva(d.Linhagem, d.Sexo)
	out := []CAPonto{}
	for _, p := range pes {
		idade := model.DiasEntre(d.DataAlojamento, p.Data)
		consumo := somaAte(racao, p.Data)
		vivas := d.Quantidade - baixasAte(d.Baixas, p.Data)
		pt := CAPonto{Data: diaChave(p.Data), DiasVida: idade, Semana: benchmark.SemanaDeVida(idade),
			PesoMedio: roundTo(p.PesoMedioG, 1), ConsumoKg: roundTo(consumo, 3)}
		if ca := CalcularCA(consumo, p.PesoMedioG, vivas); ca != nil {
			pt.CA = ptr(roundTo(*ca, 3))
		}
		if curva != nil {
			if v := benchmark.GetCAPadrao(curva.Linhagem, idade); v != nil {
				pt.CAPadrao = ptr(roundTo(*v, 3))
			}
		}
		out = append(out, pt)
	}
	return out
}

// ═══════════════════════════════════════════════════════════════════════
// RELATORIO DE CONSUMO (RACAO + AGUA)
// ═══════════════════════════════════════════════════════════════════════

// ConsumoPonto representa um ponto de dados de consumo diario.
type ConsumoPonto struct {
	Data      string   `json:"data"`
	DiasVida  int      `json:"dias_vida"`
	RacaoKg   float64  `json:"racao_kg"`
	AguaL     float64  `json:"agua_l"`
	RelacaoAR *float64 `json:"relacao_agua_racao,omitempty"`
	AguaMlAve *float64 `json:"agua_ml_ave,omitempty"`
}

// ConsumoResumo contem o resumo de consumo.
type ConsumoResumo struct {
	TotalRacaoKg float64        `json:"total_racao_kg"`
	TotalAguaL   float64        `json:"total_agua_l"`
	Pontos       []ConsumoPonto `json:"pontos"`
}

// RelatorioConsumo retorna o consumo diario de racao e agua, com a relacao
// agua/racao e o mL/ave de cada dia.
func (s *RelatorioService) RelatorioConsumo(lote *model.Lote) (*ConsumoResumo, error) {
	d, _, err := s.indicadores.CarregarDados(lote)
	if err != nil {
		return nil, err
	}
	racao, agua := agregarDias(d.ConsumoRacao), agregarDias(d.Agua)
	datas := map[string]time.Time{}
	for _, x := range racao {
		datas[diaChave(x.Data)] = x.Data
	}
	for _, x := range agua {
		datas[diaChave(x.Data)] = x.Data
	}
	ord := make([]time.Time, 0, len(datas))
	for _, t := range datas {
		ord = append(ord, t)
	}
	sort.Slice(ord, func(i, j int) bool { return ord[i].Before(ord[j]) })

	res := &ConsumoResumo{TotalRacaoKg: roundTo(soma(racao), 3), TotalAguaL: roundTo(soma(agua), 3), Pontos: []ConsumoPonto{}}
	for _, t := range ord {
		r, a := valorNoDia(racao, t), valorNoDia(agua, t)
		p := ConsumoPonto{Data: diaChave(t), DiasVida: model.DiasEntre(lote.DataAlojamento, t), RacaoKg: roundTo(r, 3), AguaL: roundTo(a, 3)}
		if r > 0 && a > 0 {
			p.RelacaoAR = ptr(roundTo(a/r, 2))
		}
		if vivas := d.Quantidade - baixasAte(d.Baixas, t); vivas > 0 && a > 0 {
			p.AguaMlAve = ptr(roundTo(a*1000/float64(vivas), 1))
		}
		res.Pontos = append(res.Pontos, p)
	}
	return res, nil
}
