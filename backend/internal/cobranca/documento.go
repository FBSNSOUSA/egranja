package cobranca

import "strings"

// NormalizarDocumento devolve so os digitos de um CPF ou CNPJ.
func NormalizarDocumento(s string) string {
	var b strings.Builder
	for _, r := range s {
		if r >= '0' && r <= '9' {
			b.WriteRune(r)
		}
	}
	return b.String()
}

// DocumentoValido verifica os digitos verificadores de CPF (11) ou CNPJ (14).
// O gateway exige o documento do pagador para emitir boleto e NFS-e (D91).
func DocumentoValido(doc string) bool {
	d := NormalizarDocumento(doc)
	switch len(d) {
	case 11:
		return cpfValido(d)
	case 14:
		return cnpjValido(d)
	}
	return false
}

func todosIguais(d string) bool {
	for i := 1; i < len(d); i++ {
		if d[i] != d[0] {
			return false
		}
	}
	return true
}

func cpfValido(d string) bool {
	if todosIguais(d) {
		return false
	}
	for _, n := range []int{9, 10} {
		soma := 0
		for i := 0; i < n; i++ {
			soma += int(d[i]-'0') * (n + 1 - i)
		}
		dv := (soma * 10) % 11
		if dv == 10 {
			dv = 0
		}
		if dv != int(d[n]-'0') {
			return false
		}
	}
	return true
}

func cnpjValido(d string) bool {
	if todosIguais(d) {
		return false
	}
	pesos1 := []int{5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2}
	pesos2 := []int{6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2}
	for k, pesos := range [][]int{pesos1, pesos2} {
		soma := 0
		for i, p := range pesos {
			soma += int(d[i]-'0') * p
		}
		dv := soma % 11
		if dv < 2 {
			dv = 0
		} else {
			dv = 11 - dv
		}
		if dv != int(d[12+k]-'0') {
			return false
		}
	}
	return true
}
