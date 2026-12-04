package service_test

import (
	"context"
	"fmt"
	"os"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/FBSNSOUSA/egranja/backend/internal/testutil"
	mqtt "github.com/eclipse/paho.mqtt.golang"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
	"golang.org/x/crypto/bcrypt"
)

// Integracao com o Mosquitto real (plugin dynamic-security) e o Postgres real.
// Variaveis: MQTT_TEST_URL (tcp://host:1883), MQTT_TEST_USER, MQTT_TEST_PASSWORD
// (usuario admin do dynsec, o mesmo do backend) e TEST_DATABASE_URL.
func TestMQTT_GatewayDinamicoPublicaELeituraEGravada(t *testing.T) {
	url := os.Getenv("MQTT_TEST_URL")
	if url == "" {
		t.Skip("MQTT_TEST_URL nao definido: integracao com o Mosquitto pulada")
	}
	db, _ := testutil.NewDB(t)
	res, err := seed.Run(context.Background(), db, seed.Options{BcryptCost: bcrypt.MinCost})
	require.NoError(t, err)

	log := logging.Discard()
	iot := service.NewIoTService(db, nil, nil, nil, log)
	prefix := "egrtest" + uuid.NewString()[:6] + "/"
	m := service.NewMQTTService(service.MQTTConfig{
		BrokerURL: url, Username: os.Getenv("MQTT_TEST_USER"), Password: os.Getenv("MQTT_TEST_PASSWORD"), TopicPrefix: prefix,
	}, iot, log)
	defer m.Close()
	iot.SetProvisioner(m)
	require.Eventually(t, m.IsAvailable, 15*time.Second, 100*time.Millisecond, "backend nao conectou ao broker")
	time.Sleep(300 * time.Millisecond) // assinaturas

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cred, err := iot.CriarGateway(ctx, res.GalpaoA1, "Gateway teste", res.Usuarios[seed.Produtor1.Email], prefix)
	require.NoError(t, err)
	require.NotEmpty(t, cred.MQTTUsuario, "gateway sem credencial MQTT")
	t.Cleanup(func() { _ = m.RemoverGateway(context.Background(), cred.MQTTUsuario) })

	conectar := func(user, pass string) (mqtt.Client, error) {
		opts := mqtt.NewClientOptions().AddBroker(url).SetClientID("gw-test-" + uuid.NewString()[:8]).
			SetUsername(user).SetPassword(pass).SetConnectTimeout(5 * time.Second)
		c := mqtt.NewClient(opts)
		tok := c.Connect()
		tok.WaitTimeout(5 * time.Second)
		return c, tok.Error()
	}
	gw, err := conectar(cred.MQTTUsuario, cred.MQTTSenha)
	require.NoError(t, err, "gateway cadastrado dinamicamente deve autenticar")

	contar := func(galpao uuid.UUID) int64 {
		var n int64
		db.Raw("SELECT count(*) FROM iot_readings WHERE galpao_id = ?", galpao).Scan(&n)
		return n
	}

	ts := time.Now().UTC().Format(time.RFC3339)
	// 1) leitura agregada no proprio galpao: gravada
	tok := gw.Publish(prefix+res.GalpaoA1.String()+"/leituras", 1, false,
		fmt.Sprintf(`{"temperatura":27.5,"umidade":61,"timestamp":%q}`, ts))
	require.True(t, tok.WaitTimeout(5*time.Second))
	require.Eventually(t, func() bool { return contar(res.GalpaoA1) == 2 }, 10*time.Second, 100*time.Millisecond)

	// 2) topico por sensor (contrato da especificacao): gravada
	gw.Publish(prefix+res.GalpaoA1.String()+"/nh3", 1, false, "12.5").WaitTimeout(5 * time.Second)
	require.Eventually(t, func() bool { return contar(res.GalpaoA1) == 3 }, 10*time.Second, 100*time.Millisecond)

	// 3) galpao de outro produtor: a ACL do broker barra (nada gravado)
	gw.Publish(prefix+res.GalpaoB1.String()+"/leituras", 1, false, `{"temperatura":40}`).WaitTimeout(5 * time.Second)
	time.Sleep(1500 * time.Millisecond)
	require.Zero(t, contar(res.GalpaoB1), "gateway publicou em galpao alheio")

	// 4) valor implausivel e descartado
	gw.Publish(prefix+res.GalpaoA1.String()+"/temperatura", 1, false, "900").WaitTimeout(5 * time.Second)
	time.Sleep(800 * time.Millisecond)
	require.EqualValues(t, 3, contar(res.GalpaoA1))
	gw.Disconnect(100)

	// 5) gateway revogado nao conecta mais
	require.NoError(t, iot.RevogarGateway(ctx, res.GalpaoA1, cred.Gateway.ID))
	_, err = conectar(cred.MQTTUsuario, cred.MQTTSenha)
	require.Error(t, err, "credencial MQTT revogada ainda conecta")
}
