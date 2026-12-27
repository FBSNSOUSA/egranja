// Comando criar-admin: cria a conta de administrador da plataforma num banco
// de producao ou homologacao, onde o seed de desenvolvimento e recusado.
//
// Le ADMIN_EMAIL, ADMIN_NOME e ADMIN_SENHA do ambiente. A senha nunca vai
// para a linha de comando (ficaria no historico do shell). No servidor:
//
//	docker compose ... run --rm -e ADMIN_EMAIL=... -e ADMIN_NOME=... backend /app/egranja-criar-admin
//
// (o script scripts/servidor/criar-admin.sh pergunta a senha sem mostrar).
package main

import (
	"context"
	"fmt"
	"os"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/FBSNSOUSA/egranja/backend/internal/config"
	"github.com/FBSNSOUSA/egranja/backend/internal/database"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/privacidade"
)

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "criar-admin:", err)
		os.Exit(1)
	}
}

func run() error {
	cfg := config.Load()
	email := strings.ToLower(strings.TrimSpace(os.Getenv("ADMIN_EMAIL")))
	nome := strings.TrimSpace(os.Getenv("ADMIN_NOME"))
	senha := os.Getenv("ADMIN_SENHA")

	if !strings.Contains(email, "@") || len(email) > 200 {
		return fmt.Errorf("ADMIN_EMAIL invalido")
	}
	if nome == "" {
		nome = "Administração Granjex"
	}
	if n := utf8.RuneCountInString(senha); n < 12 || len(senha) > 72 {
		return fmt.Errorf("ADMIN_SENHA deve ter de 12 a 72 caracteres")
	}

	db, err := database.Open(cfg.DatabaseURL, database.Options{MaxOpenConns: 2})
	if err != nil {
		return fmt.Errorf("conectar ao banco: %w", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()

	var n int64
	if err := db.WithContext(ctx).Model(&model.Usuario{}).Where("lower(login) = ?", email).Count(&n).Error; err != nil {
		return err
	}
	if n > 0 {
		return fmt.Errorf("ja existe uma conta com o login %s", email)
	}

	agora, versao := time.Now().UTC(), privacidade.VersaoAviso
	u := model.Usuario{
		Login: email, Email: email, Nome: nome, Tipo: model.TipoAdmin,
		Ativo: true, Situacao: model.SituacaoAtivo,
		TermosVersao: &versao, TermosAceitosEm: &agora,
	}
	if err := u.SetPassword(senha, cfg.BcryptCost); err != nil {
		return err
	}
	if err := db.WithContext(ctx).Create(&u).Error; err != nil {
		return fmt.Errorf("criar usuario: %w", err)
	}
	fmt.Printf("administrador criado: %s\n", email)
	return nil
}
