package operacional

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func ptrStr(s string) *string { return &s }
func ptrInt(n int) *int       { return &n }
func ptrF(f float64) *float64 { return &f }

// D103 e D104: aves do lote = soma das alojadas - mortos na chegada.
func TestCalcularFormacao_SomaDasOrigensEMortosNaChegada(t *testing.T) {
	origens := []LoteOrigem{
		{Incubatorio: "Jacarezinho", QuantidadeProgramada: ptrInt(7000), QuantidadeAlojada: 7040, Sexo: "Femea", LinhagemCodigo: ptrStr("RO_95TM1"), Linhagem: ptrStr("Ross 308")},
		{Incubatorio: "Ipiguá", QuantidadeProgramada: ptrInt(6000), QuantidadeAlojada: 6000, Sexo: "Femea", LinhagemCodigo: ptrStr("CB_500")},
		{Incubatorio: "Sarapuí", QuantidadeAlojada: 5600, Sexo: "Femea", Linhagem: ptrStr("Ross 308")},
	}
	f := CalcularFormacao(origens, 15)
	assert.Equal(t, 3, f.Origens)
	assert.Equal(t, 13000, f.Programada)
	assert.Equal(t, 18640, f.Alojada)
	assert.Equal(t, 15, f.MortosChegada)
	assert.Equal(t, 18625, f.AvesAlojadas)
	assert.Equal(t, "Femea", f.Tipo)
	require.NotNil(t, f.Linhagem)
	assert.Equal(t, "Ross 308", *f.Linhagem, "linhagem majoritaria")

	origens = append(origens, LoteOrigem{Incubatorio: "X", QuantidadeAlojada: 100, Sexo: "Macho"})
	assert.Equal(t, "Misto", CalcularFormacao(origens, 0).Tipo, "sexos diferentes = Misto")

	vazio := CalcularFormacao(nil, 0)
	assert.Equal(t, 0, vazio.Origens)
	assert.Nil(t, vazio.Linhagem)
}

func TestLinhagemCanonica(t *testing.T) {
	casos := map[string]string{"RO_95TM1": "Ross 308", "ross 308 AP": "Ross 308", "CB500": "Cobb 500", "COBB": "Cobb 500", "HU_FLEX": "Hubbard"}
	for cod, want := range casos {
		got := LinhagemCanonica(cod)
		require.NotNil(t, got, cod)
		assert.Equal(t, want, *got, cod)
	}
	assert.Nil(t, LinhagemCanonica("XYZ"))
	assert.Nil(t, LinhagemCanonica(" "))
}

// D108: tempo de transporte, queda da pinteira e alertas (limiares a validar).
func TestCalcularRecebimento(t *testing.T) {
	carr := time.Date(2026, 12, 8, 15, 0, 0, 0, time.UTC)
	cheg := time.Date(2026, 12, 9, 2, 30, 0, 0, time.UTC)
	r := LoteRecebimento{CarregamentoEm: &carr, ChegadaEm: &cheg, TempPinteiraCarregamento: ptrF(28),
		TempPinteiraChegada: ptrF(25), TempAviario: ptrF(32), MortosChegada: 15}
	CalcularRecebimento(&r, 18640)
	assert.Equal(t, 690, *r.TempoTransporteMin)
	assert.Equal(t, 3.0, *r.QuedaPinteiraC)
	assert.ElementsMatch(t, []string{"transporte_longo", "queda_temperatura_pinteira"}, r.Alertas)

	cheg2 := carr.Add(4 * time.Hour)
	r = LoteRecebimento{CarregamentoEm: &carr, ChegadaEm: &cheg2, TempPinteiraCarregamento: ptrF(30),
		TempPinteiraChegada: ptrF(29), TempAviario: ptrF(28), MortosChegada: 200}
	CalcularRecebimento(&r, 18640)
	assert.ElementsMatch(t, []string{"aviario_frio", "mortos_chegada_alto"}, r.Alertas)

	r = LoteRecebimento{}
	CalcularRecebimento(&r, 0)
	assert.Empty(t, r.Alertas)
	assert.Nil(t, r.TempoTransporteMin)
}

func TestParseHora(t *testing.T) {
	h, err := parseHora("chegada_em", ptrStr("2026-12-09T02:30"))
	require.NoError(t, err)
	assert.Equal(t, "2026-12-09 02:30", h.Format("2006-01-02 15:04"))
	h, err = parseHora("chegada_em", ptrStr("2026-12-09T02:30:00"))
	require.NoError(t, err)
	assert.Equal(t, 2, h.Hour())
	h, err = parseHora("x", nil)
	assert.NoError(t, err)
	assert.Nil(t, h)
	_, err = parseHora("x", ptrStr("09/12 02:30"))
	assert.Error(t, err)
}
