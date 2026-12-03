// Package database centraliza a conexao com o PostgreSQL e as migrations
// (golang-migrate com os arquivos embutidos de backend/migrations).
package database

import (
	"database/sql"
	"errors"
	"fmt"
	"io/fs"
	"net/url"
	"strings"

	"github.com/FBSNSOUSA/egranja/backend/migrations"
	"github.com/golang-migrate/migrate/v4"
	_ "github.com/golang-migrate/migrate/v4/database/pgx/v5" // driver pgx5://
	"github.com/golang-migrate/migrate/v4/source"
	"github.com/golang-migrate/migrate/v4/source/iofs"
)

// newMigrator cria um *migrate.Migrate apontando para os arquivos embutidos.
func newMigrator(databaseURL string) (*migrate.Migrate, error) {
	src, err := iofs.New(migrations.FS, ".")
	if err != nil {
		return nil, fmt.Errorf("abrir migrations embutidas: %w", err)
	}
	u, err := toPgx5URL(databaseURL)
	if err != nil {
		return nil, err
	}
	m, err := migrate.NewWithSourceInstance("iofs", src, u)
	if err != nil {
		return nil, fmt.Errorf("iniciar golang-migrate: %w", err)
	}
	return m, nil
}

// toPgx5URL troca o esquema postgres:// por pgx5://, que e o driver registrado.
func toPgx5URL(databaseURL string) (string, error) {
	u, err := url.Parse(databaseURL)
	if err != nil {
		return "", fmt.Errorf("DATABASE_URL invalida: %w", err)
	}
	switch u.Scheme {
	case "postgres", "postgresql", "pgx5":
		u.Scheme = "pgx5"
	default:
		return "", fmt.Errorf("DATABASE_URL com esquema nao suportado: %q", u.Scheme)
	}
	return u.String(), nil
}

func closeMigrator(m *migrate.Migrate) {
	_, _ = m.Close()
}

// MigrateUp aplica todas as migrations pendentes.
func MigrateUp(databaseURL string) error {
	m, err := newMigrator(databaseURL)
	if err != nil {
		return err
	}
	defer closeMigrator(m)
	if err := m.Up(); err != nil && !errors.Is(err, migrate.ErrNoChange) {
		return fmt.Errorf("migrate up: %w", err)
	}
	return nil
}

// MigrateDown reverte n migrations (n <= 0 reverte todas).
func MigrateDown(databaseURL string, n int) error {
	m, err := newMigrator(databaseURL)
	if err != nil {
		return err
	}
	defer closeMigrator(m)
	if n <= 0 {
		err = m.Down()
	} else {
		err = m.Steps(-n)
	}
	if err != nil && !errors.Is(err, migrate.ErrNoChange) {
		return fmt.Errorf("migrate down: %w", err)
	}
	return nil
}

// MigrateForce marca a versao sem executar SQL (recuperacao de estado "dirty").
func MigrateForce(databaseURL string, version int) error {
	m, err := newMigrator(databaseURL)
	if err != nil {
		return err
	}
	defer closeMigrator(m)
	return m.Force(version)
}

// MigrateVersion devolve a versao aplicada no banco.
func MigrateVersion(databaseURL string) (uint, bool, error) {
	m, err := newMigrator(databaseURL)
	if err != nil {
		return 0, false, err
	}
	defer closeMigrator(m)
	v, dirty, err := m.Version()
	if errors.Is(err, migrate.ErrNilVersion) {
		return 0, false, nil
	}
	return v, dirty, err
}

// ExpectedVersion e a maior versao presente nos arquivos embutidos.
func ExpectedVersion() (uint, error) {
	entries, err := fs.ReadDir(migrations.FS, ".")
	if err != nil {
		return 0, err
	}
	var max uint
	for _, e := range entries {
		if !strings.HasSuffix(e.Name(), ".up.sql") {
			continue
		}
		mig, err := source.DefaultParse(e.Name())
		if err != nil {
			return 0, fmt.Errorf("nome de migration invalido %q: %w", e.Name(), err)
		}
		if mig.Version > max {
			max = mig.Version
		}
	}
	return max, nil
}

// SchemaVersion le a tabela schema_migrations do golang-migrate pela conexao
// ja aberta (usado pelo /ready sem abrir conexao nova).
func SchemaVersion(db *sql.DB) (uint, bool, error) {
	var v int64
	var dirty bool
	err := db.QueryRow(`SELECT version, dirty FROM schema_migrations LIMIT 1`).Scan(&v, &dirty)
	if err != nil {
		return 0, false, err
	}
	return uint(v), dirty, nil
}
