// Comando server: API HTTP do eGranja.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	"github.com/FBSNSOUSA/egranja/backend/internal/handler"
	"github.com/FBSNSOUSA/egranja/backend/internal/logging"
	"github.com/FBSNSOUSA/egranja/backend/internal/server"
)

// version e preenchida no build (-ldflags "-X main.version=...").
var version = "dev"

func main() {
	handler.Version = version
	os.Exit(run())
}

func run() int {
	cfg := config.Load()
	logger := logging.New(os.Stdout, cfg.LogFormat, cfg.LogLevel)
	slog.SetDefault(logger)

	// D13: fora de development, segredo ausente/fraco impede a subida.
	if err := cfg.Validate(); err != nil {
		logger.Error("configuracao invalida; o backend nao vai subir", slog.Any("error", err))
		return 1
	}
	if cfg.GeneratedJWTSecret() {
		logger.Warn("JWT_SECRET ausente: usando segredo aleatorio deste processo (so em development); sessoes caem a cada reinicio")
	}
	logger.Info("iniciando eGranja backend", slog.String("app_env", cfg.AppEnv), slog.String("porta", cfg.Port))

	db, err := database.Open(cfg.DatabaseURL, database.Options{MaxOpenConns: cfg.DBMaxOpenConns, MaxIdleConns: cfg.DBMaxIdleConns})
	if err != nil {
		logger.Error("falha ao conectar ao banco", slog.Any("error", err))
		return 1
	}
	sqlDB, _ := db.DB()
	defer func() { _ = sqlDB.Close() }()

	srv, err := server.New(cfg, db, logger)
	if err != nil {
		logger.Error("falha ao montar o servidor", slog.Any("error", err))
		return 1
	}
	srv.StartBackground()

	httpSrv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           srv.Router,
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		WriteTimeout:      60 * time.Second,
		IdleTimeout:       120 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	errCh := make(chan error, 1)
	go func() {
		logger.Info("servidor HTTP no ar", slog.String("addr", httpSrv.Addr))
		if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
		close(errCh)
	}()

	exit := 0
	select {
	case <-ctx.Done():
		logger.Info("sinal de parada recebido; encerrando")
	case err := <-errCh:
		if err != nil {
			logger.Error("servidor HTTP falhou", slog.Any("error", err))
			exit = 1
		}
	}

	// Graceful shutdown (GO-010): para de aceitar e drena as requisicoes HTTP,
	// depois fecha WebSocket, scheduler, MQTT e IA, e por fim o banco (defer).
	shutdownCtx, cancel := context.WithTimeout(context.Background(), cfg.ShutdownTimeout)
	defer cancel()
	if err := httpSrv.Shutdown(shutdownCtx); err != nil {
		logger.Error("erro ao drenar requisicoes HTTP", slog.Any("error", err))
		exit = 1
	}
	srv.StopBackground()
	logger.Info("eGranja backend encerrado")
	return exit
}
