package server

import (
	"log/slog"
	"os"

	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
)

// testLogger descarta os logs, a menos que TEST_LOG=1 (depuracao de 500).
func testLogger() *slog.Logger {
	if os.Getenv("TEST_LOG") == "1" {
		return logging.New(os.Stderr, "text", "warn")
	}
	return logging.Discard()
}
