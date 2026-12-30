package sanidade

import (
	"bytes"
	"fmt"
	"strings"
)

// escapePDF converte o texto para WinAnsi (Latin-1 cobre o portugues) e
// escapa os delimitadores de string do PDF. Caracteres fora do Latin-1 viram '?'.
func escapePDF(s string) string {
	var b bytes.Buffer
	for _, r := range s {
		switch {
		case r == '(' || r == ')' || r == '\\':
			b.WriteByte('\\')
			b.WriteByte(byte(r))
		case r == '\n' || r == '\r':
			b.WriteByte(' ')
		case r < 32:
		case r < 256:
			b.WriteByte(byte(r))
		default:
			b.WriteByte('?')
		}
	}
	return b.String()
}

// PDFTexto gera um PDF de uma pagina A4 com um titulo e linhas de texto
// (Helvetica, sem dependencias). Linhas longas sao quebradas em 90 colunas.
func PDFTexto(titulo string, linhas []string) []byte {
	var wrapped []string
	for _, l := range linhas {
		wrapped = append(wrapped, quebrar(l, 90)...)
	}

	var content bytes.Buffer
	fmt.Fprintf(&content, "BT /F1 16 Tf 50 790 Td (%s) Tj ET\n", escapePDF(titulo))
	y := 760
	for _, l := range wrapped {
		if y < 50 {
			break
		}
		fmt.Fprintf(&content, "BT /F1 10 Tf 50 %d Td (%s) Tj ET\n", y, escapePDF(l))
		y -= 15
	}

	objs := []string{
		"<< /Type /Catalog /Pages 2 0 R >>",
		"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
		"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
		"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
		fmt.Sprintf("<< /Length %d >>\nstream\n%s\nendstream", content.Len(), content.String()),
	}

	var out bytes.Buffer
	out.WriteString("%PDF-1.4\n")
	offsets := make([]int, len(objs))
	for i, o := range objs {
		offsets[i] = out.Len()
		fmt.Fprintf(&out, "%d 0 obj\n%s\nendobj\n", i+1, o)
	}
	xref := out.Len()
	fmt.Fprintf(&out, "xref\n0 %d\n0000000000 65535 f \n", len(objs)+1)
	for _, off := range offsets {
		fmt.Fprintf(&out, "%010d 00000 n \n", off)
	}
	fmt.Fprintf(&out, "trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n", len(objs)+1, xref)
	return out.Bytes()
}

func quebrar(s string, largura int) []string {
	if len([]rune(s)) <= largura {
		return []string{s}
	}
	var out []string
	var cur string
	for _, w := range strings.Fields(s) {
		if cur != "" && len([]rune(cur))+1+len([]rune(w)) > largura {
			out = append(out, cur)
			cur = w
			continue
		}
		if cur == "" {
			cur = w
		} else {
			cur += " " + w
		}
	}
	if cur != "" {
		out = append(out, cur)
	}
	return out
}

// GTAPDF monta o PDF do REGISTRO da GTA. A guia oficial e emitida pelo orgao
// estadual de defesa agropecuaria; este PDF reune os dados registrados no
// Granjex e fica como controle interno (D106).
func GTAPDF(g GTA, galpao, linhagem string) []byte {
	opt := func(p *string) string {
		if p == nil || *p == "" {
			return "-"
		}
		return *p
	}
	num := "(sem número)"
	if g.Numero != nil && *g.Numero != "" {
		num = *g.Numero
	}
	direcao := "Saída para abate"
	if g.Direcao == GTAEntrada {
		direcao = "Entrada de pintos"
	}
	linhas := []string{
		"Número da GTA: " + num,
		"Direção: " + direcao,
		"Emissão: " + g.DataEmissao.Format("02/01/2006"),
	}
	if g.Validade != nil {
		linhas = append(linhas, "Validade: "+g.Validade.Format("02/01/2006"))
	}
	linhas = append(linhas,
		"Emitida por: "+opt(g.EmissorNome),
		"Status: "+opt(g.Status),
		"",
		"Procedência: "+g.ProcedenciaNome+" ("+opt(g.ProcedenciaEstabelecimento)+", UF "+opt(g.ProcedenciaUF)+")",
		"Destino: "+g.DestinoNome+" ("+opt(g.DestinoEstabelecimento)+", UF "+opt(g.DestinoUF)+")",
		"Finalidade: "+g.Finalidade,
		"Especie: "+g.Especie,
		fmt.Sprintf("Quantidade de aves: %d", g.Quantidade),
		"Meio de transporte: "+opt(g.MeioTransporte)+" | Placa: "+opt(g.Placa)+" | Lacre: "+opt(g.Lacre),
	)
	if g.DataAbate != nil {
		linhas = append(linhas, "Data prevista de abate: "+g.DataAbate.Format("02/01/2006"))
	}
	linhas = append(linhas,
		"Certificado sanitário: "+opt(g.CertificadoSanitario),
		"Código de autenticidade: "+opt(g.CodigoAutenticidade),
		"",
		"Galpão: "+galpao,
		"Linhagem: "+opt(&linhagem),
	)
	if g.JustificativaCarencia != nil && *g.JustificativaCarencia != "" {
		linhas = append(linhas, "", "ATENÇÃO: registrada com medicamento em carência. Justificativa registrada:", *g.JustificativaCarencia)
	}
	linhas = append(linhas, "",
		"Registro de controle interno do Granjex com os dados da GTA.",
		"A GTA oficial é emitida pelo órgão estadual de defesa agropecuária.")
	return PDFTexto("GTA - Guia de Transito Animal (registro)", linhas)
}
