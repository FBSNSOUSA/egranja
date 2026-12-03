// Comando migrate: aplica as migrations de backend/migrations (golang-migrate,
// arquivos embutidos no binario). Usa DATABASE_URL.
//
//	go run ./cmd/migrate up            aplica todas as pendentes
//	go run ./cmd/migrate down [N|all]  reverte N (padrao 1) ou todas
//	go run ./cmd/migrate version       mostra a versao aplicada e a esperada
//	go run ./cmd/migrate force V       marca a versao V (recupera estado dirty)
//
// O compose (P1-C) pode usar a imagem migrate/migrate com a mesma pasta.
package main

import (
	"fmt"
	"os"
	"strconv"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/database"
)

func usage() {
	fmt.Fprintln(os.Stderr, "uso: migrate up | down [N|all] | version | force V")
	os.Exit(2)
}

func main() {
	if len(os.Args) < 2 {
		usage()
	}
	cfg := config.Load()
	if cfg.DatabaseURL == "" {
		fmt.Fprintln(os.Stderr, "DATABASE_URL nao definida")
		os.Exit(1)
	}
	url := cfg.DatabaseURL

	var err error
	switch os.Args[1] {
	case "up":
		err = database.MigrateUp(url)
	case "down":
		n := 1
		if len(os.Args) > 2 {
			if os.Args[2] == "all" {
				n = 0
			} else if n, err = strconv.Atoi(os.Args[2]); err != nil || n < 1 {
				usage()
			}
		}
		err = database.MigrateDown(url, n)
	case "force":
		if len(os.Args) < 3 {
			usage()
		}
		v, convErr := strconv.Atoi(os.Args[2])
		if convErr != nil {
			usage()
		}
		err = database.MigrateForce(url, v)
	case "version":
	default:
		usage()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "erro:", err)
		os.Exit(1)
	}

	v, dirty, verr := database.MigrateVersion(url)
	exp, _ := database.ExpectedVersion()
	if verr != nil {
		fmt.Fprintln(os.Stderr, "erro ao ler versao:", verr)
		os.Exit(1)
	}
	fmt.Printf("schema: versao %d (esperada %d), dirty=%v\n", v, exp, dirty)
}
