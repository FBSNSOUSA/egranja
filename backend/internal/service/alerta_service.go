package service

import (
	"time"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// AlertaPrioridade define os niveis de prioridade dos alertas.
type AlertaPrioridade string

const (
	PrioridadeCritica AlertaPrioridade = "CRITICA"
	PrioridadeAlta    AlertaPrioridade = "ALTA"
	PrioridadeMedia   AlertaPrioridade = "MEDIA"
)

// Alerta representa um alerta ativo do lote.
type Alerta struct {
	ID                 *uuid.UUID       `json:"id,omitempty"`
	Tipo               string           `json:"tipo"`
	Condicao           string           `json:"condicao"`
	Prioridade         AlertaPrioridade `json:"prioridade"`
	Mensagem           string           `json:"mensagem"`
	LoteID             uuid.UUID        `json:"lote_id"`
	GalpaoNome         string           `json:"galpao_nome,omitempty"`
	Valor              *float64         `json:"valor,omitempty"`
	Limite             *float64         `json:"limite,omitempty"`
	DiasDeVida         int              `json:"dias_de_vida"`
	PrimeiraOcorrencia *time.Time       `json:"primeira_ocorrencia,omitempty"`
}

// AlertaService avalia as regras de alerta e grava o historico (§4.10).
//
// Interface para o scheduler e as notificacoes (P2-C): AvaliarLotesAtivos
// devolve os alertas que acabaram de surgir (status ativo, notificado_em
// nulo); depois de enviar o push, chame MarcarNotificados com os IDs.
// CRITICOS devem ir tambem ao tecnico vinculado (§4.10).
type AlertaService struct {
	loteRepo      *repository.LoteRepository
	checklistRepo *repository.ChecklistRepository
	indicadores   *IndicadoresService
	usuarioRepo   *repository.UsuarioRepository
	db            *gorm.DB
	logger        *slog.Logger
}

// NewAlertaService cria uma nova instancia de AlertaService. Os repositorios
// de mortalidade, pesagem, agua e racao sao aceitos por compatibilidade: os
// dados vem do IndicadoresService.
func NewAlertaService(
	loteRepo *repository.LoteRepository,
	_ *repository.MortalidadeRepository,
	_ *repository.PesagemRepository,
	_ *repository.WaterRepository,
	_ *repository.FeedRepository,
	checklistRepo *repository.ChecklistRepository,
	indicadores *IndicadoresService,
	usuarioRepo *repository.UsuarioRepository,
	logger *slog.Logger,
) *AlertaService {
	return &AlertaService{
		loteRepo:      loteRepo,
		checklistRepo: checklistRepo,
		indicadores:   indicadores,
		usuarioRepo:   usuarioRepo,
		db:            loteRepo.DB(),
		logger:        logger,
	}
}

// Calcular avalia as regras do lote sem gravar nada.
func (s *AlertaService) Calcular(lote *model.Lote) ([]Alerta, error) {
	if !lote.IsAtivo() {
		return nil, nil
	}
	d, loc, err := s.indicadores.CarregarDados(lote)
	if err != nil {
		return nil, err
	}
	ind := CalcularIndices(d)
	e := EntradaAlertas{Dados: d, Indicadores: ind, AgoraLocal: s.indicadores.Agora().In(loc), GalpaoNome: lote.Galpao.Nome}
	if c, err := s.checklistRepo.FindByLoteData(lote.ID, d.Hoje); err == nil && c != nil {
		e.Checklist = EstadoChecklist{Existe: true, Completado: c.Completado, Pct: c.PorcentagemConclusao()}
	}
	if e.Medicamentos, err = medicamentosDoLote(s.db, lote.ID); err != nil {
		return nil, err
	}
	// D138: completude da ficha so perto do abate (evita o custo nos outros dias).
	if CompletudeFichaFn != nil && model.DiasEntre(d.Hoje, d.DataPrevistaAbate) <= LimiteDiasFichaIncompleta {
		if e.Ficha, err = CompletudeFichaFn(s.db, lote, d.Hoje); err != nil {
			return nil, err
		}
	}
	alertas := AvaliarAlertas(e)
	for i := range alertas {
		alertas[i].LoteID = lote.ID
	}
	return alertas, nil
}

// VerificarAlertas avalia as regras, grava o resultado (novos, atualizados e
// resolvidos) e devolve os alertas ativos do lote.
func (s *AlertaService) VerificarAlertas(lote *model.Lote) []Alerta {
	alertas, _, err := s.avaliarEGravar(lote)
	if err != nil {
		s.logger.Error("Erro ao avaliar alertas", slog.String("lote_id", lote.ID.String()), slog.Any("error", err))
		return []Alerta{}
	}
	return alertas
}

func (s *AlertaService) avaliarEGravar(lote *model.Lote) ([]Alerta, []model.AlertaRegistro, error) {
	alertas, err := s.Calcular(lote)
	if err != nil {
		return nil, nil, err
	}
	var novos []model.AlertaRegistro
	agora := s.indicadores.Agora()
	err = s.db.Transaction(func(tx *gorm.DB) error {
		// Serializa a avaliacao concorrente do mesmo lote.
		if err := tx.Exec(`SELECT pg_advisory_xact_lock(hashtext(?))`, "alertas:"+lote.ID.String()).Error; err != nil {
			return err
		}
		var ativos []model.AlertaRegistro
		if err := tx.Where("lote_id = ? AND status = 'ativo'", lote.ID).Find(&ativos).Error; err != nil {
			return err
		}
		porTipo := map[string]*model.AlertaRegistro{}
		for i := range ativos {
			porTipo[ativos[i].Tipo] = &ativos[i]
		}
		vistos := map[string]bool{}
		for i := range alertas {
			a := &alertas[i]
			vistos[a.Tipo] = true
			if reg, ok := porTipo[a.Tipo]; ok {
				if err := tx.Model(&model.AlertaRegistro{}).Where("id = ?", reg.ID).Updates(map[string]interface{}{
					"prioridade": string(a.Prioridade), "condicao": a.Condicao, "mensagem": a.Mensagem,
					"valor": a.Valor, "limite": a.Limite, "dias_de_vida": a.DiasDeVida, "ultima_ocorrencia": agora,
				}).Error; err != nil {
					return err
				}
				a.ID, a.PrimeiraOcorrencia = &reg.ID, &reg.PrimeiraOcorrencia
				continue
			}
			reg := model.AlertaRegistro{
				ID: uuid.New(), LoteID: lote.ID, Tipo: a.Tipo, Prioridade: string(a.Prioridade),
				Condicao: a.Condicao, Mensagem: a.Mensagem, Valor: a.Valor, Limite: a.Limite,
				DiasDeVida: a.DiasDeVida, Status: "ativo", PrimeiraOcorrencia: agora, UltimaOcorrencia: agora,
			}
			if err := tx.Create(&reg).Error; err != nil {
				return err
			}
			a.ID, a.PrimeiraOcorrencia = &reg.ID, &reg.PrimeiraOcorrencia
			novos = append(novos, reg)
		}
		for _, reg := range ativos {
			if !vistos[reg.Tipo] {
				if err := tx.Model(&model.AlertaRegistro{}).Where("id = ?", reg.ID).
					Updates(map[string]interface{}{"status": "resolvido", "resolvido_em": agora}).Error; err != nil {
					return err
				}
			}
		}
		return nil
	})
	if err != nil {
		return nil, nil, err
	}
	if alertas == nil {
		alertas = []Alerta{}
	}
	return alertas, novos, nil
}

// Historico devolve os alertas gravados do lote (ativos e resolvidos), do
// mais recente para o mais antigo, com paginacao.
func (s *AlertaService) Historico(loteID uuid.UUID, page, pageSize int) ([]model.AlertaRegistro, int64, error) {
	var total int64
	q := s.db.Model(&model.AlertaRegistro{}).Where("lote_id = ?", loteID)
	if err := q.Count(&total).Error; err != nil {
		return nil, 0, err
	}
	var regs []model.AlertaRegistro
	err := q.Order("primeira_ocorrencia DESC").Offset((page - 1) * pageSize).Limit(pageSize).Find(&regs).Error
	return regs, total, err
}

// AvaliarLotesAtivos avalia todos os lotes ativos e devolve os alertas novos
// (para o scheduler do P2-C enviar push).
func (s *AlertaService) AvaliarLotesAtivos() ([]model.AlertaRegistro, error) {
	var lotes []model.Lote
	if err := s.db.Preload("Galpao").Where("status = 'ativo'").Find(&lotes).Error; err != nil {
		return nil, err
	}
	var novos []model.AlertaRegistro
	for i := range lotes {
		_, n, err := s.avaliarEGravar(&lotes[i])
		if err != nil {
			s.logger.Error("Erro ao avaliar alertas do lote", slog.String("lote_id", lotes[i].ID.String()), slog.Any("error", err))
			continue
		}
		novos = append(novos, n...)
	}
	return novos, nil
}

// MarcarNotificados registra que o push dos alertas foi enviado.
func (s *AlertaService) MarcarNotificados(ids []uuid.UUID) error {
	if len(ids) == 0 {
		return nil
	}
	return s.db.Model(&model.AlertaRegistro{}).Where("id IN ?", ids).Update("notificado_em", s.indicadores.Agora()).Error
}

// VerificarAlertasTodosLotes verifica alertas de todos os lotes de um usuario.
// Para produtores: seus proprios lotes ativos.
// Para tecnicos: lotes dos produtores vinculados.
func (s *AlertaService) VerificarAlertasTodosLotes(userID uuid.UUID, userTipo string) ([]Alerta, error) {
	var lotes []model.Lote
	var err error

	if userTipo == model.TipoTecnico {
		produtores, err := s.usuarioRepo.FindProdutoresByTecnicoID(userID)
		if err != nil {
			s.logger.Error("Erro ao buscar produtores do tecnico", slog.Any("error", err))
			return nil, err
		}
		var produtorIDs []uuid.UUID
		for _, p := range produtores {
			produtorIDs = append(produtorIDs, p.ID)
		}
		if len(produtorIDs) == 0 {
			return []Alerta{}, nil
		}
		if lotes, err = s.loteRepo.FindAtivosByUsuarios(produtorIDs); err != nil {
			return nil, err
		}
	} else {
		if lotes, err = s.loteRepo.FindAtivos(userID); err != nil {
			return nil, err
		}
	}

	todos := []Alerta{}
	for i := range lotes {
		todos = append(todos, s.VerificarAlertas(&lotes[i])...)
	}
	return todos, nil
}
