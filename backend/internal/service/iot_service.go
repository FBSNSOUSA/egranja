package service

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/auth"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/notificacao"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// SensorPayload e o payload de leituras de um gateway (MQTT ou HTTP).
type SensorPayload struct {
	Temperatura  *float64 `json:"temperatura,omitempty"`
	Umidade      *float64 `json:"umidade,omitempty"`
	CO2          *float64 `json:"co2,omitempty"`
	Amonia       *float64 `json:"amonia,omitempty"`
	NH3          *float64 `json:"nh3,omitempty"`
	Luminosidade *float64 `json:"luminosidade,omitempty"`
	Peso         *float64 `json:"peso,omitempty"`
	Agua         *float64 `json:"agua,omitempty"`
	Racao        *float64 `json:"racao,omitempty"`
	// Bateria (0-100) informada pelo gateway, por tipo de sensor ou geral.
	Bateria   *int   `json:"bateria,omitempty"`
	Timestamp string `json:"timestamp,omitempty"` // RFC3339; vazio = agora
}

// Valores devolve tipo -> valor do payload.
func (p SensorPayload) Valores() map[string]float64 {
	out := map[string]float64{}
	add := func(k string, v *float64) {
		if v != nil {
			out[k] = *v
		}
	}
	add("temperatura", p.Temperatura)
	add("umidade", p.Umidade)
	add("co2", p.CO2)
	add("nh3", p.Amonia)
	add("nh3", p.NH3)
	add("luminosidade", p.Luminosidade)
	add("peso", p.Peso)
	add("agua", p.Agua)
	add("racao", p.Racao)
	return out
}

// IoTRealtime transmite eventos para a sala galpao:<id>.
type IoTRealtime interface {
	BroadcastToGalpao(galpaoID, msgType string, data interface{})
}

// IoTNotificador entrega notificacoes a quem acompanha a granja.
type IoTNotificador interface {
	EnviarParaGranja(ctx context.Context, granjaID uuid.UUID, m notificacao.Mensagem) error
}

// MQTTProvisioner cria e remove credenciais MQTT de gateways (dynamic-security).
type MQTTProvisioner interface {
	CriarGateway(ctx context.Context, usuario, senha string, galpaoID uuid.UUID) error
	RemoverGateway(ctx context.Context, usuario string) error
	Disponivel() bool
}

// LeituraAceita e uma leitura gravada, enviada ao vivo pelo WebSocket.
type LeituraAceita struct {
	SensorTipo string    `json:"sensor_tipo"`
	Valor      float64   `json:"valor"`
	Unidade    string    `json:"unidade"`
	Timestamp  time.Time `json:"timestamp"`
}

// ResultadoIngestao resume o processamento de um payload.
type ResultadoIngestao struct {
	Aceitas    []LeituraAceita `json:"aceitas"`
	Rejeitadas []string        `json:"rejeitadas,omitempty"`
}

// IoTService processa leituras (MQTT e HTTP), mantem o status dos sensores,
// abre e fecha alertas com histerese e debounce e cuida dos gateways (D45).
type IoTService struct {
	db     *gorm.DB
	rt     IoTRealtime
	notif  IoTNotificador
	prov   MQTTProvisioner
	logger *slog.Logger
	now    func() time.Time

	mu       sync.Mutex
	suspeita map[string]suspeita // debounce em memoria (1 replica, D46)
}

type suspeita struct {
	desde time.Time
	n     int
}

// NewIoTService cria o servico. rt, notif e prov podem ser nil.
func NewIoTService(db *gorm.DB, rt IoTRealtime, notif IoTNotificador, prov MQTTProvisioner, logger *slog.Logger) *IoTService {
	return &IoTService{db: db, rt: rt, notif: notif, prov: prov, logger: logger, now: time.Now, suspeita: map[string]suspeita{}}
}

// SetProvisioner define o provisionador MQTT (criado depois da conexao).
func (s *IoTService) SetProvisioner(p MQTTProvisioner) { s.prov = p }

