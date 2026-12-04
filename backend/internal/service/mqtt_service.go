package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	mqtt "github.com/eclipse/paho.mqtt.golang"
	"github.com/google/uuid"
)

// Contrato de topicos (IOT-009), relativo a MQTT_TOPIC_PREFIX (padrao "egranja/"):
//
//	<prefixo><galpao_id>/leituras      payload agregado (SensorPayload)
//	<prefixo><galpao_id>/<sensor_tipo> payload numero ou {"valor":..,"timestamp":..}
//	<prefixo><galpao_id>/cmd/#         comandos do backend para o gateway
//
// Cada gateway tem um usuario MQTT proprio (plugin dynamic-security), que so
// publica em <prefixo><galpao_id>/# e so le os comandos do proprio galpao.

// dynsecTopic e o topico de controle do plugin dynamic-security do Mosquitto.
const dynsecTopic = "$CONTROL/dynamic-security/v1"

type mqttMsg struct {
	topic   string
	payload []byte
}

// MQTTService assina as leituras dos gateways e provisiona as credenciais
// de gateway no Mosquitto (dynamic-security).
type MQTTService struct {
	client      mqtt.Client
	iot         *IoTService
	logger      *slog.Logger
	topicPrefix string

	fila     chan mqttMsg
	wg       sync.WaitGroup
	dropped  atomic.Int64
	invalid  atomic.Int64
	stopOnce sync.Once
	stop     chan struct{}

	pendMu   sync.Mutex
	pendente map[string]chan dynsecResp
}

// MQTTConfig configura o servico.
type MQTTConfig struct {
	BrokerURL   string
	Username    string
	Password    string
	TopicPrefix string
	// FilaTamanho e o buffer entre o callback do paho e os workers (IOT-007).
	FilaTamanho int
	Workers     int
}

// NewMQTTService conecta ao broker (assincrono; reconecta sozinho). Sem
// BrokerURL o servico fica desligado (IOT-021).
func NewMQTTService(cfg MQTTConfig, iot *IoTService, logger *slog.Logger) *MQTTService {
	if cfg.TopicPrefix == "" {
		cfg.TopicPrefix = "egranja/"
	}
	if !strings.HasSuffix(cfg.TopicPrefix, "/") {
		cfg.TopicPrefix += "/"
	}
	if cfg.FilaTamanho <= 0 {
		cfg.FilaTamanho = 10000
	}
	if cfg.Workers <= 0 {
		cfg.Workers = 4
	}
	svc := &MQTTService{
		iot: iot, logger: logger, topicPrefix: cfg.TopicPrefix,
		fila: make(chan mqttMsg, cfg.FilaTamanho), stop: make(chan struct{}),
		pendente: map[string]chan dynsecResp{},
	}
	if cfg.BrokerURL == "" {
		logger.Warn("MQTT_BROKER_URL nao configurado: IoT por MQTT desligado (o endpoint HTTP continua ativo)")
		return svc
	}
	for i := 0; i < cfg.Workers; i++ {
		svc.wg.Add(1)
		go svc.worker()
	}
	host, _ := os.Hostname()
	opts := mqtt.NewClientOptions().
		AddBroker(cfg.BrokerURL).
		SetClientID("egranja-backend-" + host). // estavel por instancia (IOT-008)
		SetCleanSession(false).
		SetOrderMatters(false).
		SetKeepAlive(30 * time.Second).
		SetAutoReconnect(true).
		SetConnectRetry(true).
		SetConnectRetryInterval(10 * time.Second).
		SetMaxReconnectInterval(time.Minute).
		SetConnectionLostHandler(func(_ mqtt.Client, err error) {
			logger.Warn("conexao MQTT perdida", slog.Any("error", err))
		}).
		SetOnConnectHandler(func(c mqtt.Client) {
			logger.Info("conectado ao broker MQTT")
			svc.subscribe(c)
		})
	if cfg.Username != "" {
		opts.SetUsername(cfg.Username)
		opts.SetPassword(cfg.Password)
	}
	svc.client = mqtt.NewClient(opts)
	svc.client.Connect() // com ConnectRetry, tenta em segundo plano
	return svc
}

