package cobranca

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Patrocinio (D86): uma organizacao ou um tecnico paga o plano de cooperados
// escolhidos. A faixa e calculada pelo total de galpoes patrocinados e a
// fatura e consolidada (um item por produtor). Ao encerrar, o produtor
// mantem os dados e ganha carencia para assinar por conta propria.

// Patrocinado e um produtor coberto.
type Patrocinado struct {
	ProdutorID uuid.UUID `json:"produtor_id"`
	Nome       string    `json:"nome"`
	Galpoes    int       `json:"galpoes"`
	Desde      time.Time `json:"desde"`
}

// Elegivel e um produtor que o patrocinador pode cobrir.
type Elegivel struct {
	ProdutorID          uuid.UUID `json:"produtor_id"`
	Nome                string    `json:"nome"`
	Galpoes             int       `json:"galpoes"`
	PatrocinadoPorOutro bool      `json:"patrocinado_por_outro"`
	PatrocinadoPorMim   bool      `json:"-"`
}

// ResumoPatrocinio e a resposta de GET .../patrocinios.
type ResumoPatrocinio struct {
	Assinatura          *AssinaturaResumo `json:"assinatura"`
	Plano               *Plano            `json:"plano"`
	GalpoesPatrocinados int               `json:"galpoes_patrocinados"`
	ValorMensalCentavos int64             `json:"valor_mensal_centavos"`
	Patrocinados        []Patrocinado     `json:"patrocinados"`
	Elegiveis           []Elegivel        `json:"elegiveis"`
	FaturaEmAberto      *Fatura           `json:"fatura_em_aberto"`
}

// sqlElegiveis devolve os produtores que o pagador pode patrocinar:
// tecnico = produtores vinculados; organizacao = membros com papel produtor.
func sqlElegiveis(p Pagador) (string, interface{}) {
	if p.OrganizacaoID != nil {
		return `SELECT m.usuario_id FROM organizacao_membros m JOIN usuarios u ON u.id = m.usuario_id
			WHERE m.organizacao_id = ? AND m.papel = 'produtor' AND u.tipo = 'produtor'`, *p.OrganizacaoID
	}
	return `SELECT tp.produtor_id FROM tecnico_produtores tp JOIN usuarios u ON u.id = tp.produtor_id
		WHERE tp.tecnico_id = ? AND u.tipo = 'produtor'`, *p.UsuarioID
}

func (s *Service) assinaturaPagador(ctx context.Context, db *gorm.DB, p Pagador) (*Assinatura, error) {
	var a Assinatura
	q := db.WithContext(ctx)
	if p.OrganizacaoID != nil {
		q = q.Where("organizacao_id = ?", *p.OrganizacaoID)
	} else {
		q = q.Where("usuario_id = ?", *p.UsuarioID)
	}
	err := q.First(&a).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	return &a, err
}

func (s *Service) patrocinados(ctx context.Context, db *gorm.DB, assinaturaID uuid.UUID) ([]Patrocinado, error) {
	var ps []Patrocinado
	err := db.WithContext(ctx).Raw(`SELECT p.produtor_id, COALESCE(u.nome,'') AS nome, p.inicio AS desde,
			(SELECT count(*) FROM galpaos g JOIN granjas gr ON gr.id = g.granja_id WHERE gr.usuario_id = p.produtor_id) AS galpoes
		FROM patrocinios p JOIN usuarios u ON u.id = p.produtor_id
		WHERE p.assinatura_id = ? AND p.fim IS NULL ORDER BY u.nome`, assinaturaID).Scan(&ps).Error
	return ps, err
}