// Ingerir valida e grava as leituras de um galpao.
func (s *IoTService) Ingerir(ctx context.Context, galpaoID uuid.UUID, gatewayID *uuid.UUID, p SensorPayload) (*ResultadoIngestao, error) {
	agora := s.now()
	ts := agora
	if p.Timestamp != "" {
		t, err := time.Parse(time.RFC3339, p.Timestamp)
		if err != nil {
			return nil, fmt.Errorf("timestamp invalido: use RFC3339")
		}
		ts = t
	}
	ts = ts.UTC().Truncate(time.Millisecond)
	res := &ResultadoIngestao{}
	vals := p.Valores()
	if len(vals) == 0 {
		return nil, errors.New("nenhuma leitura no payload")
	}
	for tipo, v := range vals {
		if err := ValidarLeitura(tipo, v, ts, agora); err != nil {
			if errors.Is(err, ErrLeituraForaJanela) {
				return nil, err
			}
			res.Rejeitadas = append(res.Rejeitadas, fmt.Sprintf("%s: %v", tipo, err))
			continue
		}
		res.Aceitas = append(res.Aceitas, LeituraAceita{SensorTipo: tipo, Valor: v, Unidade: UnidadeSensor[tipo], Timestamp: ts})
	}
	if len(res.Aceitas) == 0 {
		return res, nil
	}

	// Grava em lote; a PK (galpao, tipo, instante) descarta reentregas do QoS 1 (IOT-007).
	var sb strings.Builder
	args := make([]interface{}, 0, len(res.Aceitas)*5)
	sb.WriteString("INSERT INTO iot_readings (galpao_id, sensor_tipo, valor, unidade, timestamp) VALUES ")
	for i, l := range res.Aceitas {
		if i > 0 {
			sb.WriteString(",")
		}
		sb.WriteString("(?,?,?,?,?)")
		args = append(args, galpaoID, l.SensorTipo, l.Valor, l.Unidade, l.Timestamp)
	}
	sb.WriteString(" ON CONFLICT DO NOTHING")
	if err := s.db.WithContext(ctx).Exec(sb.String(), args...).Error; err != nil {
		return nil, fmt.Errorf("gravar leituras: %w", err)
	}

	for _, l := range res.Aceitas {
		s.atualizarSensor(ctx, galpaoID, gatewayID, l, p.Bateria)
	}
	if gatewayID != nil {
		s.db.WithContext(ctx).Model(&model.IoTGateway{}).Where("id = ?", *gatewayID).Update("ultimo_contato_em", agora.UTC())
	}
	if s.rt != nil {
		s.rt.BroadcastToGalpao(galpaoID.String(), "iot_leitura", gin{"galpao_id": galpaoID, "leituras": res.Aceitas})
	}
	s.avaliarAlertas(ctx, galpaoID, res.Aceitas)
	return res, nil
}

type gin = map[string]interface{}

func (s *IoTService) atualizarSensor(ctx context.Context, galpaoID uuid.UUID, gatewayID *uuid.UUID, l LeituraAceita, bateria *int) {
	var antes string
	_ = s.db.WithContext(ctx).Raw(`SELECT status FROM iot_sensores WHERE galpao_id = ? AND tipo = ?`, galpaoID, l.SensorTipo).Scan(&antes).Error
	err := s.db.WithContext(ctx).Exec(`
		INSERT INTO iot_sensores (galpao_id, gateway_id, tipo, ultima_leitura_em, ultimo_valor, bateria_pct, status)
		VALUES (?, ?, ?, ?, ?, ?, 'online')
		ON CONFLICT (galpao_id, tipo) DO UPDATE SET
		  gateway_id = COALESCE(EXCLUDED.gateway_id, iot_sensores.gateway_id),
		  ultima_leitura_em = GREATEST(iot_sensores.ultima_leitura_em, EXCLUDED.ultima_leitura_em),
		  ultimo_valor = CASE WHEN iot_sensores.ultima_leitura_em IS NULL OR EXCLUDED.ultima_leitura_em >= iot_sensores.ultima_leitura_em
		                      THEN EXCLUDED.ultimo_valor ELSE iot_sensores.ultimo_valor END,
		  bateria_pct = COALESCE(EXCLUDED.bateria_pct, iot_sensores.bateria_pct),
		  status = 'online'`,
		galpaoID, gatewayID, l.SensorTipo, l.Timestamp, l.Valor, bateria).Error
	if err != nil {
		s.logger.Error("erro ao atualizar sensor IoT", slog.Any("error", err))
		return
	}
	if antes == "offline" {
		s.fecharAlerta(ctx, galpaoID, l.SensorTipo, "offline")
		if s.rt != nil {
			s.rt.BroadcastToGalpao(galpaoID.String(), "iot_sensor", gin{"galpao_id": galpaoID, "tipo": l.SensorTipo, "status": "online"})
		}
	}
}

