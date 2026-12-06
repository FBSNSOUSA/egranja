package server

import (
	"log/slog"

	"github.com/FBSNSOUSA/egranja/backend/internal/clima"
	"github.com/FBSNSOUSA/egranja/backend/internal/config"
)

// novoProvedorClima escolhe o provedor de clima por CLIMA_PROVEDOR
// (openmeteo | fixture). Valor desconhecido cai no Open-Meteo, com aviso.
func novoProvedorClima(cfg *config.Config, log *slog.Logger) clima.Provedor {
	c := clima.Config{Provedor: cfg.ClimaProvedor, BaseURL: cfg.OpenMeteoBaseURL, APIKey: cfg.OpenMeteoAPIKey}
	p, err := clima.Novo(c)
	if err != nil {
		log.Warn("CLIMA_PROVEDOR invalido; usando openmeteo", slog.Any("error", err))
		c.Provedor = clima.ProvedorOpenMeteo
		p, _ = clima.Novo(c)
	}
	log.Info("provedor de clima", slog.String("provedor", p.Nome()), slog.String("fonte", p.Fonte()))
	return p
}