// ResumoPatrocinio monta a visao do patrocinador.
func (s *Service) ResumoPatrocinio(ctx context.Context, p Pagador) (*ResumoPatrocinio, error) {
	out := &ResumoPatrocinio{Patrocinados: []Patrocinado{}, Elegiveis: []Elegivel{}}
	a, err := s.assinaturaPagador(ctx, s.db, p)
	if err != nil {
		return nil, err
	}
	if a != nil {
		out.Assinatura = a.resumo()
		if out.Patrocinados, err = s.patrocinados(ctx, s.db, a.ID); err != nil {
			return nil, err
		}
		for _, pt := range out.Patrocinados {
			out.GalpoesPatrocinados += pt.Galpoes
		}
		if len(out.Patrocinados) > 0 {
			if pl, err := s.planoPorTotal(ctx, out.GalpoesPatrocinados); err == nil && pl != nil {
				out.Plano, out.ValorMensalCentavos = pl, pl.PrecoCentavos
			}
		}
		if out.FaturaEmAberto, err = s.faturaEmAberto(ctx, a.ID); err != nil {
			return nil, err
		}
		if out.FaturaEmAberto != nil {
			out.FaturaEmAberto.PagadorNome = s.nomePagador(ctx, p)
		}
	}
	q, arg := sqlElegiveis(p)
	var meuID uuid.UUID
	if a != nil {
		meuID = a.ID
	}
	if err := s.db.WithContext(ctx).Raw(`SELECT u.id AS produtor_id, COALESCE(u.nome,'') AS nome,
			(SELECT count(*) FROM galpaos g JOIN granjas gr ON gr.id = g.granja_id WHERE gr.usuario_id = u.id) AS galpoes,
			EXISTS (SELECT 1 FROM patrocinios pt WHERE pt.produtor_id = u.id AND pt.fim IS NULL AND pt.assinatura_id <> ?) AS patrocinado_por_outro,
			EXISTS (SELECT 1 FROM patrocinios pt WHERE pt.produtor_id = u.id AND pt.fim IS NULL AND pt.assinatura_id = ?) AS patrocinado_por_mim
		FROM usuarios u WHERE u.id IN (`+q+`) ORDER BY u.nome`, meuID, meuID, arg).Scan(&out.Elegiveis).Error; err != nil {
		return nil, err
	}
	eleg := out.Elegiveis[:0]
	for _, e := range out.Elegiveis {
		if !e.PatrocinadoPorMim {
			eleg = append(eleg, e)
		}
	}
	out.Elegiveis = eleg
	return out, nil
}

// planoPorTotal escolhe o menor plano ativo que comporta n galpoes.
func (s *Service) planoPorTotal(ctx context.Context, n int) (*Plano, error) {
	planos, err := s.PlanosAtivos(ctx)
	if err != nil {
		return nil, err
	}
	i := escolher(planos, n)
	if i < 0 {
		return nil, nil
	}
	return &planos[i], nil
}

// Patrocinar cobre os produtores informados (todos precisam ser elegiveis).
func (s *Service) Patrocinar(ctx context.Context, p Pagador, ator uuid.UUID, produtores []uuid.UUID, doc string) (*ResumoPatrocinio, error) {
	if len(produtores) == 0 {
		return nil, negocio(http.StatusUnprocessableEntity, "VALIDATION_ERROR", "Escolha pelo menos um cooperado para patrocinar.")
	}
	var nova *Fatura
	var cancelar []string
	var avisar []uuid.UUID
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		lockID := ator
		if p.OrganizacaoID != nil {
			lockID = *p.OrganizacaoID
		}
		if err := lockConta(tx, lockID); err != nil {
			return err
		}
		q, arg := sqlElegiveis(p)
		ok, err := ScanIDs(tx.Raw(`SELECT id FROM usuarios WHERE id IN (?) AND id IN (`+q+`)`, produtores, arg))
		if err != nil {
			return err
		}
		if len(ok) != len(unicos(produtores)) {
			return ErrNaoEncontrado // nao revela produtores alheios
		}
		if err := s.documentoPagador(ctx, tx, p, doc); err != nil {
			return err
		}
		a, err := s.assinaturaPagador(ctx, tx, p)
		if err != nil {
			return err
		}
		hoje := s.Hoje()
		if a == nil {
			planos, err := s.PlanosAtivos(ctx)
			if err != nil || len(planos) == 0 {
				return negocio(http.StatusConflict, "COBRANCA_DESLIGADA", "Não há planos ativos para patrocinar.")
			}
			a = &Assinatura{PagadorTipo: p.Tipo, UsuarioID: p.UsuarioID, OrganizacaoID: p.OrganizacaoID, PlanoID: planos[0].ID,
				Status: StatusAtiva, FormaPagamento: FormaIndefinida, PeriodoInicio: PData(hoje), PeriodoFim: PData(hoje.AddDate(0, 1, 0))}
			if err := tx.Create(a).Error; err != nil {
				return err
			}
		} else if a.Status != StatusAtiva || a.PeriodoFim == nil || !a.PeriodoFim.After(hoje) {
			// Reativa o patrocinio parado: novo periodo a partir de hoje.
			if err := tx.Model(a).Updates(map[string]interface{}{"status": StatusAtiva, "cancelada_em": nil,
				"periodo_inicio": NovaData(hoje), "periodo_fim": NovaData(hoje.AddDate(0, 1, 0))}).Error; err != nil {
				return err
			}
			a.Status, a.PeriodoInicio, a.PeriodoFim = StatusAtiva, PData(hoje), PData(hoje.AddDate(0, 1, 0))
		}
		for _, pid := range unicos(produtores) {
			var outro struct {
				AssinaturaID uuid.UUID
				Nome         string
			}
			r := tx.Raw(`SELECT p.assinatura_id, COALESCE(o.nome, u.nome, '') AS nome FROM patrocinios p
				JOIN assinaturas a ON a.id = p.assinatura_id LEFT JOIN organizacoes o ON o.id = a.organizacao_id
				LEFT JOIN usuarios u ON u.id = a.usuario_id WHERE p.produtor_id = ? AND p.fim IS NULL`, pid).Scan(&outro)
			if r.Error != nil {
				return r.Error
			}
			if r.RowsAffected > 0 {
				if outro.AssinaturaID == a.ID {
					continue
				}
				return negocio(http.StatusConflict, "JA_PATROCINADO", fmt.Sprintf("Um dos cooperados já é patrocinado por %s.", outro.Nome))
			}
			if err := tx.Exec(`INSERT INTO patrocinios (assinatura_id, produtor_id, criado_por) VALUES (?, ?, ?)`, a.ID, pid, ator).Error; err != nil {
				return err
			}
			ids, err := s.marcarPatrocinada(ctx, tx, pid)
			if err != nil {
				return err
			}
			cancelar = append(cancelar, ids...)
			avisar = append(avisar, pid)
		}
		f, canc, err := s.reprecificarPatrocinio(ctx, tx, a)
		nova, cancelar = f, append(cancelar, canc...)
		return err
	})
	if err != nil {
		return nil, err
	}
	s.cancelarNoGateway(ctx, cancelar)
	s.cobrarNoGateway(ctx, nova)
	if len(avisar) > 0 {
		s.notificar(ctx, avisar, "Seu plano agora é patrocinado",
			fmt.Sprintf("%s passou a pagar o seu plano do Granjex. Seus dados continuam só seus.", s.nomePagador(ctx, p)))
	}
	return s.ResumoPatrocinio(ctx, p)
}

