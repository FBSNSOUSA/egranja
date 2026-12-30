package operacional

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Nomes das entidades de campo do P3-D no protocolo de sync (docs/sync.md).
const (
	SyncCloro        = "medicao_cloro"
	SyncHigienizacao = "higienizacao_caixa"
	SyncPontoPraga   = "ponto_praga"
	SyncInspecao     = "inspecao_praga"
	SyncTarefa       = "tarefa"
	SyncRomaneio     = "romaneio"
)

// paraRejeicao converte erro de negocio em recusa permanente do sync.
func paraRejeicao(a *service.ApplyCtx, err error) error {
	var en *erroNegocio
	if errors.As(err, &en) {
		return a.Reject(en.Code, en.Message)
	}
	return err
}

// RegistrarSync acrescenta as entidades de campo ao protocolo. Chamado na
// montagem do servidor com o SyncService.Register.
func RegistrarSync(reg func(service.SyncEntity)) {
	registrarSyncAlojamento(reg)
	registrarSyncFicha(reg)   // Onda B1: retiradas de aves e lembretes de pesagem
	registrarSyncFichaB2(reg) // Onda B2: medicamentos, produtos quimicos e acoes de ambiencia
	// I1: o lote criado offline passa pela mesma regra de vazio sanitario da REST.
	service.HookAlojamento = func(a *service.ApplyCtx, alojamento time.Time, justificativa *string) error {
		return paraRejeicao(a, VerificarVazio(a.Tx, a.ParentID, alojamento, justificativa, a.UserID))
	}
	reg(service.SyncEntity{
		Name: SyncRomaneio, Table: "romaneios", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in RomaneioInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			r, err := GravarRomaneio(a.Tx, a.ParentID, &a.UserID, in, a.ID, &a.OpID, a.Exists)
			if err != nil || a.Exists {
				return paraRejeicao(a, err)
			}
			// D132: no 1o romaneio, avisa que a ficha segue no caminhao.
			aviso, err := AvisoFichaPrimeiroRomaneio(a.Tx, a.ParentID, r.ID)
			if err != nil {
				return err
			}
			if aviso != nil && avisoRomaneioSync != nil {
				lote, msg, f := a.ParentID, *aviso, avisoRomaneioSync
				a.DepoisDoCommit(func(ctx context.Context) { f(ctx, lote, msg) })
			}
			return nil
		},
	})
	reg(service.SyncEntity{
		Name: SyncTarefa, Table: "tarefas", Parent: service.SyncParentGranja, ParentColumn: "granja_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in TarefaInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			// Operador (sem Write) so conclui tarefas; criar e editar e do dono e editor.
			_, err := GravarTarefa(a.Tx, a.ParentID, &a.UserID, in, a.ID, &a.OpID, a.Exists, a.Decision.Can(authz.Write), time.Now())
			return paraRejeicao(a, err)
		},
	})
	reg(service.SyncEntity{
		Name: SyncCloro, Table: "medicoes_cloro", Parent: service.SyncParentGalpao, ParentColumn: "galpao_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in CloroInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			_, err := GravarCloro(a.Tx, a.ParentID, &a.UserID, in, a.ID, &a.OpID, a.Exists, time.Now())
			return paraRejeicao(a, err)
		},
	})
	reg(service.SyncEntity{
		Name: SyncHigienizacao, Table: "higienizacoes_caixa", Parent: service.SyncParentGalpao, ParentColumn: "galpao_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in HigienizacaoInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			_, err := GravarHigienizacao(a.Tx, a.ParentID, &a.UserID, in, a.ID, &a.OpID, a.Exists)
			return paraRejeicao(a, err)
		},
	})
	reg(service.SyncEntity{
		Name: SyncPontoPraga, Table: "pontos_controle_pragas", Parent: service.SyncParentGalpao, ParentColumn: "galpao_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in PontoInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			_, err := GravarPonto(a.Tx, a.ParentID, in, a.ID, &a.OpID, a.Exists)
			return paraRejeicao(a, err)
		},
	})
	reg(service.SyncEntity{
		Name: SyncInspecao, Table: "inspecoes_pragas", Parent: service.SyncParentGalpao, ParentColumn: "galpao_id",
		Deletable: true, Registro: true,
		Upsert: func(a *service.ApplyCtx) error {
			var in InspecaoInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			if in.PontoID == nil || *in.PontoID == uuid.Nil {
				return a.Reject("VALIDATION_ERROR", "ponto_id e obrigatorio.")
			}
			_, err := GravarInspecao(a.Tx, *in.PontoID, a.ParentID, &a.UserID, in, a.ID, &a.OpID, a.Exists, time.Now())
			return paraRejeicao(a, err)
		},
	})
}

// ── Alojamento integrado (Onda A) ───────────────────────────────────────

// Entidades do alojamento integrado no protocolo de sync (D103, D105, D106).
const (
	SyncLoteOrigem      = "lote_origem"
	SyncLoteRecebimento = "lote_recebimento"
	SyncVacinacao       = "vacinacao"
	SyncGTA             = "gta"
)

