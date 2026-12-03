package dto

import (
	"math"
	"net/http"
	"reflect"
	"strconv"

	"github.com/gin-gonic/gin"
)

// ─── Sucesso ────────────────────────────────────────────────────────────────

// SuccessResponse representa a resposta padrao de sucesso da API.
// O campo "success" e mantido por compatibilidade com o cliente Flutter atual.
type SuccessResponse struct {
	Success bool            `json:"success"`
	Data    interface{}     `json:"data"`
	Meta    *PaginationMeta `json:"meta,omitempty"`
}

// PaginationMeta segue a convencao comum: {"page", "page_size", "total"}.
// per_page e total_pages sao aliases mantidos para o cliente atual.
type PaginationMeta struct {
	Page       int   `json:"page"`
	PageSize   int   `json:"page_size"`
	Total      int64 `json:"total"`
	PerPage    int   `json:"per_page"`
	TotalPages int   `json:"total_pages"`
}

// NewPaginationMeta cria uma nova instancia de PaginationMeta.
func NewPaginationMeta(page, pageSize int, total int64) *PaginationMeta {
	totalPages := 1
	if pageSize > 0 {
		totalPages = int(math.Ceil(float64(total) / float64(pageSize)))
	}
	if totalPages < 1 {
		totalPages = 1
	}
	return &PaginationMeta{Page: page, PageSize: pageSize, Total: total, PerPage: pageSize, TotalPages: totalPages}
}

// RespondSuccess envia uma resposta de sucesso sem paginacao.
func RespondSuccess(c *gin.Context, statusCode int, data interface{}) {
	c.JSON(statusCode, SuccessResponse{Success: true, Data: data})
}

// RespondSuccessWithPagination envia uma resposta de sucesso com metadados de paginacao.
// Listas nil viram [] (GO-016).
func RespondSuccessWithPagination(c *gin.Context, data interface{}, meta *PaginationMeta) {
	if data == nil || isNilSlice(data) {
		data = []interface{}{}
	}
	c.JSON(http.StatusOK, SuccessResponse{Success: true, Data: data, Meta: meta})
}

// ─── Erro (helper padrao, secao 2 do prompt de execucao) ────────────────────
//
// Formato: {"error": {"code": "SNAKE_CASE", "message": "texto pt-BR", "details": {...}}}

// ErrorDetail representa o erro de validacao de um campo.
type ErrorDetail struct {
	Field   string `json:"field"`
	Message string `json:"message"`
}

// ErrorBody representa o corpo do erro na resposta.
type ErrorBody struct {
	Code    string                 `json:"code"`
	Message string                 `json:"message"`
	Details map[string]interface{} `json:"details,omitempty"`
}

// ErrorResponse representa a resposta padrao de erro da API.
type ErrorResponse struct {
	Error ErrorBody `json:"error"`
}

// Codigos de erro comuns.
const (
	CodeBadRequest      = "BAD_REQUEST"
	CodeValidation      = "VALIDATION_ERROR"
	CodeUnauthorized    = "UNAUTHORIZED"
	CodeTokenInvalid    = "TOKEN_INVALID"
	CodeTokenExpired    = "TOKEN_EXPIRED"
	CodeForbidden       = "FORBIDDEN"
	CodeNotFound        = "NOT_FOUND"
	CodeConflict        = "CONFLICT"
	CodeRateLimited     = "RATE_LIMIT_EXCEEDED"
	CodePayloadTooLarge = "PAYLOAD_TOO_LARGE"
	CodeInternal        = "INTERNAL_ERROR"
	CodeUnavailable     = "SERVICE_UNAVAILABLE"
)

// NewError monta o corpo padrao de erro.
func NewError(code, message string, details map[string]interface{}) ErrorResponse {
	return ErrorResponse{Error: ErrorBody{Code: code, Message: message, Details: details}}
}

// fieldDetails converte erros de campo em {"fields": {"campo": "mensagem"}}.
func fieldDetails(details []ErrorDetail) map[string]interface{} {
	if len(details) == 0 {
		return nil
	}
	fields := make(map[string]string, len(details))
	for _, d := range details {
		fields[d.Field] = d.Message
	}
	return map[string]interface{}{"fields": fields}
}

// RespondError envia uma resposta de erro padronizada. Detalhes de campo,
// quando informados, vao em details.fields.
func RespondError(c *gin.Context, statusCode int, code, message string, details ...ErrorDetail) {
	c.JSON(statusCode, NewError(code, message, fieldDetails(details)))
}

// RespondErrorDetails envia um erro com details arbitrario.
func RespondErrorDetails(c *gin.Context, statusCode int, code, message string, details map[string]interface{}) {
	c.JSON(statusCode, NewError(code, message, details))
}

// AbortError responde o erro e interrompe a cadeia de middlewares.
func AbortError(c *gin.Context, statusCode int, code, message string) {
	c.AbortWithStatusJSON(statusCode, NewError(code, message, nil))
}

// RespondValidationError envia uma resposta de erro de validacao (422).
func RespondValidationError(c *gin.Context, details []ErrorDetail) {
	RespondError(c, http.StatusUnprocessableEntity, CodeValidation, "Erro de validacao nos dados enviados.", details...)
}

// RespondNotFound envia uma resposta 404.
func RespondNotFound(c *gin.Context, message string) {
	RespondError(c, http.StatusNotFound, CodeNotFound, message)
}

// RespondUnauthorized envia uma resposta 401.
func RespondUnauthorized(c *gin.Context, message string) {
	RespondError(c, http.StatusUnauthorized, CodeUnauthorized, message)
}

// RespondForbidden envia uma resposta 403.
func RespondForbidden(c *gin.Context, message string) {
	RespondError(c, http.StatusForbidden, CodeForbidden, message)
}

// RespondInternalError envia uma resposta 500.
func RespondInternalError(c *gin.Context, message string) {
	RespondError(c, http.StatusInternalServerError, CodeInternal, message)
}

// ─── Paginacao ──────────────────────────────────────────────────────────────

// MaxPageSize e o teto de itens por pagina.
const MaxPageSize = 100

// ParsePagination le ?page= e ?page_size= (ou o alias legado ?per_page=).
// Valores invalidos caem no padrao; page_size e limitado a MaxPageSize (GO-023).
func ParsePagination(c *gin.Context) (page int, pageSize int) {
	page = 1
	pageSize = 20

	if p, err := strconv.Atoi(c.Query("page")); err == nil && p > 0 && p <= 1_000_000 {
		page = p
	}
	raw := c.Query("page_size")
	if raw == "" {
		raw = c.Query("per_page")
	}
	if ps, err := strconv.Atoi(raw); err == nil && ps > 0 {
		pageSize = ps
		if pageSize > MaxPageSize {
			pageSize = MaxPageSize
		}
	}
	return
}

// Offset calcula o offset para paginacao.
func Offset(page, pageSize int) int {
	return (page - 1) * pageSize
}

func isNilSlice(v interface{}) bool {
	rv := reflect.ValueOf(v)
	return rv.Kind() == reflect.Slice && rv.IsNil()
}
