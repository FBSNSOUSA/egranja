// Package operacional implementa as lacunas do benchmark (P3-D): agua (cloro e
// higienizacao), pragas, simulador, tarefas, terminal, caixa, NF-e, ciclo do
// galpao, romaneio e registro por voz.
//
// Fica num pacote proprio para nao inflar service/handler/repository (que sao
// de outros pacotes) e para que as entidades de campo se registrem no sync
// pelo Registrar, sem ciclo de importacao com internal/service.
package operacional

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/middleware"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/go-playground/validator/v10"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Notificador entrega avisos (o server liga ao notificacao.Service).
type Notificador interface {
	NotificarGranja(ctx context.Context, granjaID uuid.UUID, titulo, corpo, rota string)
}

// API agrupa as dependencias dos handlers do pacote.
type API struct {
	DB    *gorm.DB
	Az    *authz.Authorizer
	Log   *slog.Logger
	Now   func() time.Time
	Notif Notificador
	// Indicadores e o servico oficial de dominio (P2-A), reutilizado pelo simulador.
	Indicadores *service.IndicadoresService
	// Tokens emite o token curto do terminal (L7).
	Tokens *auth.TokenManager
	// IA (roteador de provedores) e Consent atendem o registro por voz (I3).
	IA      VozIA
	Consent consentimento.Consulta
	// Midias guarda a foto de anotacao como evidencia pendente (D101); nil = sem evidencia.
	Midias MidiasDocumento
	// Chat leva ao vivo o card da visita tecnica (D128); nil = so grava.
	Chat PublicadorChat
}

// New cria a API.
func New(db *gorm.DB, az *authz.Authorizer, log *slog.Logger) *API {
	return &API{DB: db, Az: az, Log: log, Now: time.Now}
}

var validate = validator.New()

// erroNegocio e uma recusa de regra com codigo da API.
type erroNegocio struct {
	Status  int
	Code    string
	Message string
	Details map[string]interface{}
}

func (e *erroNegocio) Error() string { return e.Code + ": " + e.Message }

func negocio(status int, code, msg string) *erroNegocio {
	return &erroNegocio{Status: status, Code: code, Message: msg}
}

func invalido(msg string) *erroNegocio {
	return negocio(http.StatusUnprocessableEntity, dto.CodeValidation, msg)
}

// responderErro traduz erros do service para o formato padrao.
func (a *API) responderErro(c *gin.Context, err error) {
	var en *erroNegocio
	if errors.As(err, &en) {
		dto.RespondErrorDetails(c, en.Status, en.Code, en.Message, en.Details)
		return
	}
	a.Log.Error("erro no modulo operacional", slog.String("rota", c.FullPath()), slog.Any("error", err))
	dto.RespondInternalError(c, "Erro interno ao processar a solicitação.")
}

// bind le o JSON e valida as tags `validate`. Em falha responde 400/422 e devolve false.
func bind(c *gin.Context, dst interface{}) bool {
	if err := c.ShouldBindJSON(dst); err != nil {
		dto.RespondErrorDetails(c, http.StatusBadRequest, dto.CodeBadRequest, "Corpo da requisição inválido.", nil)
		return false
	}
	if err := validate.Struct(dst); err != nil {
		details := map[string]interface{}{}
		var ve validator.ValidationErrors
		if errors.As(err, &ve) {
			for _, fe := range ve {
				details[fe.Field()] = fe.Tag()
			}
		}
		dto.RespondErrorDetails(c, http.StatusUnprocessableEntity, dto.CodeValidation, "Dados inválidos.", details)
		return false
	}
	return true
}

func usuario(c *gin.Context) uuid.UUID {
	id, _ := middleware.GetUserIDFromContext(c)
	return id
}

const layoutData = "2006-01-02"

// parseData le AAAA-MM-DD.
func parseData(campo, s string) (time.Time, error) {
	t, err := time.Parse(layoutData, s)
	if err != nil {
		return time.Time{}, invalido(fmt.Sprintf("%s deve estar no formato AAAA-MM-DD.", campo))
	}
	return t, nil
}

// diaUTC trunca para o inicio do dia UTC.
func diaUTC(t time.Time) time.Time {
	y, m, d := t.UTC().Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
}

// idOuNovo usa o UUID gerado no cliente (offline) ou cria um.
func idOuNovo(id *uuid.UUID) uuid.UUID {
	if id != nil && *id != uuid.Nil {
		return *id
	}
	return uuid.New()
}

func paginar(c *gin.Context) (page, size, offset int) {
	page, size = dto.ParsePagination(c)
	return page, size, dto.Offset(page, size)
}

func respostaLista(c *gin.Context, itens interface{}, page, size int, total int64) {
	dto.RespondSuccessWithPagination(c, itens, dto.NewPaginationMeta(page, size, total))
}