// exigirEscrita: as entidades do alojamento sao de quem escreve no lote
// (dono, editor, tecnico com gestao), nao do operador.
func exigirEscrita(a *service.ApplyCtx) error {
	if !a.Decision.Can(authz.Write) {
		return a.Reject("FORBIDDEN", "Voce nao tem permissao para alterar este registro.")
	}
	return nil
}

func registrarSyncAlojamento(reg func(service.SyncEntity)) {
	// Edicao do lote pelo sync mantem a formacao derivada das origens (D103).
	service.HookFormacaoLote = func(tx *gorm.DB, loteID uuid.UUID) error {
		_, err := RecalcularFormacao(tx, loteID)
		return err
	}
	recalcular := func(a *service.ApplyCtx) error {
		if err := exigirEscrita(a); err != nil {
			return err
		}
		_, err := RecalcularFormacao(a.Tx, a.ParentID)
		return paraRejeicao(a, err)
	}
	reg(service.SyncEntity{
		Name: SyncLoteOrigem, Table: "lote_origens", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true, AfterDelete: recalcular,
		Upsert: func(a *service.ApplyCtx) error {
			if err := exigirEscrita(a); err != nil {
				return err
			}
			var in OrigemInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			_, err := GravarOrigem(a.Tx, a.ParentID, in, a.ID, &a.OpID, a.Exists)
			return paraRejeicao(a, err)
		},
	})
	reg(service.SyncEntity{
		Name: SyncLoteRecebimento, Table: "lote_recebimentos", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true, AfterDelete: recalcular,
		Upsert: func(a *service.ApplyCtx) error {
			if err := exigirEscrita(a); err != nil {
				return err
			}
			var in RecebimentoInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			r, err := GravarRecebimento(a.Tx, a.ParentID, &a.UserID, in, a.ID, &a.OpID, a.Exists)
			if err != nil {
				return paraRejeicao(a, err)
			}
			if r.ID != a.ID {
				a.ResultID = r.ID // outro aparelho ja registrou o recebimento deste lote
			}
			return nil
		},
	})
	reg(service.SyncEntity{
		Name: SyncVacinacao, Table: "vacinacoes", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable:   true,
		AfterDelete: func(a *service.ApplyCtx) error { return exigirEscrita(a) },
		Upsert: func(a *service.ApplyCtx) error {
			if err := exigirEscrita(a); err != nil {
				return err
			}
			var in dto.CreateVacinacaoRequest
			if err := a.Decode(&in); err != nil {
				return err
			}
			data, err := parseData("data", in.Data)
			if err != nil {
				return paraRejeicao(a, err)
			}
			opID := a.OpID
			v := model.Vacinacao{ID: a.ID, LoteID: a.ParentID, Data: data, Vacina: strings.TrimSpace(in.Vacina),
				LoteProduto: in.LoteProduto, ViaAdministracao: in.ViaAdministracao, Responsavel: in.Responsavel,
				Observacao: in.Observacao, Local: in.Local, LoteOrigemID: in.LoteOrigemID, Dose: in.Dose,
				Fabricante: in.Fabricante, TipoProduto: in.TipoProduto, OpID: &opID}
			if err := sanidade.GravarVacinacao(a.Tx, &v, a.Exists); err != nil {
				return sanidadeParaRejeicao(a, err)
			}
			if !a.Exists {
				a.Event(a.ParentID, "vacinacao", sanidade.EventoVacinacao(&v))
			}
			return nil
		},
	})
	reg(service.SyncEntity{
		Name: SyncGTA, Table: "gtas", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable:   true,
		AfterDelete: func(a *service.ApplyCtx) error { return exigirEscrita(a) },
		Upsert: func(a *service.ApplyCtx) error {
			if err := exigirEscrita(a); err != nil {
				return err
			}
			var in sanidade.GTAInput
			if err := a.Decode(&in); err != nil {
				return err
			}
			g, just, err := sanidade.GravarGTA(a.Tx, a.Lote, a.UserID, in, a.ID, &a.OpID, a.Exists, sanidade.Hoje(time.Now()))
			if err != nil {
				return sanidadeParaRejeicao(a, err)
			}
			if !a.Exists {
				a.Event(a.ParentID, "gta", sanidade.EventoGTA(g, just))
			}
			return nil
		},
	})
}

// sanidadeParaRejeicao converte os erros de regra da sanidade em recusa do sync.
func sanidadeParaRejeicao(a *service.ApplyCtx, err error) error {
	var ve *sanidade.ValidacaoError
	var ce *sanidade.CarenciaError
	switch {
	case errors.As(err, &ve):
		return a.Reject("VALIDATION_ERROR", ve.Mensagem)
	case errors.As(err, &ce):
		return a.Reject("LOTE_EM_CARENCIA", "O lote tem medicamento em carência na data de abate. Informe uma justificativa.")
	case errors.Is(err, sanidade.ErrQuantidadeExcede):
		return a.Reject("VALIDATION_ERROR", "A quantidade supera as aves vivas do lote.")
	}
	return err
}
