package database_test

import (
	"sync"
	"testing"

	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"gorm.io/gorm/schema"
)

// todosModels lista todos os models persistidos.
var todosModels = []interface{}{
	&model.Usuario{}, &model.TecnicoProdutor{}, &model.Granja{}, &model.GranjaColaborador{},
	&model.Galpao{}, &model.Lote{}, &model.Pesagem{}, &model.PesagemItem{}, &model.Mortalidade{},
	&model.TipoRacao{}, &model.FeedReceipt{}, &model.FeedConsumption{}, &model.WaterConsumption{},
	&model.RegistroAmbiental{}, &model.Checklist{}, &model.Mensagem{}, &model.WhatsappRecipient{},
	&model.WhatsappSendHistory{}, &model.WhatsappOutbox{},&model.BenchmarkLinhagem{}, &model.Vacinacao{}, &model.Medicamento{},
	&model.Visitante{}, &model.CustoLote{}, &model.Remuneracao{}, &model.IotReading{},
	&model.RastreabilidadeChain{}, &model.IAInteracao{}, &model.PrevisaoTempo{}, &model.RefreshToken{},
	&model.Midia{}, &model.Notificacao{}, &model.NotificacaoPreferencia{}, &model.NtfyAssinatura{},
	&model.IoTGateway{}, &model.IoTSensor{}, &model.IoTAlerta{}, &model.ClimaAlerta{},
	&model.LoteFechamento{}, &model.AlertaRegistro{}, // P2-A
}

func TestExpectedVersion(t *testing.T) {
	v, err := database.ExpectedVersion()
	require.NoError(t, err)
	assert.GreaterOrEqual(t, v, uint(2))
	assert.GreaterOrEqual(t, v, uint(1000), "contas e cobranca (001000) aplicada")
	// Cada pacote usa a sua faixa (prompts/execucao-ondas.md secao 3); a
	// ultima registrada e 001100-001199 (alojamento integrado, Onda A).
	assert.Less(t, v, uint(1200), "migration fora das faixas dos pacotes")
}

// DB-001 / DB-002: todo campo de todo model existe no banco criado pelas
// migrations, e campo "not null" no model e NOT NULL no banco.
func TestSchemaCombinaComModels(t *testing.T) {
	db, _ := testutil.NewDB(t)

	type col struct {
		Table, Column, IsNullable string
	}
	var cols []col
	require.NoError(t, db.Raw(`SELECT table_name AS "table", column_name AS "column", is_nullable
	                             FROM information_schema.columns WHERE table_schema = 'public'`).Scan(&cols).Error)
	byTable := map[string]map[string]string{}
	for _, c := range cols {
		if byTable[c.Table] == nil {
			byTable[c.Table] = map[string]string{}
		}
		byTable[c.Table][c.Column] = c.IsNullable
	}

	cache := &sync.Map{}
	for _, m := range todosModels {
		s, err := schema.Parse(m, cache, db.NamingStrategy)
		require.NoError(t, err)
		tcols, ok := byTable[s.Table]
		if !assert.True(t, ok, "tabela %s nao existe no banco", s.Table) {
			continue
		}
		for _, f := range s.Fields {
			if f.DBName == "" {
				continue
			}
			nullable, ok := tcols[f.DBName]
			if !assert.True(t, ok, "coluna %s.%s (model %s) nao existe no banco", s.Table, f.DBName, s.Name) {
				continue
			}
			if f.NotNull || f.PrimaryKey {
				assert.Equal(t, "NO", nullable, "coluna %s.%s e not null no model, mas aceita NULL no banco", s.Table, f.DBName)
			}
		}
	}
}

// As migrations sobem, descem por completo e sobem de novo (down valido).
func TestMigrationsUpDownUp(t *testing.T) {
	_, url := testutil.NewDB(t) // ja aplicou "up"

	v, dirty, err := database.MigrateVersion(url)
	require.NoError(t, err)
	exp, _ := database.ExpectedVersion()
	assert.Equal(t, exp, v)
	assert.False(t, dirty)

	require.NoError(t, database.MigrateDown(url, 0))
	v, _, err = database.MigrateVersion(url)
	require.NoError(t, err)
	assert.Equal(t, uint(0), v)

	require.NoError(t, database.MigrateUp(url))
	require.NoError(t, database.MigrateUp(url), "up idempotente")
	v, _, _ = database.MigrateVersion(url)
	assert.Equal(t, exp, v)
}

