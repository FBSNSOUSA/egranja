package operacional

import (
	"errors"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/google/uuid"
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
			_, err := GravarRomaneio(a.Tx, a.ParentID, &a.UserID, in, a.ID, &a.OpID, a.Exists)
			return paraRejeicao(a, err)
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
