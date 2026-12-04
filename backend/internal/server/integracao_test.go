package server

import (
	"context"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// Alertas zootecnicos (P2-A) viram notificacao (P2-C) uma unica vez; o
// critico chega tambem ao tecnico vinculado.
func TestJobAlertasNotifica(t *testing.T) {
	e := newEnv(t)
	jobs := e.srv.jobsIntegracao()
	require.Len(t, jobs, 1)
	job := jobs[0]

	// Pico de mortalidade hoje (fuso da granja): alerta CRITICA.
	lote := e.seed.LoteAtivoA
	hoje := time.Now().In(time.FixedZone("BRT", -3*3600)).Format("2006-01-02")
	require.NoError(t, e.db.Exec(`INSERT INTO mortalidades (lote_id, data, quantidade, causa)
		SELECT id, ?::date, (quantidade / 50), 'Indefinida' FROM lotes WHERE id = ?`, hoje, lote).Error)

	require.NoError(t, job.Run(context.Background()))
	criticos := e.count(`SELECT count(*) FROM alertas WHERE lote_id = ? AND status = 'ativo' AND prioridade = 'CRITICA'`, lote)
	require.Positive(t, criticos)
	assert.Zero(t, e.count(`SELECT count(*) FROM alertas WHERE status = 'ativo' AND notificado_em IS NULL`))

	produtor, tecnico := e.seed.Usuarios[seed.Produtor1.Email], e.seed.Usuarios[seed.Tecnico.Email]
	notifs := func(u interface{}) int64 {
		return e.count(`SELECT count(*) FROM notificacoes WHERE usuario_id = ? AND tipo = 'alerta_zootecnico'`, u)
	}
	nProd, nTec := notifs(produtor), notifs(tecnico)
	assert.Positive(t, nProd)
	assert.GreaterOrEqual(t, nTec, criticos, "critico vai ao tecnico vinculado")

	// Segunda execucao nao repete.
	require.NoError(t, job.Run(context.Background()))
	assert.Equal(t, nProd, notifs(produtor))
	assert.Equal(t, nTec, notifs(tecnico))
}

// Alertas operacionais da IA e do WhatsApp (P2-D) chegam aos admins pela
// central de notificacoes (P2-C).
func TestNotificadorAdmins(t *testing.T) {
	e := newEnv(t)
	n := notificadorAdmins{db: e.db, notif: e.srv.Notificacoes, tipo: notificacao.TipoIA, logger: logging.Discard()}
	n.NotificarAdmins(context.Background(), "Custo de IA estourado", "Provedor X passou do limite mensal.")
	admin, produtor := e.seed.Usuarios[seed.Admin.Email], e.seed.Usuarios[seed.Produtor1.Email]
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM notificacoes WHERE usuario_id = ? AND tipo = 'ia'`, admin))
	assert.Zero(t, e.count(`SELECT count(*) FROM notificacoes WHERE usuario_id = ? AND tipo = 'ia'`, produtor))
}

// Retencao do log do sync (P2-B): sync_ops e sync_conflicts com mais de 90 dias.
func TestRetencaoSync(t *testing.T) {
	e := newEnv(t)
	u := e.seed.Usuarios[seed.Produtor1.Email]
	velho, novo := time.Now().AddDate(0, 0, -91), time.Now().AddDate(0, 0, -10)
	for _, ts := range []time.Time{velho, novo} {
		require.NoError(t, e.db.Exec(`INSERT INTO sync_ops (op_id, usuario_id, entity, entity_id, action, received_at)
			VALUES (gen_random_uuid(), ?, 'mortalidade', gen_random_uuid(), 'upsert', ?)`, u, ts).Error)
		require.NoError(t, e.db.Exec(`INSERT INTO sync_conflicts (op_id, usuario_id, entity, entity_id, server_version, resolution, overwritten, created_at)
			VALUES (gen_random_uuid(), ?, 'mortalidade', gen_random_uuid(), now(), 'lww', '{}', ?)`, u, ts).Error)
	}
	e.srv.Retencao().Executar(context.Background(), time.Now())
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM sync_ops WHERE usuario_id = ?`, u))
	assert.EqualValues(t, 1, e.count(`SELECT count(*) FROM sync_conflicts WHERE usuario_id = ?`, u))
	assert.Zero(t, e.count(`SELECT count(*) FROM sync_ops WHERE received_at < now() - interval '90 days'`))
}
