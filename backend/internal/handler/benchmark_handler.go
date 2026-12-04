package handler

import (
	"net/http"
	"strconv"
	"strings"

	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/benchmark"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
)

// BenchmarkHandler gerencia os endpoints de benchmarks.
type BenchmarkHandler struct {
	logger *slog.Logger
}

// NewBenchmarkHandler cria uma nova instancia de BenchmarkHandler.
func NewBenchmarkHandler(logger *slog.Logger) *BenchmarkHandler {
	return &BenchmarkHandler{
		logger: logger,
	}
}

// BenchmarkEntryResponse representa uma entrada de benchmark na resposta.
type BenchmarkEntryResponse struct {
	Dia          int     `json:"dia"`
	PesoG        float64 `json:"peso_g"`
	GPDG         float64 `json:"gpd_g"`
	ConsumoAcumG float64 `json:"consumo_acum_g"`
	CA           float64 `json:"ca"`
}

// BenchmarkResponse e a curva de referencia com a origem dos dados (D23).
type BenchmarkResponse struct {
	Linhagem string                   `json:"linhagem"`
	Sexo     string                   `json:"sexo"`
	Rotulo   string                   `json:"rotulo"`
	Fonte    string                   `json:"fonte"`
	Status   string                   `json:"status"`
	Pontos   []BenchmarkEntryResponse `json:"pontos"`
	Diario   []benchmark.PontoDiario  `json:"diario"`
}

// Get godoc
// @Summary      Curva de referencia da linhagem
// @Description  Pontos semanais da tabela e curva diaria interpolada (geometrica, D23) ate ?ate_dia= (padrao 49, maximo 56).
// @Tags         benchmarks
// @Produce      json
// @Security     BearerAuth
// @Param        linhagem path string true "Nome da linhagem (ex: Cobb 500, Ross 308)"
// @Param        ate_dia query int false "Ultimo dia da curva diaria" default(49)
// @Success      200 {object} dto.SuccessResponse{data=BenchmarkResponse}
// @Failure      404 {object} dto.ErrorResponse
// @Router       /benchmarks/{linhagem} [get]
func (h *BenchmarkHandler) Get(c *gin.Context) {
	curva := benchmark.GetCurva(c.Param("linhagem"), c.Query("sexo"))
	if curva == nil {
		dto.RespondErrorDetails(c, http.StatusNotFound, dto.CodeNotFound,
			"Linhagem sem curva de referencia. Disponiveis: "+strings.Join(benchmark.ListLinhagens(), ", "),
			map[string]interface{}{"linhagens": benchmark.ListLinhagens()})
		return
	}

	ateDia := 49
	if v, err := strconv.Atoi(c.Query("ate_dia")); err == nil && v >= 0 {
		ateDia = v
	}

	resp := BenchmarkResponse{
		Linhagem: curva.Linhagem, Sexo: curva.Sexo, Rotulo: curva.Rotulo,
		Fonte: curva.Fonte, Status: curva.Status,
		Diario: benchmark.CurvaDiaria(curva.Linhagem, ateDia),
	}
	for _, e := range curva.Pontos {
		resp.Pontos = append(resp.Pontos, BenchmarkEntryResponse{
			Dia: e.Dia, PesoG: e.PesoG, GPDG: e.GPDG, ConsumoAcumG: e.ConsumoAcumG, CA: e.CA,
		})
	}
	dto.RespondSuccess(c, http.StatusOK, resp)
}