// idadeLoteAtivo devolve a idade (dias) do lote ativo do galpao no fuso da
// granja (D27), ou -1.
func (s *IoTService) idadeLoteAtivo(ctx context.Context, galpaoID uuid.UUID) int {
	var r struct{ Idade *int }
	s.db.WithContext(ctx).Raw(`SELECT ((now() AT TIME ZONE gr.timezone)::date - l.data_alojamento) AS idade
		FROM lotes l JOIN galpaos gp ON gp.id = l.galpao_id JOIN granjas gr ON gr.id = gp.granja_id
		WHERE l.galpao_id = ? AND l.status = 'ativo' ORDER BY l.data_alojamento DESC LIMIT 1`, galpaoID).Scan(&r)
	if r.Idade == nil {
		return -1
	}
	return *r.Idade
}

func chaveSuspeita(galpaoID uuid.UUID, tipo, regra string) string {
	return galpaoID.String() + "|" + tipo + "|" + regra
}

func (s *IoTService) avaliarAlertas(ctx context.Context, galpaoID uuid.UUID, leituras []LeituraAceita) {
	idade := -2
	for _, l := range leituras {
		if _, ok := LimitesSensor(l.SensorTipo, 0); !ok {
			continue
		}
		if idade == -2 {
			idade = s.idadeLoteAtivo(ctx, galpaoID)
		}
		lim, _ := LimitesSensor(l.SensorTipo, idade)
		var abertos []model.IoTAlerta
		s.db.WithContext(ctx).Where("galpao_id = ? AND sensor_tipo = ? AND fechado_em IS NULL AND regra IN ('alto','baixo')",
			galpaoID, l.SensorTipo).Find(&abertos)
		for _, a := range abertos {
			if lim.Normalizou(a.Regra, l.Valor) {
				s.fecharAlerta(ctx, galpaoID, l.SensorTipo, a.Regra)
			}
		}
		regra, limite := lim.Violacao(l.Valor)
		for _, r := range []string{"alto", "baixo"} {
			if r != regra {
				s.mu.Lock()
				delete(s.suspeita, chaveSuspeita(galpaoID, l.SensorTipo, r))
				s.mu.Unlock()
			}
		}
		if regra == "" {
			continue
		}
		if !s.confirmarViolacao(galpaoID, l.SensorTipo, regra) {
			continue
		}
		s.abrirOuReavisar(ctx, galpaoID, l.SensorTipo, regra, l.Valor, limite, MensagemAlertaSensor(l.SensorTipo, regra, l.Valor, limite))
	}
}

// confirmarViolacao aplica o debounce (2 leituras seguidas ou 10 min).
func (s *IoTService) confirmarViolacao(galpaoID uuid.UUID, tipo, regra string) bool {
	k := chaveSuspeita(galpaoID, tipo, regra)
	s.mu.Lock()
	defer s.mu.Unlock()
	sp, ok := s.suspeita[k]
	if !ok {
		sp = suspeita{desde: s.now()}
	}
	sp.n++
	s.suspeita[k] = sp
	return sp.n >= DebounceLeituras || s.now().Sub(sp.desde) >= DebounceTempo
}

func (s *IoTService) granjaDoGalpao(ctx context.Context, galpaoID uuid.UUID) (uuid.UUID, string) {
	var r struct {
		GranjaID uuid.UUID
		Nome     string
	}
	s.db.WithContext(ctx).Raw(`SELECT granja_id, nome FROM galpaos WHERE id = ?`, galpaoID).Scan(&r)
	return r.GranjaID, r.Nome
}

