package cobranca

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestGatewayDeTeste(t *testing.T) {
	assert.True(t, GatewayDeTeste(NewAsaas(AsaasConfig{})))
	assert.False(t, GatewayDeTeste(NewAsaas(AsaasConfig{BaseURL: "https://api.asaas.com/v3"})))
	assert.True(t, GatewayDeTeste(NewFake("t")))
}
