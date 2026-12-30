package service

import (
	"errors"
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/trilha"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// IndicadoresService carrega os dados do lote e calcula os indices
// zootecnicos com as funcoes puras de indicadores_calc.go.
type IndicadoresService struct {
	loteRepo *repository.LoteRepository
	db       *gorm.DB
	logger   *slog.Logger
	agora    func() time.Time
	carencia sanidade.CarenciaChecker // P2-E (D26); nil = regra pura sobre o banco
	trilha   *trilha.Service          // trilha de auditoria (D17); nil = sem evento
}

// NewIndicadoresService cria uma nova instancia de IndicadoresService.
func NewIndicadoresService(loteRepo *repository.LoteRepository, logger *slog.Logger) *IndicadoresService {
	return &IndicadoresService{
		loteRepo: loteRepo,
		db:       loteRepo.DB(),
		logger:   logger,
		agora:    time.Now,
	}
}

// WithClock troca o relogio (testes).
func (s *IndicadoresService) WithClock(f func() time.Time) *IndicadoresService {
	s.agora = f
	return s
}

// Agora devolve o instante atual do relogio do servico.
func (s *IndicadoresService) Agora() time.Time { return s.agora() }

type contextoGalpao struct {
	Timezone     string
	ComprimentoM *float64
	LarguraM     *float64
}

func (s *IndicadoresService) contexto(db *gorm.DB, lote *model.Lote) (contextoGalpao, error) {
	var c contextoGalpao
	err := db.Raw(`SELECT g.timezone, gp.comprimento_m, gp.largura_m
		FROM galpaos gp JOIN granjas g ON g.id = gp.granja_id WHERE gp.id = ?`, lote.GalpaoID).Scan(&c).Error
	return c, err
}

// Fuso devolve o fuso da granja do lote (D27).
func (s *IndicadoresService) Fuso(lote *model.Lote) *time.Location {
	c, err := s.contexto(s.db, lote)
	if err != nil {
		s.logger.Warn("fuso da granja indisponivel; usando o padrao", slog.Any("error", err))
	}
	return model.LocationOrDefault(c.Timezone)
}

// HojeDoLote devolve o dia civil de hoje no fuso da granja do lote.
func (s *IndicadoresService) HojeDoLote(lote *model.Lote) (time.Time, *time.Location) {
	loc := s.Fuso(lote)
	return model.DataCivil(s.agora(), loc), loc
}

// CarregarDados le do banco tudo o que as formulas usam.
func (s *IndicadoresService) CarregarDados(lote *model.Lote) (DadosLote, *time.Location, error) {
	return s.carregarDados(s.db, lote)
}

func (s *IndicadoresService) carregarDados(db *gorm.DB, lote *model.Lote) (DadosLote, *time.Location, error) {
	ctxg, err := s.contexto(db, lote)
	if err != nil {
		return DadosLote{}, nil, err
	}
	loc := model.LocationOrDefault(ctxg.Timezone)
	d := DadosLote{
		Hoje:              model.DataCivil(s.agora(), loc),
		DataAlojamento:    lote.DataAlojamento,
		DataPrevistaAbate: lote.DataPrevistaAbate,
		DataFinalizacao:   lote.DataFinalizacao,
		Quantidade:        lote.Quantidade,
		PesoInicialG:      lote.PesoInicialG,
		Sexo:              lote.Tipo,
	}
	if lote.Linhagem != nil {
		d.Linhagem = *lote.Linhagem
	}
	if ctxg.ComprimentoM != nil && ctxg.LarguraM != nil {
		d.AreaM2 = ptr(*ctxg.ComprimentoM * *ctxg.LarguraM)
	}

	var baixas []struct {
		Data        time.Time
		Mortes      int
		Eliminacoes int
		Retiradas   int
	}
	// D110: o tipo de baixa e do registro; eliminacao entra no total (D25).
	// D113: retiradas para consumo proprio entram so nas aves vivas.
	if err := db.Raw(`SELECT data, SUM(mortes) AS mortes, SUM(eliminacoes) AS eliminacoes, SUM(retiradas) AS retiradas FROM (
			SELECT data, CASE WHEN tipo_baixa = 'eliminado' THEN 0 ELSE quantidade END AS mortes,
			       CASE WHEN tipo_baixa = 'eliminado' THEN quantidade ELSE 0 END AS eliminacoes, 0 AS retiradas
			  FROM mortalidades WHERE lote_id = ? AND deleted_at IS NULL
			UNION ALL
			SELECT data, 0, 0, quantidade FROM retiradas_aves WHERE lote_id = ? AND deleted_at IS NULL
		) b GROUP BY data ORDER BY data`, lote.ID, lote.ID).Scan(&baixas).Error; err != nil {
		return d, loc, err
	}
	for _, b := range baixas {
		d.Baixas = append(d.Baixas, BaixaDia{Data: b.Data, Mortes: b.Mortes, Eliminacoes: b.Eliminacoes, Retiradas: b.Retiradas})
	}

	diario := func(sql string) ([]DiaValor, error) {
		var rows []struct {
			Data  time.Time
			Valor float64
		}
		if err := db.Raw(sql, lote.ID).Scan(&rows).Error; err != nil {
			return nil, err
		}
		out := make([]DiaValor, 0, len(rows))
		for _, r := range rows {
			out = append(out, DiaValor{Data: r.Data, Valor: r.Valor})
		}
		return out, nil
	}
	if d.ConsumoRacao, err = diario(`SELECT data, SUM(quantidade_kg) AS valor FROM feed_consumptions WHERE lote_id = ? AND deleted_at IS NULL GROUP BY data ORDER BY data`); err != nil {
		return d, loc, err
	}
	if d.Agua, err = diario(`SELECT data, SUM(quantidade_litros) AS valor FROM water_consumptions WHERE lote_id = ? AND deleted_at IS NULL AND quantidade_litros IS NOT NULL GROUP BY data ORDER BY data`); err != nil {
		return d, loc, err
	}

	var rec struct {
		Recebido float64
		Sobra    float64
	}
	// D112: recebido liquido = entradas (fabrica, sobra anterior, de outro
	// criador) menos o transferido para outro criador.
	if err := db.Raw(`SELECT
			COALESCE(SUM(CASE WHEN movimento = 'transferido_criador' THEN -quantidade_kg ELSE quantidade_kg END)
			         FILTER (WHERE movimento <> 'sobra_final'), 0) AS recebido,
			COALESCE(SUM(quantidade_kg) FILTER (WHERE movimento = 'sobra_final'), 0) AS sobra
		FROM feed_receipts WHERE lote_id = ? AND deleted_at IS NULL`, lote.ID).Scan(&rec).Error; err != nil {
		return d, loc, err
	}
	d.RecebidoRacaoKg, d.SobraRacaoKg = rec.Recebido, rec.Sobra
	if d.EntradasRacao, err = diario(`SELECT data_recebimento AS data,
			SUM(CASE WHEN movimento = 'transferido_criador' THEN -quantidade_kg ELSE quantidade_kg END) AS valor
		FROM feed_receipts WHERE lote_id = ? AND deleted_at IS NULL AND movimento <> 'sobra_final'
		GROUP BY data_recebimento ORDER BY data_recebimento`); err != nil {
		return d, loc, err
	}

	var pes []model.Pesagem
	if err := db.Where("lote_id = ?", lote.ID).Order("data DESC, created_at DESC").Find(&pes).Error; err != nil {
		return d, loc, err
	}
	for _, p := range pes {
		d.Pesagens = append(d.Pesagens, PesagemDado{
			Data: p.Data, CriadaEm: p.CreatedAt, PesoMedioG: p.PesoMedio, Quantidade: p.QuantidadeTotal, IdadeProgramada: p.IdadeProgramada,
			Metodo: p.Metodo, CVPct: p.CVPct, UniformidadePct: p.UniformidadePct,
		})
	}
	return d, loc, nil
}

// Calcular retorna todos os indicadores zootecnicos de um lote.
func (s *IndicadoresService) Calcular(lote *model.Lote) (*dto.LoteIndicadoresResponse, error) {
	d, loc, err := s.CarregarDados(lote)
	if err != nil {
		s.logger.Error("Erro ao carregar dados do lote", slog.Any("error", err))
		return nil, err
	}
	resp := CalcularIndices(d)
	resp.LoteID = lote.ID
	resp.Timezone = loc.String()
	if !lote.IsAtivo() {
		if f, err := s.Fechamento(lote.ID); err == nil && f != nil {
			resp.Fechamento = f
		}
	}
	return resp, nil
}

// Fechamento devolve o snapshot oficial do lote finalizado (nil se nao houver).
func (s *IndicadoresService) Fechamento(loteID uuid.UUID) (*model.LoteFechamento, error) {
	var f model.LoteFechamento
	err := s.db.Where("lote_id = ?", loteID).First(&f).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &f, nil
}