func (s *IoTService) abrirOuReavisar(ctx context.Context, galpaoID uuid.UUID, tipo, regra string, valor, limite float64, msg string) {
	agora := s.now().UTC()
	var a model.IoTAlerta
	res := s.db.WithContext(ctx).Where("galpao_id = ? AND sensor_tipo = ? AND regra = ? AND fechado_em IS NULL", galpaoID, tipo, regra).Limit(1).Find(&a)
	if res.Error != nil {
		return
	}
	novo := res.RowsAffected == 0
	if novo {
		a = model.IoTAlerta{ID: uuid.New(), GalpaoID: galpaoID, SensorTipo: tipo, Regra: regra,
			Valor: &valor, Limite: &limite, Mensagem: msg, AbertoEm: agora}
		if regra == "offline" {
			a.Valor, a.Limite = nil, nil
		}
		if err := s.db.WithContext(ctx).Create(&a).Error; err != nil {
			// Corrida com outra leitura: o indice unico parcial garante um so aberto.
			return
		}
	} else {
		if a.UltimoAvisoEm != nil && agora.Sub(*a.UltimoAvisoEm) < ReavisoMinimo {
			s.db.WithContext(ctx).Model(&a).Updates(map[string]interface{}{"valor": valorOuNil(regra, valor), "mensagem": msg})
			return
		}
	}
	s.db.WithContext(ctx).Model(&model.IoTAlerta{}).Where("id = ?", a.ID).
		Updates(map[string]interface{}{"ultimo_aviso_em": agora, "valor": valorOuNil(regra, valor), "mensagem": msg})

	granjaID, nomeGalpao := s.granjaDoGalpao(ctx, galpaoID)
	if s.rt != nil {
		s.rt.BroadcastToGalpao(galpaoID.String(), "iot_alerta", gin{"id": a.ID, "galpao_id": galpaoID, "sensor_tipo": tipo,
			"regra": regra, "mensagem": msg, "aberto": true})
	}
	if s.notif != nil && granjaID != uuid.Nil {
		tipoN := notificacao.TipoAlertaIoT
		titulo := "Alerta de sensor - " + nomeGalpao
		if regra == "offline" {
			tipoN, titulo = notificacao.TipoSensorOffline, "Sensor sem comunicacao - "+nomeGalpao
		}
		err := s.notif.EnviarParaGranja(ctx, granjaID, notificacao.Mensagem{Tipo: tipoN, Titulo: titulo, Corpo: msg,
			Dados: map[string]interface{}{"galpao_id": galpaoID.String(), "sensor_tipo": tipo, "alerta_id": a.ID.String(),
				"rota": "/iot/" + galpaoID.String()}})
		if err != nil {
			s.logger.Warn("falha ao notificar alerta IoT", slog.Any("error", err))
		}
	}
}

func valorOuNil(regra string, v float64) interface{} {
	if regra == "offline" {
		return nil
	}
	return v
}

func (s *IoTService) fecharAlerta(ctx context.Context, galpaoID uuid.UUID, tipo, regra string) {
	res := s.db.WithContext(ctx).Model(&model.IoTAlerta{}).
		Where("galpao_id = ? AND sensor_tipo = ? AND regra = ? AND fechado_em IS NULL", galpaoID, tipo, regra).
		Update("fechado_em", s.now().UTC())
	s.mu.Lock()
	delete(s.suspeita, chaveSuspeita(galpaoID, tipo, regra))
	s.mu.Unlock()
	if res.RowsAffected > 0 && s.rt != nil {
		s.rt.BroadcastToGalpao(galpaoID.String(), "iot_alerta", gin{"galpao_id": galpaoID, "sensor_tipo": tipo, "regra": regra, "aberto": false})
	}
}

