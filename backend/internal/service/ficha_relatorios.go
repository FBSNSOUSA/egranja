package service

import (
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"gorm.io/gorm"
)

// Relatorios da ficha do lote, pagina 2 (Onda B1).

// MortalidadeSemanal monta a grade semanal da ficha (D111).
func (s *RelatorioService) MortalidadeSemanal(lote *model.Lote) (*GradeMortalidade, error) {
	baixas, err := BaixasFicha(s.loteRepo.DB(), lote.ID)
	if err != nil {
		return nil, err
	}
	g := MontarGradeMortalidade(lote.DataAlojamento, lote.Quantidade, baixas)
	return &g, nil
}

// PlanoPesagem devolve o planejado x realizado da pesagem do lote (D116).
func (s *RelatorioService) PlanoPesagem(lote *model.Lote) (*PlanoPesagemRelatorio, error) {
	d, _, err := s.indicadores.CarregarDados(lote)
	if err != nil {
		return nil, err
	}
	return planoPesagem(s.loteRepo.DB(), d, lote)
}

// PlanoPesagemDB e o planejado x realizado lido de uma conexao ou transacao
// qualquer (ficha em PDF e hash do dossie, Onda C2).
func PlanoPesagemDB(db *gorm.DB, lote *model.Lote) (*PlanoPesagemRelatorio, error) {
	ind := &IndicadoresService{db: db, logger: slog.Default(), agora: time.Now}
	d, _, err := ind.carregarDados(db, lote)
	if err != nil {
		return nil, err
	}
	return planoPesagem(db, d, lote)
}

func planoPesagem(db *gorm.DB, d DadosLote, lote *model.Lote) (*PlanoPesagemRelatorio, error) {
	var pes []model.Pesagem
	if err := db.Where("lote_id = ?", lote.ID).Order("data, created_at").Find(&pes).Error; err != nil {
		return nil, err
	}
	in := make([]PesagemPlano, 0, len(pes))
	for _, p := range pes {
		in = append(in, PesagemPlano{ID: p.ID, Data: p.Data, CriadaEm: p.CreatedAt, IdadeProgramada: p.IdadeProgramada,
			Aves: p.QuantidadeTotal, PesoMedioG: p.PesoMedio})
	}
	perfil, fonte := PerfilPesagemLote(lote)
	rel := MontarPlanoPesagem(d, perfil, fonte, in)
	return &rel, nil
}

// BalancoRacao devolve o balanco de racao no formato da ficha (D112).
func (s *RelatorioService) BalancoRacao(lote *model.Lote) (*BalancoRacao, error) {
	return BalancoRacaoLote(s.loteRepo.DB(), lote)
}
