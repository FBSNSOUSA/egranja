// Package whatsapp concentra o WhatsApp do eGranja (D43): normalizacao de
// numeros (E.164), templates pt_BR do relatorio, cliente da Cloud API
// oficial da Meta (desligado por padrao), classificacao dos codigos de erro
// da Graph API e validacao/parse do webhook.
//
// O canal padrao continua o deep link wa.me (sem custo e sem risco); a
// Cloud API so e usada com WHATSAPP_ENABLED=true e a WABA configurada.
package whatsapp

import (
	"errors"
	"strings"
)

// ErrNumeroInvalido indica numero fora do formato E.164 aceito.
var ErrNumeroInvalido = errors.New("numero de WhatsApp invalido")

// NormalizarE164 devolve o numero canonico so com digitos (E.164 sem o "+",
// formato aceito pelo wa.me e pela Cloud API). Sem DDI, assume Brasil (55).
//
// Brasil: 55 + DDD (11-99) + 8 digitos (fixo) ou 9 digitos comecando com 9
// (celular). Outros paises: com "+" ou "00", 8 a 15 digitos no total.
// Implementacao propria em vez de libphonenumber (sem dependencia nova);
// cobre o que o produto precisa (WA-008).
func NormalizarE164(raw string) (string, error) {
	s := strings.TrimSpace(raw)
	internacional := strings.HasPrefix(s, "+") || strings.HasPrefix(s, "00")
	var b strings.Builder
	for _, r := range s {
		if r >= '0' && r <= '9' {
			b.WriteRune(r)
		}
	}
	d := b.String()
	if strings.HasPrefix(s, "00") {
		d = strings.TrimPrefix(d, "00")
	}
	if !internacional {
		d = strings.TrimLeft(d, "0") // 0 de discagem interurbana (0xx49...)
		if len(d) == 10 || len(d) == 11 {
			d = "55" + d
		}
	}
	if strings.HasPrefix(d, "55") {
		return validarBR(d)
	}
	if !internacional {
		return "", ErrNumeroInvalido
	}
	if len(d) < 8 || len(d) > 15 || d[0] == '0' {
		return "", ErrNumeroInvalido
	}
	return d, nil
}

func validarBR(d string) (string, error) {
	nac := d[2:]
	if len(nac) != 10 && len(nac) != 11 {
		return "", ErrNumeroInvalido
	}
	if nac[0] == '0' || nac[1] == '0' { // DDD 11..99, sem zero
		return "", ErrNumeroInvalido
	}
	if len(nac) == 11 && nac[2] != '9' {
		return "", ErrNumeroInvalido
	}
	return d, nil
}

// FormatarExibicao formata para leitura: +55 (49) 99900-0101.
func FormatarExibicao(e164 string) string {
	if strings.HasPrefix(e164, "55") && (len(e164) == 12 || len(e164) == 13) {
		nac := e164[2:]
		ddd, num := nac[:2], nac[2:]
		corte := len(num) - 4
		return "+55 (" + ddd + ") " + num[:corte] + "-" + num[corte:]
	}
	return "+" + e164
}

// DeepLink monta o link wa.me com o texto ja codificado.
func DeepLink(e164, texto string) string {
	return "https://wa.me/" + e164 + "?text=" + queryEscape(texto)
}

func queryEscape(s string) string {
	const hex = "0123456789ABCDEF"
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		c := s[i]
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~' {
			b.WriteByte(c)
			continue
		}
		b.WriteByte('%')
		b.WriteByte(hex[c>>4])
		b.WriteByte(hex[c&15])
	}
	return b.String()
}