// VerificarOffline marca como offline os sensores sem leitura ha mais de
// 3x o intervalo esperado, abre o alerta e notifica (IOT-011). Job de 1 min.
func (s *IoTService) VerificarOffline(ctx context.Context) (int, error) {
	var sensores []model.IoTSensor
	err := s.db.WithContext(ctx).Raw(`
		UPDATE iot_sensores SET status = 'offline'
		 WHERE status <> 'offline' AND ultima_leitura_em IS NOT NULL
		   AND ultima_leitura_em < CAST(? AS timestamptz) - make_interval(secs => intervalo_esperado_s * ?)
		RETURNING *`, s.now().UTC(), OfflineFator).Scan(&sensores).Error
	if err != nil {
		return 0, err
	}
	for _, sn := range sensores {
		msg := fmt.Sprintf("Sensor de %s sem leituras desde %s.", sn.Tipo, sn.UltimaLeituraEm.In(time.UTC).Format("02/01 15:04 UTC"))
		s.abrirOuReavisar(ctx, sn.GalpaoID, sn.Tipo, "offline", 0, 0, msg)
		if s.rt != nil {
			s.rt.BroadcastToGalpao(sn.GalpaoID.String(), "iot_sensor", gin{"galpao_id": sn.GalpaoID, "tipo": sn.Tipo, "status": "offline"})
		}
	}
	return len(sensores), nil
}

// ── Gateways ───────────────────────────────────────────────────────────

// CredenciaisGateway e devolvida uma unica vez, na criacao ou rotacao.
type CredenciaisGateway struct {
	Gateway      model.IoTGateway `json:"gateway"`
	APIKey       string           `json:"api_key"`
	MQTTUsuario  string           `json:"mqtt_usuario,omitempty"`
	MQTTSenha    string           `json:"mqtt_senha,omitempty"`
	MQTTTopico   string           `json:"mqtt_topico"`
	HTTPEndpoint string           `json:"http_endpoint"`
}

// ErrGatewayNaoExiste indica gateway inexistente no galpao.
var ErrGatewayNaoExiste = errors.New("gateway nao encontrado")

// ErrGatewayNome indica nome repetido no galpao.
var ErrGatewayNome = errors.New("ja existe um gateway com este nome neste galpao")

func novaAPIKey() (raw, hash, prefixo string, err error) {
	raw, hash, err = auth.NewOpaqueToken()
	if err != nil {
		return
	}
	raw = "egk_" + raw
	hash = auth.HashToken(raw)
	prefixo = raw[:10]
	return
}

// CriarGateway cadastra o gateway e emite API key e credencial MQTT.
func (s *IoTService) CriarGateway(ctx context.Context, galpaoID uuid.UUID, nome string, criadoPor uuid.UUID, topicPrefix string) (*CredenciaisGateway, error) {
	nome = strings.TrimSpace(nome)
	if nome == "" || len(nome) > 100 {
		return nil, errors.New("nome do gateway obrigatorio (ate 100 caracteres)")
	}
	raw, hash, prefixo, err := novaAPIKey()
	if err != nil {
		return nil, err
	}
	g := model.IoTGateway{ID: uuid.New(), GalpaoID: galpaoID, Nome: nome, APIKeyPrefixo: prefixo, APIKeyHash: hash,
		Ativo: true, CriadoPor: &criadoPor}
	cred := &CredenciaisGateway{APIKey: raw, MQTTTopico: topicPrefix + galpaoID.String() + "/leituras",
		HTTPEndpoint: "/api/v1/iot/" + galpaoID.String() + "/dados"}
	if s.prov != nil && s.prov.Disponivel() {
		user := "gw-" + strings.ReplaceAll(g.ID.String(), "-", "")[:16]
		senha, _, err := auth.NewOpaqueToken()
		if err != nil {
			return nil, err
		}
		if err := s.prov.CriarGateway(ctx, user, senha, galpaoID); err != nil {
			return nil, fmt.Errorf("criar credencial MQTT: %w", err)
		}
		g.MQTTUsuario = &user
		cred.MQTTUsuario, cred.MQTTSenha = user, senha
	}
	if err := s.db.WithContext(ctx).Create(&g).Error; err != nil {
		if g.MQTTUsuario != nil && s.prov != nil {
			_ = s.prov.RemoverGateway(context.Background(), *g.MQTTUsuario)
		}
		if strings.Contains(err.Error(), "duplicate") || strings.Contains(err.Error(), "23505") {
			return nil, ErrGatewayNome
		}
		return nil, err
	}
	cred.Gateway = g
	return cred, nil
}