func (s *MQTTService) subscribe(c mqtt.Client) {
	topic := s.topicPrefix + "+/+"
	if t := c.Subscribe(topic, 1, s.onMessage); t.WaitTimeout(5*time.Second) && t.Error() != nil {
		s.logger.Error("erro ao assinar topico MQTT", slog.String("topic", topic), slog.Any("error", t.Error()))
	}
	if t := c.Subscribe(dynsecTopic+"/response", 1, s.onDynsecResponse); t.WaitTimeout(5*time.Second) && t.Error() != nil {
		s.logger.Warn("sem acesso ao dynamic-security (gateways nao terao credencial MQTT)", slog.Any("error", t.Error()))
	}
}

// onMessage so enfileira: o callback do paho nunca bloqueia no banco (IOT-007).
func (s *MQTTService) onMessage(_ mqtt.Client, m mqtt.Message) {
	select {
	case s.fila <- mqttMsg{topic: m.Topic(), payload: m.Payload()}:
	default:
		s.dropped.Add(1)
		s.logger.Warn("fila MQTT cheia: leitura descartada", slog.Int64("descartadas", s.dropped.Load()))
	}
}

func (s *MQTTService) worker() {
	defer s.wg.Done()
	for {
		select {
		case <-s.stop:
			return
		case m := <-s.fila:
			s.processar(m)
		}
	}
}

// ParseTopico extrai o galpao e o sufixo (leituras ou tipo do sensor).
func ParseTopico(prefix, topic string) (uuid.UUID, string, error) {
	if !strings.HasPrefix(topic, prefix) {
		return uuid.Nil, "", errors.New("topico fora do prefixo")
	}
	parts := strings.Split(strings.TrimPrefix(topic, prefix), "/")
	if len(parts) != 2 {
		return uuid.Nil, "", errors.New("topico com formato invalido")
	}
	id, err := uuid.Parse(parts[0])
	if err != nil {
		return uuid.Nil, "", errors.New("galpao invalido no topico")
	}
	return id, parts[1], nil
}

// PayloadDoTopico converte a mensagem em SensorPayload.
func PayloadDoTopico(sufixo string, raw []byte) (SensorPayload, error) {
	var p SensorPayload
	if sufixo == "leituras" {
		err := json.Unmarshal(raw, &p)
		return p, err
	}
	if _, ok := UnidadeSensor[sufixo]; !ok {
		return p, ErrLeituraTipo
	}
	var v float64
	if f, err := strconv.ParseFloat(strings.TrimSpace(string(raw)), 64); err == nil {
		v = f
	} else {
		var obj struct {
			Valor     *float64 `json:"valor"`
			Timestamp string   `json:"timestamp"`
			Bateria   *int     `json:"bateria"`
		}
		if err := json.Unmarshal(raw, &obj); err != nil || obj.Valor == nil {
			return p, errors.New("payload invalido")
		}
		v, p.Timestamp, p.Bateria = *obj.Valor, obj.Timestamp, obj.Bateria
	}
	b, _ := json.Marshal(map[string]float64{sufixo: v})
	_ = json.Unmarshal(b, &p)
	return p, nil
}