// marcarPatrocinada poe a assinatura propria do produtor em "patrocinada" e
// cancela as faturas futuras dele (as vencidas continuam devidas).
func (s *Service) marcarPatrocinada(ctx context.Context, tx *gorm.DB, produtorID uuid.UUID) ([]string, error) {
	c, err := s.carregarConta(ctx, tx, produtorID)
	if err != nil {
		return nil, err
	}
	if c.Assinatura == nil {
		return nil, nil
	}
	if c.Virtual {
		c.Assinatura.Status = StatusPatrocinada
		return nil, tx.Create(c.Assinatura).Error
	}
	if err := tx.Model(c.Assinatura).Updates(map[string]interface{}{"status": StatusPatrocinada, "carencia_ate": nil}).Error; err != nil {
		return nil, err
	}
	return s.cancelarFuturas(ctx, tx, c.Assinatura.ID)
}

// EncerrarPatrocinio tira um produtor do patrocinio e abre a carencia dele.
func (s *Service) EncerrarPatrocinio(ctx context.Context, p Pagador, ator, produtorID uuid.UUID) (*ResumoPatrocinio, error) {
	var nova *Fatura
	var cancelar []string
	var carencia time.Time
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		a, err := s.assinaturaPagador(ctx, tx, p)
		if err != nil {
			return err
		}
		if a == nil {
			return ErrNaoEncontrado
		}
		res := tx.Exec(`UPDATE patrocinios SET fim = now(), encerrado_por = ? WHERE assinatura_id = ? AND produtor_id = ? AND fim IS NULL`,
			ator, a.ID, produtorID)
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			return ErrNaoEncontrado
		}
		par, err := s.Parametros(ctx)
		if err != nil {
			return err
		}
		carencia = s.Hoje().AddDate(0, 0, par.CarenciaPatrocinioDias)
		if err := tx.Exec(`UPDATE assinaturas SET status = 'carencia', carencia_ate = ? WHERE usuario_id = ? AND status = 'patrocinada'`,
			NovaData(carencia), produtorID).Error; err != nil {
			return err
		}
		nova, cancelar, err = s.reprecificarPatrocinio(ctx, tx, a)
		return err
	})
	if err != nil {
		return nil, err
	}
	s.cancelarNoGateway(ctx, cancelar)
	s.cobrarNoGateway(ctx, nova)
	s.notificar(ctx, []uuid.UUID{produtorID}, "O patrocínio do seu plano terminou",
		fmt.Sprintf("Seus dados continuam com você. Assine um plano até %s em Meu plano para continuar registrando.", DataBR(carencia)))
	return s.ResumoPatrocinio(ctx, p)
}