// ListarGateways lista os gateways do galpao.
func (s *IoTService) ListarGateways(ctx context.Context, galpaoID uuid.UUID) ([]model.IoTGateway, error) {
	var gs []model.IoTGateway
	err := s.db.WithContext(ctx).Where("galpao_id = ?", galpaoID).Order("created_at").Find(&gs).Error
	return gs, err
}

// RotacionarChave troca a API key (a antiga deixa de valer na hora).
func (s *IoTService) RotacionarChave(ctx context.Context, galpaoID, gatewayID uuid.UUID) (string, error) {
	raw, hash, prefixo, err := novaAPIKey()
	if err != nil {
		return "", err
	}
	res := s.db.WithContext(ctx).Model(&model.IoTGateway{}).Where("id = ? AND galpao_id = ?", gatewayID, galpaoID).
		Updates(map[string]interface{}{"api_key_hash": hash, "api_key_prefixo": prefixo})
	if res.Error != nil {
		return "", res.Error
	}
	if res.RowsAffected == 0 {
		return "", ErrGatewayNaoExiste
	}
	return raw, nil
}

// RevogarGateway desativa o gateway e remove a credencial MQTT.
func (s *IoTService) RevogarGateway(ctx context.Context, galpaoID, gatewayID uuid.UUID) error {
	var g model.IoTGateway
	res := s.db.WithContext(ctx).Where("id = ? AND galpao_id = ?", gatewayID, galpaoID).Limit(1).Find(&g)
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		return ErrGatewayNaoExiste
	}
	if g.MQTTUsuario != nil && s.prov != nil {
		if err := s.prov.RemoverGateway(ctx, *g.MQTTUsuario); err != nil {
			s.logger.Warn("falha ao remover credencial MQTT do gateway", slog.Any("error", err))
		}
	}
	return s.db.WithContext(ctx).Model(&g).Updates(map[string]interface{}{"ativo": false, "mqtt_usuario": nil}).Error
}

// AutenticarGateway valida a API key (X-API-Key) e devolve o gateway ativo.
func (s *IoTService) AutenticarGateway(ctx context.Context, apiKey string) (*model.IoTGateway, error) {
	if !strings.HasPrefix(apiKey, "egk_") {
		return nil, ErrGatewayNaoExiste
	}
	var g model.IoTGateway
	res := s.db.WithContext(ctx).Where("api_key_hash = ? AND ativo", auth.HashToken(apiKey)).Limit(1).Find(&g)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, ErrGatewayNaoExiste
	}
	return &g, nil
}

// StatusGalpao reune sensores, gateways e alertas abertos.
type StatusGalpao struct {
	GalpaoID uuid.UUID          `json:"galpao_id"`
	Sensores []model.IoTSensor  `json:"sensores"`
	Gateways []model.IoTGateway `json:"gateways"`
	Alertas  []model.IoTAlerta  `json:"alertas_abertos"`
}

// Status devolve o status IoT do galpao (GET /iot/:id/status).
func (s *IoTService) Status(ctx context.Context, galpaoID uuid.UUID) (*StatusGalpao, error) {
	st := &StatusGalpao{GalpaoID: galpaoID, Sensores: []model.IoTSensor{}, Gateways: []model.IoTGateway{}, Alertas: []model.IoTAlerta{}}
	if err := s.db.WithContext(ctx).Where("galpao_id = ?", galpaoID).Order("tipo").Find(&st.Sensores).Error; err != nil {
		return nil, err
	}
	if err := s.db.WithContext(ctx).Where("galpao_id = ?", galpaoID).Order("created_at").Find(&st.Gateways).Error; err != nil {
		return nil, err
	}
	if err := s.db.WithContext(ctx).Where("galpao_id = ? AND fechado_em IS NULL", galpaoID).Order("aberto_em DESC").Find(&st.Alertas).Error; err != nil {
		return nil, err
	}
	return st, nil
}

