package service

import (
	"log/slog"
	"math"
	"sort"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// PainelService monta o dashboard e o comparativo entre granjas e lotes
// (REQ-005). Nao tem formula propria: cada lote passa por
// IndicadoresService.Calcular (via IndicadoresCalc); aqui so se agrega.
type PainelService struct {
	db      *gorm.DB
	granjas *repository.GranjaRepository
	ind     IndicadoresCalc
	logger  *slog.Logger
}

// NewPainelService cria o servico.
func NewPainelService(db *gorm.DB, granjas *repository.GranjaRepository, ind IndicadoresCalc, logger *slog.Logger) *PainelService {
	return &PainelService{db: db, granjas: granjas, ind: ind, logger: logger}
}

// limitePainelLotes protege o painel de um volume absurdo de lotes finalizados.
const limitePainelLotes = 300

// Status aceitos no painel.
const (
	PainelAtivos     = "ativo"
	PainelFinalizado = "finalizado"
	PainelTodos      = "todos"
)

// Granjas devolve as granjas acessiveis (propria, colaborada, vinculada ao
// tecnico) com os lotes e a media dos indicadores. status: ativo (padrao),
// finalizado ou todos.
func (s *PainelService) Granjas(usuarioID uuid.UUID, status string) ([]dto.GranjaPainelDTO, error) {
	granjas, err := s.granjas.FindAcessiveis(usuarioID)
	if err != nil {
		return nil, err
	}
	ids := make([]uuid.UUID, 0, len(granjas))
	for _, g := range granjas {
		ids = append(ids, g.ID)
	}
	var lotes []model.Lote
	if len(ids) > 0 {
		q := s.db.Preload("Galpao").
			Joins("JOIN galpaos ON galpaos.id = lotes.galpao_id").
			Where("galpaos.granja_id IN ?", ids)
		switch status {
		case PainelFinalizado, PainelAtivos:
			q = q.Where("lotes.status = ?", status)
		}
		if err := q.Order("lotes.data_alojamento DESC").Limit(limitePainelLotes).Find(&lotes).Error; err != nil {
			return nil, err
		}
	}
	porGranja := map[uuid.UUID][]dto.PainelLoteDTO{}
	nomes := map[uuid.UUID]string{}
	for _, g := range granjas {
		nomes[g.ID] = g.Nome
	}
	for i := range lotes {
		l := &lotes[i]
		ind, err := s.ind.Calcular(l)
		if err != nil || ind == nil {
			s.logger.Warn("painel: indicadores indisponiveis", slog.String("lote_id", l.ID.String()))
			continue
		}
		if l.Galpao.GranjaID == nil {
			continue
		}
		gid := *l.Galpao.GranjaID
		porGranja[gid] = append(porGranja[gid], LoteParaPainel(l, ind, gid, nomes[gid]))
	}

	out := make([]dto.GranjaPainelDTO, 0, len(granjas))
	for _, g := range granjas {
		gd := AgregarGranja(g.ID, g.Nome, g.Latitude, g.Longitude, len(g.Galpaos), porGranja[g.ID])
		out = append(out, gd)
	}
	RankearGranjas(out)
	return out, nil
}

// LoteParaPainel converte os indicadores oficiais do lote no resumo do painel.
func LoteParaPainel(l *model.Lote, ind *dto.LoteIndicadoresResponse, granjaID uuid.UUID, granjaNome string) dto.PainelLoteDTO {
	return dto.PainelLoteDTO{
		LoteID: l.ID, GranjaID: granjaID, GranjaNome: granjaNome, GalpaoID: l.GalpaoID, GalpaoNome: l.Galpao.Nome,
		Status: l.Status, DiasDeVida: ind.DiasDeVida, AvesAlojadas: ind.AvesAlojadas, AvesVivas: ind.AvesVivas,
		MortalidadePct: ind.MortalidadePct, Viabilidade: ind.Viabilidade, ICA: ind.ICA, IEP: ind.IEP,
		ClassificacaoIEP: ind.ClassificacaoIEP, GPD: ind.GPD, PesoMedioG: ind.UltimoPesoMedio,
		PesoPadraoG: ind.PesoPadraoG, DesvioPesoPct: ind.DesvioPesoPct,
	}
}

func media(vs []float64) *float64 {
	if len(vs) == 0 {
		return nil
	}
	var s float64
	for _, v := range vs {
		s += v
	}
	m := math.Round(s/float64(len(vs))*100) / 100
	return &m
}

// AgregarGranja soma aves, pondera a mortalidade pelas aves alojadas e tira a
// media simples de ICA, IEP, GPD e desvio de peso entre os lotes que tem o
// indicador. Os lotes saem ordenados por IEP (ranking dentro da granja nao e
// atribuido aqui: o ranking e entre todos os lotes comparados).
func AgregarGranja(id uuid.UUID, nome string, lat, lng *float64, galpoes int, lotes []dto.PainelLoteDTO) dto.GranjaPainelDTO {
	g := dto.GranjaPainelDTO{ID: id, Nome: nome, Latitude: lat, Longitude: lng, TotalGalpaos: galpoes, TotalLotes: len(lotes), Lotes: lotes}
	if g.Lotes == nil {
		g.Lotes = []dto.PainelLoteDTO{}
	}
	var ica, iep, gpd, desv []float64
	var mortes float64
	for _, l := range lotes {
		if l.Status == PainelAtivos {
			g.TotalLotesAtivos++
		}
		g.TotalAves += l.AvesAlojadas
		g.TotalAvesVivas += l.AvesVivas
		mortes += float64(l.AvesAlojadas - l.AvesVivas)
		if l.ICA != nil {
			ica = append(ica, *l.ICA)
		}
		if l.IEP != nil {
			iep = append(iep, *l.IEP)
		}
		if l.GPD != nil {
			gpd = append(gpd, *l.GPD)
		}
		if l.DesvioPesoPct != nil {
			desv = append(desv, *l.DesvioPesoPct)
		}
	}
	if g.TotalAves > 0 {
		g.MortalidadePct = math.Round(mortes/float64(g.TotalAves)*10000) / 100
	}
	g.ICAMedio, g.IEPMedio, g.GPDMedio, g.DesvioPesoMedioPct = media(ica), media(iep), media(gpd), media(desv)
	return g
}

// ordemIEP: maior primeiro; sem IEP por ultimo, estavel.
func menorIEP(a, b *float64) bool {
	if a == nil {
		return false
	}
	if b == nil {
		return true
	}
	return *a > *b
}

// RankearGranjas ordena por IEP medio decrescente e numera o ranking das que
// tem IEP. Tambem ordena e numera os lotes de cada granja.
func RankearGranjas(gs []dto.GranjaPainelDTO) {
	sort.SliceStable(gs, func(i, j int) bool { return menorIEP(gs[i].IEPMedio, gs[j].IEPMedio) })
	pos := 0
	for i := range gs {
		if gs[i].IEPMedio != nil {
			pos++
			p := pos
			gs[i].RankingIEP = &p
		}
		sort.SliceStable(gs[i].Lotes, func(a, b int) bool { return menorIEP(gs[i].Lotes[a].IEP, gs[i].Lotes[b].IEP) })
	}
}

// RankearLotes ordena por IEP decrescente e numera o ranking (1 = melhor).
func RankearLotes(ls []dto.PainelLoteDTO) {
	sort.SliceStable(ls, func(i, j int) bool { return menorIEP(ls[i].IEP, ls[j].IEP) })
	pos := 0
	for i := range ls {
		if ls[i].IEP != nil {
			pos++
			p := pos
			ls[i].RankingIEP = &p
		}
	}
}

// Dashboard consolida os totais e as medias de todas as granjas acessiveis.
func (s *PainelService) Dashboard(usuarioID uuid.UUID) (*dto.DashboardConsolidadoResponse, error) {
	gs, err := s.Granjas(usuarioID, PainelAtivos)
	if err != nil {
		return nil, err
	}
	return ConsolidarDashboard(gs), nil
}

// ConsolidarDashboard soma as granjas; as medias sao dos lotes (nao das medias das granjas).
func ConsolidarDashboard(gs []dto.GranjaPainelDTO) *dto.DashboardConsolidadoResponse {
	r := &dto.DashboardConsolidadoResponse{TotalGranjas: len(gs), Granjas: gs}
	if r.Granjas == nil {
		r.Granjas = []dto.GranjaPainelDTO{}
	}
	var ica, iep, gpd []float64
	var mortes float64
	for _, g := range gs {
		r.TotalGalpaos += g.TotalGalpaos
		r.TotalLotesAtivos += g.TotalLotesAtivos
		r.TotalAves += g.TotalAves
		r.TotalAvesVivas += g.TotalAvesVivas
		mortes += float64(g.TotalAves - g.TotalAvesVivas)
		for _, l := range g.Lotes {
			if l.ICA != nil {
				ica = append(ica, *l.ICA)
			}
			if l.IEP != nil {
				iep = append(iep, *l.IEP)
			}
			if l.GPD != nil {
				gpd = append(gpd, *l.GPD)
			}
		}
	}
	if r.TotalAves > 0 {
		r.MortalidadeMedia = math.Round(mortes/float64(r.TotalAves)*10000) / 100
	}
	r.ICAMedio, r.IEPMedio, r.GPDMedio = media(ica), media(iep), media(gpd)
	return r
}

// Comparativo ranqueia granjas e lotes por IEP. status: ativo, finalizado ou todos.
func (s *PainelService) Comparativo(usuarioID uuid.UUID, status string) (*dto.ComparativoGranjaResponse, error) {
	gs, err := s.Granjas(usuarioID, status)
	if err != nil {
		return nil, err
	}
	lotes := []dto.PainelLoteDTO{}
	for _, g := range gs {
		lotes = append(lotes, g.Lotes...)
	}
	RankearLotes(lotes)
	return &dto.ComparativoGranjaResponse{Granjas: gs, Lotes: lotes}, nil
}
