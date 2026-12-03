package dto

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/gin-gonic/gin"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func ctxWithQuery(q string) (*gin.Context, *httptest.ResponseRecorder) {
	gin.SetMode(gin.TestMode)
	w := httptest.NewRecorder()
	c, _ := gin.CreateTestContext(w)
	c.Request = httptest.NewRequest(http.MethodGet, "/x?"+q, nil)
	return c, w
}

func TestParsePagination(t *testing.T) {
	cases := []struct {
		q          string
		page, size int
	}{
		{"", 1, 20},
		{"page=3&page_size=50", 3, 50},
		{"page=2&per_page=10", 2, 10},        // alias legado
		{"page_size=1000", 1, MaxPageSize},   // teto (GO-023)
		{"page=-1&page_size=abc", 1, 20},     // invalidos caem no padrao
		{"page=99999999999999999999", 1, 20}, // overflow nao quebra
	}
	for _, tc := range cases {
		c, _ := ctxWithQuery(tc.q)
		p, s := ParsePagination(c)
		assert.Equal(t, tc.page, p, tc.q)
		assert.Equal(t, tc.size, s, tc.q)
	}
}

func TestRespondError_Formato(t *testing.T) {
	c, w := ctxWithQuery("")
	RespondValidationError(c, []ErrorDetail{{Field: "nome", Message: "nome e obrigatorio."}})
	assert.Equal(t, http.StatusUnprocessableEntity, w.Code)

	var body map[string]map[string]interface{}
	require.NoError(t, json.Unmarshal(w.Body.Bytes(), &body))
	e := body["error"]
	assert.Equal(t, "VALIDATION_ERROR", e["code"])
	assert.NotEmpty(t, e["message"])
	assert.Equal(t, map[string]interface{}{"fields": map[string]interface{}{"nome": "nome e obrigatorio."}}, e["details"])
	_, temSuccess := body["success"]
	assert.False(t, temSuccess)
}

func TestRespondSuccessWithPagination_ListaVazia(t *testing.T) {
	c, w := ctxWithQuery("")
	var nada []string
	RespondSuccessWithPagination(c, nada, NewPaginationMeta(1, 20, 0))
	assert.JSONEq(t, `{"success":true,"data":[],"meta":{"page":1,"page_size":20,"total":0,"per_page":20,"total_pages":1}}`, w.Body.String())
}
