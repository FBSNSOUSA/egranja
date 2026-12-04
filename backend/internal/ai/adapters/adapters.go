// Package adapters monta o registro com os adaptadores embutidos.
package adapters

import (
	"github.com/FBSNSOUSA/egranja/backend/internal/ai"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/anthropic"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/gemini"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/mock"
	"github.com/FBSNSOUSA/egranja/backend/internal/ai/openaicompat"
)

// Default devolve o registro com openai_compat, anthropic e gemini; o mock
// entra so quando allowMock (APP_ENV=development).
func Default(allowMock bool) *ai.Registry {
	r := ai.NewRegistry()
	r.Register(openaicompat.Spec())
	r.Register(anthropic.Spec())
	r.Register(gemini.Spec())
	if allowMock {
		r.Register(mock.Spec())
	}
	return r
}