// D14 / SEC-005 / DB-003: as migrations nao criam nenhum usuario.
func TestMigrationsNaoCriamUsuarios(t *testing.T) {
	db, _ := testutil.NewDB(t)
	var n int64
	require.NoError(t, db.Model(&model.Usuario{}).Count(&n).Error)
	assert.Zero(t, n)

	var racoes, bench int64
	db.Model(&model.TipoRacao{}).Count(&racoes)
	db.Model(&model.BenchmarkLinhagem{}).Count(&bench)
	assert.Equal(t, int64(4), racoes, "dados de referencia continuam nas migrations")
	assert.Equal(t, int64(16), bench)
}

// DB-011: restricoes de dominio no banco.
func TestRestricoesDeDominio(t *testing.T) {
	db, _ := testutil.NewDB(t)
	exec := func(sql string, args ...interface{}) error { return db.Exec(sql, args...).Error }

	require.NoError(t, exec(`INSERT INTO usuarios (id, login, password_digest, tipo) VALUES
		('00000000-0000-0000-0000-000000000001','a@x.com','x','produtor')`))
	assert.Error(t, exec(`INSERT INTO usuarios (login, password_digest) VALUES ('A@X.COM','x')`), "login unico sem caixa")
	assert.Error(t, exec(`INSERT INTO usuarios (login, password_digest, tipo) VALUES ('b@x.com','x','root')`), "tipo invalido")
	require.NoError(t, exec(`INSERT INTO usuarios (login, password_digest, email) VALUES ('c@x.com','x',''),('d@x.com','x','')`),
		"e-mail vazio nao conflita")

	require.NoError(t, exec(`INSERT INTO granjas (id, usuario_id, nome) VALUES
		('00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-000000000001','G')`))
	assert.Error(t, exec(`INSERT INTO galpaos (usuario_id, nome) VALUES ('00000000-0000-0000-0000-000000000001','sem granja')`),
		"galpao exige granja")
	require.NoError(t, exec(`INSERT INTO galpaos (id, usuario_id, granja_id, nome) VALUES
		('00000000-0000-0000-0000-0000000000b1','00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000a1','G1')`))
	assert.Error(t, exec(`INSERT INTO lotes (usuario_id, galpao_id, data_alojamento, data_prevista_abate, quantidade, tipo)
		VALUES ('00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000b1','2026-01-10','2026-01-01',100,'Misto')`),
		"abate antes do alojamento")
	require.NoError(t, exec(`INSERT INTO lotes (id, usuario_id, galpao_id, data_alojamento, data_prevista_abate, quantidade, tipo)
		VALUES ('00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000b1','2026-01-01','2026-02-12',100,'Misto')`))
	assert.Error(t, exec(`UPDATE lotes SET aves_entregues = 101 WHERE id = '00000000-0000-0000-0000-0000000000c1'`),
		"aves entregues acima do alojado")
	assert.Error(t, exec(`INSERT INTO custos_lote (lote_id, categoria, valor) VALUES ('00000000-0000-0000-0000-0000000000c1','energia',-1)`),
		"custo negativo")

	require.NoError(t, exec(`INSERT INTO previsoes_tempo (granja_id, data) VALUES ('00000000-0000-0000-0000-0000000000a1','2026-01-01')`))
	assert.Error(t, exec(`INSERT INTO previsoes_tempo (granja_id, data) VALUES ('00000000-0000-0000-0000-0000000000a1','2026-01-01')`),
		"previsao unica por granja e dia")

	// DB-005: apagar destinatario com historico nao falha (CASCADE).
	require.NoError(t, exec(`INSERT INTO whatsapp_recipients (id, lote_id, numero) VALUES
		('00000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000c1','5549999999999')`))
	require.NoError(t, exec(`INSERT INTO whatsapp_send_histories (whatsapp_recipient_id, mensagem, status, tipo_envio)
		VALUES ('00000000-0000-0000-0000-0000000000d1','oi','enviado','pesagem')`))
	assert.NoError(t, exec(`DELETE FROM whatsapp_recipients WHERE id = '00000000-0000-0000-0000-0000000000d1'`))

	// DB-007: datas e horas em timestamptz.
	var semFuso int64
	require.NoError(t, db.Raw(`SELECT count(*) FROM information_schema.columns
		WHERE table_schema='public' AND data_type = 'timestamp without time zone'`).Scan(&semFuso).Error)
	assert.Zero(t, semFuso, "nenhuma coluna timestamp sem fuso")
}