// reprecificarPatrocinio recalcula a faixa pelo total de galpoes e refaz a
// fatura do periodo atual se ainda estiver em aberto. Sem patrocinados, a
// assinatura do patrocinador para de renovar.
func (s *Service) reprecificarPatrocinio(ctx context.Context, tx *gorm.DB, a *Assinatura) (*Fatura, []string, error) {
	ps, err := s.patrocinados(ctx, tx, a.ID)
	if err != nil {
		return nil, nil, err
	}
	if len(ps) == 0 {
		ids, err := s.cancelarFuturas(ctx, tx, a.ID)
		if err != nil {
			return nil, nil, err
		}
		return nil, ids, tx.Model(a).Updates(map[string]interface{}{"status": StatusCancelada, "cancelada_em": s.now()}).Error
	}
	total := 0
	for _, p := range ps {
		total += p.Galpoes
	}
	pl, err := s.planoPorTotal(ctx, total)
	if err != nil {
		return nil, nil, err
	}
	if pl == nil {
		return nil, nil, negocio(http.StatusConflict, "SEM_FAIXA", "Nenhum plano ativo comporta o total de galpões patrocinados.")
	}
	if a.PlanoID != pl.ID {
		if err := tx.Model(a).Update("plano_id", pl.ID).Error; err != nil {
			return nil, nil, err
		}
		a.PlanoID = pl.ID
	}
	return s.reprecificarPeriodo(ctx, tx, a, pl.PrecoCentavos, itensPatrocinio(pl, ps, total), "Granjex: patrocínio "+pl.Nome)
}

func itensPatrocinio(pl *Plano, ps []Patrocinado, total int) Itens {
	itens := Itens{{Descricao: fmt.Sprintf("Plano %s pelo total de %s patrocinados", pl.Nome, plural(total, "galpão", "galpões")),
		ValorCentavos: &pl.PrecoCentavos}}
	for _, p := range ps {
		g := p.Galpoes
		itens = append(itens, ItemFatura{Descricao: "Cooperado patrocinado", ProdutorNome: p.Nome, Galpoes: &g})
	}
	return itens
}

// documentoPagador valida o CPF/CNPJ do tecnico (organizacao usa o cadastro).
func (s *Service) documentoPagador(ctx context.Context, tx *gorm.DB, p Pagador, doc string) error {
	doc = NormalizarDocumento(doc)
	if doc != "" && !DocumentoValido(doc) {
		return negocio(http.StatusUnprocessableEntity, "CPF_CNPJ_INVALIDO", "CPF ou CNPJ inválido. Confira os números.")
	}
	var atual *string
	if p.OrganizacaoID != nil {
		if doc != "" {
			if err := tx.Exec(`UPDATE organizacoes SET cpf_cnpj = ? WHERE id = ?`, doc, *p.OrganizacaoID).Error; err != nil {
				return err
			}
		}
		_ = tx.Raw(`SELECT cpf_cnpj FROM organizacoes WHERE id = ?`, *p.OrganizacaoID).Row().Scan(&atual) // ausente: sem documento
	} else {
		if doc != "" {
			if err := tx.Exec(`UPDATE usuarios SET cpf_cnpj = ? WHERE id = ?`, doc, *p.UsuarioID).Error; err != nil {
				return err
			}
		}
		_ = tx.Raw(`SELECT cpf_cnpj FROM usuarios WHERE id = ?`, *p.UsuarioID).Row().Scan(&atual)
	}
	if s.gw != nil && s.gw.RequerDocumento() && (atual == nil || *atual == "") {
		return negocio(http.StatusUnprocessableEntity, "CPF_CNPJ_OBRIGATORIO", "Informe o CPF ou CNPJ de quem paga, exigido para boleto e nota fiscal.")
	}
	return nil
}

func unicos(ids []uuid.UUID) []uuid.UUID {
	seen := map[uuid.UUID]bool{}
	out := ids[:0:0]
	for _, id := range ids {
		if !seen[id] {
			seen[id] = true
			out = append(out, id)
		}
	}
	return out
}
