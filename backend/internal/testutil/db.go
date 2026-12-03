// Package testutil oferece um PostgreSQL real e isolado para testes de
// integracao. Cada chamada a NewDB cria um banco novo (egr_t_<aleatorio>) a
// partir de TEST_DATABASE_URL, aplica as migrations embutidas e o remove no
// fim do teste. Sem TEST_DATABASE_URL, o teste e pulado.
package testutil

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"net/url"
	"os"
	"testing"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	_ "github.com/jackc/pgx/v5/stdlib" // driver "pgx" para database/sql
	"gorm.io/gorm"
)

// EnvVar e a variavel com a URL do Postgres de teste.
const EnvVar = "TEST_DATABASE_URL"

// RequireDB pula o teste quando nao ha banco de teste configurado.
func RequireDB(t testing.TB) string {
	t.Helper()
	base := os.Getenv(EnvVar)
	if base == "" {
		t.Skip("TEST_DATABASE_URL nao definido: teste de integracao pulado")
	}
	return base
}

// NewDB cria um banco isolado com todas as migrations aplicadas.
// Devolve o *gorm.DB e a URL do banco criado.
func NewDB(t testing.TB) (*gorm.DB, string) {
	t.Helper()
	base := RequireDB(t)

	u, err := url.Parse(base)
	if err != nil {
		t.Fatalf("TEST_DATABASE_URL invalida: %v", err)
	}
	b := make([]byte, 6)
	_, _ = rand.Read(b)
	name := "egr_t_" + hex.EncodeToString(b)

	admin, err := sql.Open("pgx", base)
	if err != nil {
		t.Fatalf("abrir conexao admin: %v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if _, err := admin.ExecContext(ctx, "CREATE DATABASE "+name); err != nil {
		_ = admin.Close()
		t.Fatalf("criar banco de teste: %v", err)
	}

	u.Path = "/" + name
	dbURL := u.String()

	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		_, _ = admin.ExecContext(ctx, "DROP DATABASE IF EXISTS "+name+" WITH (FORCE)")
		_ = admin.Close()
	})

	if err := database.MigrateUp(dbURL); err != nil {
		t.Fatalf("aplicar migrations: %v", err)
	}
	db, err := database.Open(dbURL, database.Options{MaxOpenConns: 10, MaxIdleConns: 2})
	if err != nil {
		t.Fatalf("abrir banco de teste: %v", err)
	}
	t.Cleanup(func() {
		if sqlDB, err := db.DB(); err == nil {
			_ = sqlDB.Close()
		}
	})
	return db, dbURL
}
