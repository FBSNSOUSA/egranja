package service_test

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/repository"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
)

// MET-004 / REQ-009: o job de clima grava os alertas da especificacao e
// notifica cada um uma unica vez; com a API fora do ar, nada e inventado.
func TestClimaJob_GravaAlertaENotificaUmaVez(t *testing.T) {
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)

	hoje := time.Now().In(service.LocalBR())
	amanha := hoje.AddDate(0, 0, 1).Format("2006-01-02")
	fora := false
	om := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if fora {
			http.Error(w, "x", http.StatusServiceUnavailable)
			return
		}
		fmt.Fprintf(w, `{"latitude":-23,"longitude":-47,"hourly":{"time":[],"temperature_2m":[]},
		  "daily":{"time":[%q,%q],"temperature_2m_max":[30,38.5],"temperature_2m_min":[18,22],"precipitation_sum":[0,0],"wind_speed_10m_max":[10,10]}}`,
			hoje.Format("2006-01-02"), amanha)
	}))
	defer om.Close()

	log := logging.Discard()
	notif := notificacao.NewService(db, notificacao.Options{Logger: log, Sync: true})
	job := &service.ClimaJob{DB: db, Clima: service.NewClimaService(repository.NewClimaRepository(db), om.URL, log), Notif: notif, Logger: log}
	require.NoError(t, job.Run(context.Background()))

	var alertas []struct {
		GranjaID string
		Tipo     string
	}
	db.Raw("SELECT granja_id, tipo FROM clima_alertas").Scan(&alertas)
	require.NotEmpty(t, alertas)
	for _, a := range alertas {
		assert.Equal(t, "temperatura_alta", a.Tipo)
	}
	contar := func() int64 {
		var n int64
		db.Raw("SELECT count(*) FROM notificacoes WHERE tipo = 'alerta_clima' AND usuario_id = ?", res.Usuarios[seed.Produtor1.Email]).Scan(&n)
		return n
	}
	require.EqualValues(t, 1, contar(), "dono da granja A notificado")
	var tec int64
	db.Raw("SELECT count(*) FROM notificacoes WHERE tipo = 'alerta_clima' AND usuario_id = ?", res.Usuarios[seed.Tecnico.Email]).Scan(&tec)
	assert.EqualValues(t, 1, tec, "tecnico vinculado notificado")

	// Segunda execucao: sem notificacao repetida.
	require.NoError(t, job.Run(context.Background()))
	assert.EqualValues(t, 1, contar())

	// Previsao salva como historico da granja.
	var prev int64
	db.Raw("SELECT count(*) FROM previsoes_tempo WHERE granja_id = ?", res.GranjaA).Scan(&prev)
	assert.EqualValues(t, 2, prev)

	// API fora e cache novo: nenhum alerta a partir de dado inexistente.
	fora = true
	job2 := &service.ClimaJob{DB: db, Clima: service.NewClimaService(nil, om.URL, log), Notif: notif, Logger: log}
	require.NoError(t, job2.Run(context.Background()))
	assert.EqualValues(t, 1, contar())
}
