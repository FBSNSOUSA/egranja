package service

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

func TestRoundTo(t *testing.T) {
	testCases := []struct {
		name     string
		val      float64
		places   int
		expected float64
	}{
		{"duas casas", 3.14159, 2, 3.14},
		{"uma casa", 3.15, 1, 3.2},
		{"zero casas", 3.7, 0, 4},
		{"tres casas", 1.2345, 3, 1.235},
		{"valor negativo", -2.567, 2, -2.57},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			result := roundTo(tc.val, tc.places)
			assert.Equal(t, tc.expected, result)
		})
	}
}

func TestClassificarIEP(t *testing.T) {
	testCases := []struct {
		name     string
		iep      float64
		expected string
	}{
		{"Excelente acima de 400", 450, "Excelente"},
		{"Excelente no limite 401", 401, "Excelente"},
		{"Bom no limite 400", 400, "Bom"},
		{"Bom 380", 380, "Bom"},
		{"Bom no limite 350", 350, "Bom"},
		{"Regular 300", 300, "Regular"},
		{"Regular no limite 260", 260, "Regular"},
		{"Ruim abaixo de 260", 259, "Ruim"},
		{"Ruim 100", 100, "Ruim"},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			result := classificarIEP(tc.iep)
			assert.Equal(t, tc.expected, result)
		})
	}
}