func (s *MQTTService) processar(m mqttMsg) {
	galpaoID, sufixo, err := ParseTopico(s.topicPrefix, m.topic)
	if err != nil || sufixo == "cmd" {
		return
	}
	p, err := PayloadDoTopico(sufixo, m.payload)
	if err != nil {
		s.invalid.Add(1)
		s.logger.Debug("payload MQTT invalido", slog.String("topic", m.topic), slog.Any("error", err))
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if _, err := s.iot.Ingerir(ctx, galpaoID, nil, p); err != nil {
		s.invalid.Add(1)
		s.logger.Debug("leitura MQTT recusada", slog.String("galpao_id", galpaoID.String()), slog.Any("error", err))
	}
}

// ── dynamic-security ───────────────────────────────────────────────────

type dynsecResp struct {
	Command string `json:"command"`
	Error   string `json:"error,omitempty"`
	Corr    string `json:"correlationData,omitempty"`
}

func (s *MQTTService) onDynsecResponse(_ mqtt.Client, m mqtt.Message) {
	var r struct {
		Responses []dynsecResp `json:"responses"`
	}
	if json.Unmarshal(m.Payload(), &r) != nil {
		return
	}
	for _, resp := range r.Responses {
		s.pendMu.Lock()
		ch, ok := s.pendente[resp.Corr]
		if ok {
			delete(s.pendente, resp.Corr)
		}
		s.pendMu.Unlock()
		if ok {
			ch <- resp
		}
	}
}

// dynsec envia comandos e espera todas as respostas (correlationData).
func (s *MQTTService) dynsec(ctx context.Context, cmds []map[string]interface{}, ignorar ...string) error {
	if !s.IsAvailable() {
		return errors.New("broker MQTT indisponivel")
	}
	chans := make([]chan dynsecResp, len(cmds))
	for i, c := range cmds {
		corr := uuid.NewString()
		c["correlationData"] = corr
		chans[i] = make(chan dynsecResp, 1)
		s.pendMu.Lock()
		s.pendente[corr] = chans[i]
		s.pendMu.Unlock()
	}
	raw, _ := json.Marshal(map[string]interface{}{"commands": cmds})
	if t := s.client.Publish(dynsecTopic, 1, false, raw); t.WaitTimeout(5*time.Second) && t.Error() != nil {
		return t.Error()
	}
	var errs []error
	for _, ch := range chans {
		select {
		case r := <-ch:
			if r.Error != "" && !contemAlgum(r.Error, ignorar) {
				errs = append(errs, fmt.Errorf("%s: %s", r.Command, r.Error))
			}
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(5 * time.Second):
			return errors.New("dynamic-security sem resposta")
		}
	}
	return errors.Join(errs...)
}

func contemAlgum(s string, subs []string) bool {
	for _, x := range subs {
		if strings.Contains(strings.ToLower(s), strings.ToLower(x)) {
			return true
		}
	}
	return false
}

// CriarGateway cria o papel e o cliente MQTT do gateway (MQTTProvisioner).
func (s *MQTTService) CriarGateway(ctx context.Context, usuario, senha string, galpaoID uuid.UUID) error {
	base := s.topicPrefix + galpaoID.String()
	role := "role-" + usuario
	return s.dynsec(ctx, []map[string]interface{}{
		{"command": "createRole", "rolename": role, "acls": []map[string]interface{}{
			{"acltype": "publishClientSend", "topic": base + "/leituras", "allow": true},
			{"acltype": "publishClientSend", "topic": base + "/+", "allow": true},
			{"acltype": "subscribePattern", "topic": base + "/cmd/#", "allow": true},
			{"acltype": "publishClientReceive", "topic": base + "/cmd/#", "allow": true},
		}},
		{"command": "createClient", "username": usuario, "password": senha, "roles": []map[string]interface{}{{"rolename": role}}},
	})
}

// RemoverGateway apaga o cliente e o papel (desconecta o gateway).
func (s *MQTTService) RemoverGateway(ctx context.Context, usuario string) error {
	return s.dynsec(ctx, []map[string]interface{}{
		{"command": "deleteClient", "username": usuario},
		{"command": "deleteRole", "rolename": "role-" + usuario},
	}, "not found")
}

// Publish envia uma mensagem para um topico MQTT.
func (s *MQTTService) Publish(topic string, payload interface{}) error {
	if !s.IsAvailable() {
		return fmt.Errorf("servico MQTT nao esta disponivel")
	}
	data, err := json.Marshal(payload)
	if err != nil {
		return fmt.Errorf("erro ao serializar payload: %w", err)
	}
	if t := s.client.Publish(topic, 1, false, data); t.WaitTimeout(5*time.Second) && t.Error() != nil {
		return fmt.Errorf("erro ao publicar mensagem MQTT: %w", t.Error())
	}
	return nil
}

// Close desconecta e espera os workers.
func (s *MQTTService) Close() {
	s.stopOnce.Do(func() {
		if s.client != nil {
			s.client.Disconnect(1000)
		}
		close(s.stop)
		s.wg.Wait()
	})
}

// Disponivel implementa MQTTProvisioner.
func (s *MQTTService) Disponivel() bool { return s.IsAvailable() }

// IsAvailable verifica se o servico MQTT esta conectado.
func (s *MQTTService) IsAvailable() bool {
	return s.client != nil && s.client.IsConnected()
}

// Metricas expostas no /ready (IOT-021).
func (s *MQTTService) Metricas() map[string]interface{} {
	return map[string]interface{}{
		"mqtt_connected": s.IsAvailable(),
		"iot_fila":       len(s.fila),
		"iot_descartes":  s.dropped.Load(),
		"iot_invalidas":  s.invalid.Load(),
	}
}
