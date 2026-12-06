package repository

import (
	"errors"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// LimiteLeiturasBalanca e o maximo de leituras devolvidas por consulta da
// balanca (um dia de pesagem automatica cabe com folga).
const LimiteLeiturasBalanca = 2000

// SensorBalanca devolve o sensor de peso (balanca) cadastrado no galpao, ou
// nil se nao houver.
func (r *IoTRepository) SensorBalanca(galpaoID uuid.UUID) (*model.IoTSensor, error) {
	var s model.IoTSensor
	err := r.db.Where("galpao_id = ? AND tipo = ?", galpaoID, "peso").First(&s).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &s, nil
}

// LeiturasBalanca devolve as leituras do sensor de peso do galpao no
// intervalo [de, ate), da mais antiga para a mais nova, ate
// LimiteLeiturasBalanca.
func (r *IoTRepository) LeiturasBalanca(galpaoID uuid.UUID, de, ate time.Time) ([]model.IotReading, error) {
	var out []model.IotReading
	err := r.db.
		Where("galpao_id = ? AND sensor_tipo = ? AND timestamp >= ? AND timestamp < ?", galpaoID, "peso", de, ate).
		Order("timestamp ASC").
		Limit(LimiteLeiturasBalanca).
		Find(&out).Error
	return out, err
}
