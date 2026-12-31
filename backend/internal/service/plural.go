package service

import "fmt"

// Plural escreve a contagem com a palavra concordando: "1 lançamento",
// "2 lançamentos", "0 lançamentos". Substitui os "lançamento(s)" das
// mensagens mostradas ao usuário.
func Plural(n int, um, varios string) string {
	if n == 1 {
		return "1 " + um
	}
	return fmt.Sprintf("%d %s", n, varios)
}
