// Comando seed: cria as contas de teste e os dados de exemplo (D14).
// So executa com APP_ENV=development. As credenciais estao em
// docs/refatoracao/CREDENCIAIS_TESTE.md.
//
//	APP_ENV=development DATABASE_URL=... go run ./cmd/seed
package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	"github.com/FBSNSOUSA/egranja/backend/internal/seed"
)

func main() {
	cfg := config.Load()
	if !cfg.IsDevelopment() || os.Getenv("APP_ENV") != config.EnvDevelopment {
		fmt.Fprintln(os.Stderr, "seed recusado: exige APP_ENV=development definido explicitamente")
		os.Exit(1)
	}

	db, err := database.Open(cfg.DatabaseURL, database.Options{MaxOpenConns: 2})
	if err != nil {
		fmt.Fprintln(os.Stderr, "erro ao conectar:", err)
		os.Exit(1)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	res, err := seed.Run(ctx, db, seed.Options{})
	switch {
	case errors.Is(err, seed.ErrJaAplicado):
		fmt.Println("seed principal já aplicado")
	case err != nil:
		fmt.Fprintln(os.Stderr, "erro no seed:", err)
		os.Exit(1)
	default:
		fmt.Println("seed de desenvolvimento aplicado. Contas (senhas so de desenvolvimento):")
		for _, c := range seed.Todas() {
			fmt.Printf("  %-55s %-32s %s\n", c.Papel, c.Email, c.Senha)
		}
		fmt.Printf("lote ativo de exemplo: %s (%d dias)\n", res.LoteAtivoA, res.DiasLoteAtivo)
	}

	// Contas, cooperados e cobranca (D80..D89, D97..D100): roda tambem em banco com o
	// seed principal ja aplicado.
	if _, err := seed.RunContas(ctx, db, seed.Options{}); err != nil {
		if errors.Is(err, seed.ErrContasJaAplicadas) {
			fmt.Println("seed de contas e cobranca ja aplicado; nada a fazer")
			return
		}
		fmt.Fprintln(os.Stderr, "erro no seed de contas e cobranca:", err)
		os.Exit(1)
	}
	fmt.Println("contas de cobranca (senhas so de desenvolvimento):")
	for _, c := range seed.TodasContasCobranca() {
		fmt.Printf("  %-70s %-34s %s\n", c.Papel, c.Email, c.Senha)
	}
	fmt.Println("  convite da Lia: /#/convite/" + seed.ConviteLiaToken)
}