// ConfigurarSensor ajusta o intervalo esperado (para a deteccao de offline).
func (s *IoTService) ConfigurarSensor(ctx context.Context, galpaoID uuid.UUID, tipo string, intervaloS int) (*model.IoTSensor, error) {
	if _, ok := UnidadeSensor[tipo]; !ok {
		return nil, ErrLeituraTipo
	}
	if intervaloS < 10 || intervaloS > 86400 {
		return nil, errors.New("intervalo esperado deve ficar entre 10 s e 24 h")
	}
	var sn model.IoTSensor
	err := s.db.WithContext(ctx).Raw(`
		INSERT INTO iot_sensores (galpao_id, tipo, intervalo_esperado_s) VALUES (?, ?, ?)
		ON CONFLICT (galpao_id, tipo) DO UPDATE SET intervalo_esperado_s = EXCLUDED.intervalo_esperado_s
		RETURNING *`, galpaoID, tipo, intervaloS).Scan(&sn).Error
	return &sn, err
}

// ── Manutencao (scheduler) ─────────────────────────────────────────────

// GarantirParticoes cria as particoes mensais futuras de iot_readings.
func (s *IoTService) GarantirParticoes(ctx context.Context) error {
	return s.db.WithContext(ctx).Exec("SELECT iot_garantir_particoes(2)").Error
}

// AgregarHoras consolida as ultimas horas em iot_agregados_hora (idempotente).
func (s *IoTService) AgregarHoras(ctx context.Context, horas int) error {
	return s.db.WithContext(ctx).Exec(`
		INSERT INTO iot_agregados_hora (galpao_id, sensor_tipo, hora, media, minimo, maximo, contagem)
		SELECT galpao_id, sensor_tipo, date_trunc('hour', timestamp), avg(valor), min(valor), max(valor), count(*)
		  FROM iot_readings
		 WHERE timestamp >= date_trunc('hour', CAST(? AS timestamptz)) - make_interval(hours => ?)
		 GROUP BY 1, 2, 3
		ON CONFLICT (galpao_id, sensor_tipo, hora) DO UPDATE SET
		  media = EXCLUDED.media, minimo = EXCLUDED.minimo, maximo = EXCLUDED.maximo, contagem = EXCLUDED.contagem`,
		s.now().UTC(), horas).Error
}

// ExpurgarLeituras apaga as leituras brutas mais velhas que a retencao (D45/D63)
// derrubando particoes mensais inteiras quando possivel.
func (s *IoTService) ExpurgarLeituras(ctx context.Context, retencao time.Duration) (int64, error) {
	corte := s.now().UTC().Add(-retencao)
	// Garante os agregados das horas que vao sumir.
	if err := s.db.WithContext(ctx).Exec(`
		INSERT INTO iot_agregados_hora (galpao_id, sensor_tipo, hora, media, minimo, maximo, contagem)
		SELECT galpao_id, sensor_tipo, date_trunc('hour', timestamp), avg(valor), min(valor), max(valor), count(*)
		  FROM iot_readings WHERE timestamp < ? GROUP BY 1, 2, 3
		ON CONFLICT (galpao_id, sensor_tipo, hora) DO NOTHING`, corte).Error; err != nil {
		return 0, err
	}
	var parts []string
	s.db.WithContext(ctx).Raw(`
		SELECT c.relname FROM pg_inherits i
		  JOIN pg_class c ON c.oid = i.inhrelid JOIN pg_class p ON p.oid = i.inhparent
		 WHERE p.relname = 'iot_readings' AND c.relname ~ '^iot_readings_[0-9]{6}$'`).Scan(&parts)
	for _, p := range parts {
		inicio, err := time.Parse("200601", strings.TrimPrefix(p, "iot_readings_"))
		if err != nil {
			continue
		}
		if !inicio.AddDate(0, 1, 0).After(corte) {
			if err := s.db.WithContext(ctx).Exec(`DROP TABLE IF EXISTS "` + p + `"`).Error; err != nil {
				return 0, err
			}
		}
	}
	res := s.db.WithContext(ctx).Exec(`DELETE FROM iot_readings WHERE timestamp < ?`, corte)
	return res.RowsAffected, res.Error
}

// MarshalPayload ajuda nos testes e no handler HTTP.
func MarshalPayload(p SensorPayload) []byte { b, _ := json.Marshal(p); return b }
