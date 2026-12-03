// Package migrations embute os arquivos SQL do golang-migrate no binario,
// para que cmd/migrate, os testes de integracao e o /ready usem a mesma fonte.
package migrations

import "embed"

// FS contem os arquivos NNNNNN_nome.up.sql / .down.sql.
//
//go:embed *.sql
var FS embed.FS
