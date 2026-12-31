package operacional

import (
	"bytes"
	"fmt"
	"math"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/marca"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/go-pdf/fpdf"
)

// PDF "Ficha do lote" (Onda C2, D134): espelho das 4 paginas da Ficha de
// Acompanhamento do Lote da integradora (modelo de referencia PLAN_AGR_9014
// rev. 12), na mesma ordem, blocos e rotulos do papel; o que nao foi lancado
// sai em branco, com a linha para preencher a mao. Sem logotipo nem nome da
// integradora: e um espelho gerado pelo Granjex, com a identidade visual do
// Granjex (D140: logotipo, cores, Inter/Barlow; pacote internal/marca).
//
// Determinismo (D135): o PDF canonico (sem o bloco de ciencias, que depende do
// proprio hash) e identico para o mesmo conteudo: data de criacao fixa (a do
// alojamento), catalogo ordenado (SetCatalogSort), imagens e fontes embutidas
// fixas e nenhum carimbo de hora "gerado em" dentro do documento. O hash do
// dossie e o SHA-256 desses bytes.

const (
	fichaMargem   = 8.0
	fichaLargura  = 194.0 // 210 - 2 x 8
	fichaModelo   = "PLAN_AGR_9014 rev. 12"
	fichaRodape   = "Gerado pelo Granjex — espelho da ficha da integradora; não substitui o documento oficial."
	fichaPaginas  = 4
	fichaLinhaMin = 4.3
)

// OpcoesFichaPDF controla o bloco final da pagina 4.
type OpcoesFichaPDF struct {
	// Canonico: sem as ciencias nem o codigo do documento (e o que se hasheia).
	Canonico bool
	// Hash e o codigo do documento impresso na versao final.
	Hash string
}

type fichaPDF struct {
	pdf *fpdf.Fpdf
	tr  func(string) string
	d   *FichaDados
	op  OpcoesFichaPDF
}

// RenderizarFichaPDF monta o PDF de 4 paginas.
func RenderizarFichaPDF(d *FichaDados, op OpcoesFichaPDF) ([]byte, error) {
	criado := time.Date(d.Alojamento.Year(), d.Alojamento.Month(), d.Alojamento.Day(), 12, 0, 0, 0, time.UTC)
	pdf := marca.NovoPDF("Ficha do lote", criado)
	pdf.SetMargins(fichaMargem, fichaMargem, fichaMargem)
	pdf.SetAutoPageBreak(false, 0)
	// Fontes UTF-8 da marca (D140): o texto vai sem traducao para cp1252.
	f := &fichaPDF{pdf: pdf, tr: func(s string) string { return s }, d: d, op: op}
	pdf.SetFooterFunc(f.rodape)
	pdf.SetLineWidth(0.2)

	f.pagina1()
	f.pagina2()
	f.pagina3()
	f.pagina4()

	if pdf.Err() {
		return nil, pdf.Error()
	}
	var buf bytes.Buffer
	if err := pdf.Output(&buf); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

// ── Utilitarios de desenho ──────────────────────────────────────────────

func (f *fichaPDF) fonte(estilo string, tam float64) { marca.Fonte(f.pdf, marca.Texto, estilo, tam) }

// caber corta o texto para caber na largura (com reticencias).
func (f *fichaPDF) caber(s string, w float64) string {
	s = strings.TrimSpace(s)
	if f.pdf.GetStringWidth(f.tr(s)) <= w {
		return s
	}
	r := []rune(s)
	for len(r) > 0 && f.pdf.GetStringWidth(f.tr(string(r)+"…")) > w {
		r = r[:len(r)-1]
	}
	return string(r) + "…"
}

// texto escreve s na caixa (x, y, w, h) com alinhamento, cortando se preciso.
func (f *fichaPDF) texto(x, y, w, h float64, s, alinha string) {
	f.pdf.SetXY(x, y)
	f.pdf.CellFormat(w, h, f.tr(f.caber(s, w-1)), "", 0, alinha, false, 0, "")
}

// rotulo escreve um rotulo pequeno, reduzindo a fonte ate caber (min 3,6 pt).
func (f *fichaPDF) rotulo(x, y, w, h float64, s, alinha string, tam float64) {
	for tam > 3.6 {
		f.fonte("B", tam)
		if f.pdf.GetStringWidth(f.tr(s)) <= w-1.3 {
			break
		}
		tam -= 0.2
	}
	f.fonte("B", tam)
	f.texto(x, y, w, h, s, alinha)
}

// rotuloDuasLinhas escreve o rotulo em ate duas linhas centradas na caixa.
func (f *fichaPDF) rotuloDuasLinhas(x, y, w, h float64, s string, tam float64) {
	if strings.Contains(s, "\n") { // quebras explicitas (rotulos de 3 linhas do papel)
		linhas := strings.Split(s, "\n")
		f.fonte("B", tam)
		lh := math.Min(tam*0.42, h/float64(len(linhas)))
		y0 := y + (h-float64(len(linhas))*lh)/2
		for i, l := range linhas {
			f.rotulo(x, y0+float64(i)*lh, w, lh, l, "C", tam)
		}
		return
	}
	f.fonte("B", tam)
	if f.pdf.GetStringWidth(f.tr(s)) <= w-1.3 || !strings.Contains(s, " ") {
		f.rotulo(x, y, w, h, s, "C", tam)
		return
	}
	palavras := strings.Fields(s)
	melhor, dif := 1, math.MaxFloat64
	for i := 1; i < len(palavras); i++ {
		a := f.pdf.GetStringWidth(f.tr(strings.Join(palavras[:i], " ")))
		b := f.pdf.GetStringWidth(f.tr(strings.Join(palavras[i:], " ")))
		if d := math.Abs(a - b); d < dif {
			melhor, dif = i, d
		}
	}
	l1, l2 := strings.Join(palavras[:melhor], " "), strings.Join(palavras[melhor:], " ")
	for tam > 3.6 {
		f.fonte("B", tam)
		if math.Max(f.pdf.GetStringWidth(f.tr(l1)), f.pdf.GetStringWidth(f.tr(l2))) <= w-1.3 {
			break
		}
		tam -= 0.2
	}
	lh := tam * 0.42
	y0 := y + (h-2*lh)/2
	f.texto(x, y0, w, lh, l1, "C")
	f.texto(x, y0+lh, w, lh, l2, "C")
}

// campo e uma caixa com rotulo no alto e valor embaixo (vazio = para preencher).
func (f *fichaPDF) campo(x, y, w, h float64, rotulo, valor string) {
	f.pdf.Rect(x, y, w, h, "D")
	f.rotulo(x+0.3, y+0.3, w-0.6, 2.6, rotulo, "L", 5)
	if valor != "" {
		f.fonte("", 8)
		f.texto(x+0.5, y+h-4.6, w-1, 4.2, valor, "L")
	}
}

// titulo e a faixa do nome do bloco, na cor da marca (D140).
func (f *fichaPDF) titulo(x, y, w, h float64, s string) {
	marca.Faixa(f.pdf, x, y, w, h, s, "C", 8.2)
}

// celula desenha a borda e o valor centralizado.
func (f *fichaPDF) celula(x, y, w, h float64, valor, alinha string, tam float64) {
	f.pdf.Rect(x, y, w, h, "D")
	if valor != "" {
		pad := 0.6
		// A Inter e mais larga que a Helvetica: reduz ate 80% antes de cortar.
		f.fonte("", tam)
		for min := tam * 0.8; tam > min && f.pdf.GetStringWidth(valor) > w-2*pad-1; {
			tam -= 0.2
			f.fonte("", tam)
		}
		f.texto(x+pad, y, w-2*pad, h, valor, alinha)
	}
}

// cabecalhoTabela desenha a linha de rotulos (fundo claro).
func (f *fichaPDF) cabecalhoTabela(x, y, h float64, larguras []float64, rotulos []string, tam float64) {
	marca.VerdeBroto.Preencher(f.pdf)
	for i, w := range larguras {
		f.pdf.Rect(x, y, w, h, "FD")
		f.rotuloDuasLinhas(x, y, w, h, rotulos[i], tam)
		x += w
	}
}

// linhaTabela desenha uma linha de valores (vazios = celulas em branco).
func (f *fichaPDF) linhaTabela(x, y, h float64, larguras []float64, valores []string, alinhas string, tam float64) {
	for i, w := range larguras {
		v, a := "", "C"
		if i < len(valores) {
			v = valores[i]
		}
		if i < len(alinhas) {
			a = map[byte]string{'L': "L", 'C': "C", 'R': "R"}[alinhas[i]]
		}
		f.celula(x, y, w, h, v, a, tam)
		x += w
	}
}

// linhasManuscritas desenha n linhas pautadas a partir de y.
func (f *fichaPDF) linhasManuscritas(x, y, w, passo float64, n int) {
	f.pdf.SetDrawColor(150, 150, 150)
	for i := 1; i <= n; i++ {
		f.pdf.Line(x, y+float64(i)*passo, x+w, y+float64(i)*passo)
	}
	f.pdf.SetDrawColor(0, 0, 0)
}

// cabecalho desenha o cabecalho da marca (D140): logotipo Granjex a esquerda,
// titulo da ficha ao centro e a identificacao do lote com a pagina a direita.
func (f *fichaPDF) cabecalho(pagina int) float64 {
	p := f.pdf
	p.AddPage()
	x, y := fichaMargem, fichaMargem
	marca.Logo(p, x, y+1.5, 8.6)

	// Centro: titulo da ficha (Barlow, verde mata) e o modelo de referencia.
	cx, cw := x+53.5, 101.0 // entre o logotipo (ate x+50,4) e o quadro do lote (x+158)
	marca.CinzaTexto.Escrever(p)
	f.fonte("B", 5.4)
	f.texto(cx, y+0.3, cw, 3, "PLANILHA  ·  ESPELHO DA FICHA DO LOTE", "C")
	titulo := "FRANGOS DE CORTE – FICHA DE ACOMPANHAMENTO DO LOTE"
	marca.Ajustar(p, marca.Titulo, "B", 11, 7, titulo, cw-1)
	marca.VerdeMata.Escrever(p)
	p.SetXY(cx, y+3.3)
	p.CellFormat(cw, 4.8, titulo, "", 0, "C", false, 0, "")
	marca.CinzaTexto.Escrever(p)
	f.fonte("", 5.6)
	f.texto(cx, y+8.3, cw, 3, "Modelo de referência: "+fichaModelo, "C")
	marca.Tinta.Escrever(p)

	// Direita: lote, alojamento e a pagina num selo verde.
	bx, bw, bh := x+fichaLargura-36, 36.0, 11.4
	marca.VerdeCampo.Tracar(p)
	p.SetLineWidth(0.3)
	p.RoundedRect(bx, y, bw, bh, 1.2, "1234", "D")
	marca.VerdeCampo.Preencher(p)
	p.RoundedRect(bx+bw-12, y, 12, bh, 1.2, "23", "F")
	p.SetLineWidth(0.2)
	p.SetDrawColor(0, 0, 0)
	f.fonte("B", 4.6)
	marca.CinzaTexto.Escrever(p)
	f.texto(bx+1, y+0.6, bw-14, 2.4, "LOTE", "L")
	f.texto(bx+1, y+5.9, bw-14, 2.4, "ALOJAMENTO", "L")
	marca.Tinta.Escrever(p)
	f.fonte("B", 7)
	f.texto(bx+1, y+2.6, bw-14, 3.4, f.d.Ident.Lote, "L")
	f.fonte("", 6.6)
	f.texto(bx+1, y+7.9, bw-14, 3.2, fdata(f.d.Alojamento), "L")
	marca.Branco.Escrever(p)
	f.fonte("B", 4.4)
	f.texto(bx+bw-12, y+1.4, 12, 2.4, "PÁGINA", "C")
	marca.Fonte(p, marca.Titulo, "B", 11)
	p.SetXY(bx+bw-12, y+4)
	p.CellFormat(12, 5.6, fmt.Sprintf("%d/%d", pagina, fichaPaginas), "", 0, "C", false, 0, "")
	marca.Tinta.Escrever(p)

	marca.Filete(p, x, y+12.2, fichaLargura)
	if pagina == 1 {
		return y + 13.5
	}
	// Paginas 2 a 4: identificacao curta (no papel, o nome vem a mao).
	f.fonte("", 7)
	id := f.d.Ident
	linha := "Parceiro: " + id.Parceiro
	if id.NumeroAviario != "" {
		linha += "   ·   Aviário nº " + id.NumeroAviario
	}
	linha += "   ·   " + id.Localizacao
	f.texto(x, y+12.9, fichaLargura, 4, linha, "L")
	return y + 17.5
}

// rodape: simbolo Granjex, o aviso de espelho, a pagina e o codigo de
// conferencia (os 12 primeiros caracteres do codigo do documento; vazio no
// canonico, que e o que se hasheia).
func (f *fichaPDF) rodape() {
	direita := fmt.Sprintf("Página %d/%d", f.pdf.PageNo(), fichaPaginas)
	if !f.op.Canonico && len(f.op.Hash) >= 12 {
		h := strings.ToUpper(f.op.Hash[:12])
		direita += "   ·   Conferência " + h[:4] + " " + h[4:8] + " " + h[8:12]
	}
	marca.Rodape(f.pdf, fichaMargem, fichaLargura, 297-8.5, fichaRodape, direita)
}

// ── Formatacao ──────────────────────────────────────────────────────────

func fdata(t time.Time) string { return t.Format("02/01/2006") }

func fdataP(t *time.Time) string {
	if t == nil {
		return ""
	}
	return fdata(*t)
}

func fdataISO(s *string) string {
	if s == nil {
		return ""
	}
	t, err := time.Parse(layoutData, *s)
	if err != nil {
		return *s
	}
	return fdata(t)
}

// brNum formata com milhar "." e decimal "," (pt-BR).
func brNum(v float64, casas int) string {
	s := fmt.Sprintf("%.*f", casas, v)
	neg := strings.HasPrefix(s, "-")
	s = strings.TrimPrefix(s, "-")
	inteiro, dec := s, ""
	if i := strings.IndexByte(s, '.'); i >= 0 {
		inteiro, dec = s[:i], s[i+1:]
	}
	var b strings.Builder
	for i, c := range inteiro {
		if i > 0 && (len(inteiro)-i)%3 == 0 {
			b.WriteByte('.')
		}
		b.WriteRune(c)
	}
	out := b.String()
	if dec != "" {
		out += "," + dec
	}
	if neg {
		out = "-" + out
	}
	return out
}

func brNumP(v *float64, casas int, suf string) string {
	if v == nil {
		return ""
	}
	return brNum(*v, casas) + suf
}

func intP(v *int, suf string) string {
	if v == nil {
		return ""
	}
	return fmt.Sprintf("%d%s", *v, suf)
}

func simNao(b bool) string {
	if b {
		return "S"
	}
	return "N"
}

func capitalizar(s string) string {
	if s == "" {
		return ""
	}
	r := []rune(s)
	return strings.ToUpper(string(r[0])) + string(r[1:])
}

// ── Pagina 1: identificacao, recebimento, formacao e vacinas ───────────

const termoFicha = "EU, PARCEIRO PRODUTOR, DECLARO ESTAR CIENTE DAS REGRAS ABAIXO E ASSEGURO O CUMPRIMENTO DAS MESMAS (resumo do termo da ficha oficial):\n" +
	"• O preenchimento correto desta ficha evita atraso no pagamento do lote.   • Esta ficha deverá retornar com o primeiro caminhão de frangos.\n" +
	"• Não é permitido o uso de medicamento, vacina, inseticida, raticida e demais aditivos sem a autorização por escrito da empresa.\n" +
	"• Os lotes são alimentados exclusivamente com ração fornecida pela empresa; poderá ser feita análise de resíduos de produtos veterinários.\n" +
	"• IN MAPA nº 8/2004: é proibido usar cama de aviário na alimentação de ruminantes; a cama vai para a agricultura como fertilizante após fermentação."

func (f *fichaPDF) pagina1() {
	p := f.pdf
	y := f.cabecalho(1)
	x := fichaMargem
	d := f.d

	// Termo de ciencia (resumo).
	f.fonte("", 5.6)
	p.SetXY(x, y)
	p.MultiCell(fichaLargura, 2.55, f.tr(termoFicha), "1", "L", false)
	y = p.GetY() + 1.5

	// Identificacao.
	id := d.Ident
	intervalo := ""
	if id.IntervaloDias != nil {
		intervalo = fmt.Sprintf("%d dias", *id.IntervaloDias)
	}
	h := 8.5
	f.campo(x, y, 150, h, "NOME DO PARCEIRO", id.Parceiro)
	f.campo(x+150, y, 44, h, "CÓDIGO DO PARCEIRO", id.CodigoParceiro)
	y += h
	f.campo(x, y, 150, h, "LOCALIZAÇÃO DO AVIÁRIO", id.Localizacao)
	f.campo(x+150, y, 22, h, "NÚMERO DO AVIÁRIO", id.NumeroAviario)
	f.campo(x+172, y, 22, h, "Nº CAMA", intP(id.Cama, ""))
	y += h
	f.campo(x, y, 70, h, "MUNICÍPIO", id.Municipio)
	f.campo(x+70, y, 12, h, "UF", id.UF)
	f.campo(x+82, y, 68, h, "NOME DO TÉCNICO", id.Tecnico)
	f.campo(x+150, y, 22, h, "LOTE", id.Lote)
	f.campo(x+172, y, 22, h, "INTERVALO", intervalo)
	y += h + 1.5

	// Recebimento dos pintos.
	f.titulo(x, y, fichaLargura, 4.2, "RECEBIMENTO DOS PINTOS")
	y += 4.2
	r := d.Recebimento
	val := func(fn func(*LoteRecebimento) string) string {
		if r == nil {
			return ""
		}
		return fn(r)
	}
	hora := func(t *time.Time) string {
		if t == nil {
			return ""
		}
		// Horario de parede guardado em UTC (parseHora, D105): sem fuso.
		return t.UTC().Format("15:04")
	}
	quali := func(s *string) string { return capitalizar(strOu(s)) }
	dataReceb := ""
	if r != nil {
		dataReceb = fdata(d.Alojamento)
	}
	larg1 := []float64{24, 26, 26, 26, 26, 36, 30}
	rot1 := []string{"DATA", "HORA DO CARREGAMENTO", "TEMPERATURA DA PINTEIRA", "HORA DA CHEGADA", "TEMPERATURA DA PINTEIRA",
		"Nº DE PESSOAS PARA DESCARREGAMENTO", "PESO MÉDIO DO PINTO"}
	vals1 := []string{dataReceb,
		val(func(r *LoteRecebimento) string { return hora(r.CarregamentoEm) }),
		val(func(r *LoteRecebimento) string { return brNumP(r.TempPinteiraCarregamento, 1, " °C") }),
		val(func(r *LoteRecebimento) string { return hora(r.ChegadaEm) }),
		val(func(r *LoteRecebimento) string { return brNumP(r.TempPinteiraChegada, 1, " °C") }),
		val(func(r *LoteRecebimento) string { return intP(r.PessoasDescarregamento, "") }),
		val(func(r *LoteRecebimento) string {
			if r.PesoMedioPintoG == nil {
				return ""
			}
			return brNum(*r.PesoMedioPintoG/1000, 3) + " kg"
		}),
	}
	cx := x
	for i, w := range larg1 {
		f.campo(cx, y, w, h, rot1[i], vals1[i])
		cx += w
	}
	y += h
	larg2 := []float64{24, 26, 26, 26}
	rot2 := []string{"TEMPERATURA DO AVIÁRIO", "Nº DE PINTOS MORTOS", "UNIFORMIDADE", "ASPECTO"}
	vals2 := []string{
		val(func(r *LoteRecebimento) string { return brNumP(r.TempAviario, 1, " °C") }),
		val(func(r *LoteRecebimento) string { return fmt.Sprint(r.MortosChegada) }),
		val(func(r *LoteRecebimento) string { return quali(r.Uniformidade) }),
		val(func(r *LoteRecebimento) string { return quali(r.Aspecto) }),
	}
	cx = x
	for i, w := range larg2 {
		f.campo(cx, y, w, h, rot2[i], vals2[i])
		cx += w
	}
	checks := []struct {
		rot string
		v   *bool
	}{{"RAÇÃO NO COMEDOURO", nil}, {"CAMPÂNULAS LIGADAS", nil}, {"ÁGUA NO BEBEDOURO", nil}}
	if r != nil {
		checks[0].v, checks[1].v, checks[2].v = r.RacaoComedouro, r.CampanulasLigadas, r.AguaBebedouro
	}
	larg3 := []float64{30, 31, 31}
	for i, c := range checks {
		w := larg3[i]
		f.pdf.Rect(cx, y, w, h, "D")
		f.rotulo(cx+0.3, y+0.3, w-0.6, 2.6, c.rot, "L", 5)
		f.caixaMarca(cx+2, y+4.3, "SIM", c.v != nil && *c.v)
		f.caixaMarca(cx+w/2+1, y+4.3, "NÃO", c.v != nil && !*c.v)
		cx += w
	}
	y += h + 1.5

	// Formacao do lote.
	f.titulo(x, y, fichaLargura, 4.2, "FORMAÇÃO DO LOTE")
	y += 4.2
	larg := []float64{30, 13, 30, 13, 18, 18, 18, 20, 12, 22}
	marca.VerdeBroto.Preencher(p)
	p.Rect(x, y, 86, 3.6, "FD")
	f.rotulo(x, y, 86, 3.6, "ORIGEM", "C", 6)
	p.Rect(x+86, y, 36, 3.6, "FD")
	f.rotulo(x+86, y, 36, 3.6, "QUANTIDADE DE PINTOS", "C", 6)
	cx = x + 122
	for i, rot := range []string{"IDADE DA MATRIZ", "LINHAGEM", "SEXO", "ORIGEM (INCUBATÓRIO)"} {
		w := larg[6+i]
		p.Rect(cx, y, w, 9.6, "FD")
		f.rotuloDuasLinhas(cx, y, w, 9.6, rot, 5.6)
		cx += w
	}
	f.cabecalhoTabela(x, y+3.6, 6, larg[:6], []string{"LOTE RECRIA", "Recria\ncertificada\nGlobal?", "LOTE PRODUÇÃO",
		"Produção\ncertificada\nGlobal?", "PROGRAMADO", "ALOJADO"}, 5.2)
	y += 9.6
	linhas := len(d.Origens)
	if linhas < 5 {
		linhas = 5
	}
	lh := 4.2
	for i := 0; i < linhas; i++ {
		var v []string
		if i < len(d.Origens) {
			o := d.Origens[i]
			v = []string{strOu(o.LoteRecria), simNao(o.RecriaGlobalGap), strOu(o.LoteProducao), simNao(o.ProducaoGlobalGap),
				fmtIntP(o.QuantidadeProgramada), brNum(float64(o.QuantidadeAlojada), 0), intP(o.IdadeMatrizSemanas, " semanas"),
				strOu(o.LinhagemCodigo), sexoFicha(o.Sexo), o.Incubatorio}
			if v[7] == "" {
				v[7] = strOu(o.Linhagem)
			}
		}
		f.linhaTabela(x, y, lh, larg, v, "LCLCRRCCCL", 6.5)
		y += lh
	}
	// Total.
	tot := []string{"", "", "", "TOTAL", "", "", "", "", "", ""}
	if len(d.Origens) > 0 {
		if d.Formacao.Programada > 0 {
			tot[4] = brNum(float64(d.Formacao.Programada), 0)
		}
		tot[5] = brNum(float64(d.Formacao.Alojada), 0)
	}
	f.fonte("B", 6.5)
	f.linhaTabela(x, y, lh, larg[:6], tot[:6], "LCLCRR", 6.5)
	f.fonte("", 6)
	resumo := ""
	if len(d.Origens) > 0 || d.Recebimento != nil {
		resumo = fmt.Sprintf("Pintos mortos na chegada: %d   ·   Aves alojadas (lote): %s", d.Formacao.MortosChegada, brNum(float64(d.AvesAlojadas), 0))
	}
	f.texto(x+122, y, 72, lh, resumo, "L")
	y += lh + 1.5

	// Vacinas no incubatorio e campo.
	f.titulo(x, y, fichaLargura, 4.2, "VACINAS NO INCUBATÓRIO E CAMPO")
	y += 4.2
	lv := []float64{30, 64, 24, 20, 56}
	f.cabecalhoTabela(x, y, 4.2, lv, []string{"INCUBATÓRIO", "VACINAS NO INCUBATÓRIO E CAMPO", "PARTIDA", "DOSE", "FORNECEDOR"}, 5.6)
	y += 4.2
	obsTopo := 254.0 // o bloco de observacoes e assinaturas comeca aqui
	maxLinhas := int((obsTopo - y) / 4.0)
	nv := maxLinhas // linhas em branco ate as observacoes, como no papel
	for i := 0; i < nv; i++ {
		var v []string
		if i < len(d.Vacinas) {
			vc := d.Vacinas[i]
			inc := vc.Incubatorio
			if vc.Local != "incubatorio" {
				inc = "Campo " + vc.Data.Format("02/01")
			}
			v = []string{inc, vc.Vacina, vc.Partida, vc.Dose, vc.Fornecedor}
		}
		f.linhaTabela(x, y, 4.0, lv, v, "LLCCL", 6.5)
		y += 4.0
	}
	if len(d.Vacinas) > nv {
		f.fonte("I", 6)
		f.texto(x, y, fichaLargura, 3.5, naoCouberam(len(d.Vacinas)-nv, "vacina", "vacinas"), "L")
	}

	// Observacoes e assinaturas.
	y = obsTopo + 1
	f.rotulo(x, y, 30, 3.5, "OBSERVAÇÕES:", "L", 6)
	obs := ""
	if r != nil {
		obs = strOu(r.Observacao)
	}
	if obs != "" {
		f.fonte("", 7)
		p.SetXY(x+22, y)
		p.MultiCell(fichaLargura-22, 4.2, f.tr(f.caber(obs, (fichaLargura-24)*3)), "", "L", false)
	}
	f.linhasManuscritas(x, y-0.4, fichaLargura, 4.2, 3)
	y += 21
	p.Line(x+10, y, x+80, y)
	p.Line(x+114, y, x+184, y)
	f.rotulo(x+10, y+0.5, 70, 3.5, "ASSINATURA DO MOTORISTA", "C", 6)
	f.rotulo(x+114, y+0.5, 70, 3.5, "ASSINATURA DO PARCEIRO", "C", 6)
	if r != nil && (strOu(r.Motorista) != "" || strOu(r.Placa) != "") {
		f.fonte("", 6)
		s := strings.Trim(strings.Join([]string{strOu(r.Motorista), placaTxt(strOu(r.Placa))}, " · "), " ·")
		f.texto(x+10, y-4, 70, 3.5, s, "C")
	}
}

func placaTxt(s string) string {
	if s == "" {
		return ""
	}
	return "placa " + s
}

func fmtIntP(v *int) string {
	if v == nil {
		return ""
	}
	return brNum(float64(*v), 0)
}

func sexoFicha(s string) string {
	switch s {
	case "Femea":
		return "Fêmea"
	case "Macho", "Misto":
		return s
	}
	return s
}

// caixaMarca desenha [X] SIM / [ ] NAO.
func (f *fichaPDF) caixaMarca(x, y float64, rot string, marcado bool) {
	p := f.pdf
	p.Rect(x, y, 2.8, 2.8, "D")
	if marcado {
		p.SetLineWidth(0.35)
		p.Line(x+0.4, y+0.4, x+2.4, y+2.4)
		p.Line(x+2.4, y+0.4, x+0.4, y+2.4)
		p.SetLineWidth(0.2)
	}
	f.fonte("", 6)
	f.texto(x+3.1, y-0.3, 10, 3.4, rot, "L")
}

// ── Pagina 2: mortalidade, racao, pesagem, cloro e pH ──────────────────

func (f *fichaPDF) pagina2() {
	p := f.pdf
	y0 := f.cabecalho(2)
	d := f.d
	x := fichaMargem

	// Mortalidade diaria (coluna esquerda, 106 mm).
	f.titulo(x, y0, 106, 4.2, "MORTALIDADE DIÁRIA")
	y := y0 + 4.2
	marca.VerdeBroto.Preencher(p)
	p.Rect(x, y, 8, 8, "FD")
	f.rotulo(x, y, 8, 8, "SEMANA", "C", 4.4)
	p.Rect(x+8, y, 26, 8, "FD")
	f.rotulo(x+8, y, 26, 8, "TIPO DE MORTE", "C", 5.5)
	p.Rect(x+34, y, 44.8, 4, "FD")
	f.rotulo(x+34, y, 44.8, 4, "DIAS DA SEMANA", "C", 5.5)
	p.Rect(x+78.8, y, 27.2, 4, "FD")
	f.rotulo(x+78.8, y, 27.2, 4, "TOTAL", "C", 5.5)
	dw := 6.4
	for i := 0; i < 7; i++ {
		p.Rect(x+34+float64(i)*dw, y+4, dw, 4, "FD")
		f.rotulo(x+34+float64(i)*dw, y+4, dw, 4, d.Mortalidade.DiasSemana[i], "C", 5)
	}
	for i, rot := range []string{"SEMANA", "ACUMUL.", "% MORT. SEMANAL"} {
		w := 9.0
		if i == 2 {
			w = 9.2
		}
		p.Rect(x+78.8+float64(i)*9, y+4, w, 4, "FD")
		f.rotuloDuasLinhas(x+78.8+float64(i)*9, y+4, w, 4, rot, 4)
	}
	y += 8
	lh := 3.9
	rotulos := []string{"NATURAL", "PROBLEMA LOCOMOTOR", "REFUGOS/CAQUÉTICOS", "OUTROS"}
	// Totais so ate a ultima semana com baixa (as seguintes ficam em branco).
	ultimaSemana := -1
	for i, sg := range d.Mortalidade.Semanas {
		if sg.TotalSemana > 0 {
			ultimaSemana = i
		}
	}
	for s := 0; s < service.SemanasFicha; s++ {
		var sg *service.SemanaGrade
		if s < len(d.Mortalidade.Semanas) {
			sg = &d.Mortalidade.Semanas[s]
		}
		p.SetLineWidth(0.35)
		p.Rect(x, y, 106, 4*lh, "D")
		p.SetLineWidth(0.2)
		p.Rect(x, y, 8, 4*lh, "D")
		f.fonte("B", 7)
		f.texto(x, y, 8, 4*lh, fmt.Sprintf("%02d", s+1), "C")
		// "ELIMINADO" vertical nas 3 ultimas linhas.
		p.Rect(x+8, y+lh, 4.2, 3*lh, "D")
		f.fonte("B", 4.4)
		p.TransformBegin()
		p.TransformRotate(90, x+8, y+4*lh)
		p.SetXY(x+8, y+4*lh)
		p.CellFormat(3*lh, 4.2, f.tr("ELIMINADO"), "", 0, "C", false, 0, "")
		p.TransformEnd()
		for li := 0; li < 4; li++ {
			ly := y + float64(li)*lh
			lx, lw := x+12.2, 21.8
			if li == 0 {
				lx, lw = x+8, 26
			}
			p.Rect(lx, ly, lw, lh, "D")
			f.rotulo(lx+0.3, ly, lw-0.6, lh, rotulos[li], "L", 4.8)
			for di := 0; di < 7; di++ {
				v := ""
				if sg != nil && sg.Linhas[li].Dias[di] > 0 {
					v = fmt.Sprint(sg.Linhas[li].Dias[di])
				}
				f.celula(x+34+float64(di)*dw, ly, dw, lh, v, "C", 6.5)
			}
		}
		// Totais da semana (celulas mescladas nas 4 linhas).
		tv := []string{"", "", ""}
		if sg != nil && s <= ultimaSemana {
			tv = []string{fmt.Sprint(sg.TotalSemana), fmt.Sprint(sg.Acumulado), brNum(sg.PctSemanal, 2) + "%"}
		}
		for i := 0; i < 3; i++ {
			w := 9.0
			if i == 2 {
				w = 9.2
			}
			f.celula(x+78.8+float64(i)*9, y, w, 4*lh, tv[i], "C", 6.3)
		}
		y += 4 * lh
	}
	f.fonte("I", 5.2)
	nota := "Dia 1 = dia seguinte ao alojamento (" + fdata(d.Alojamento) + "). % semanal sobre as aves alojadas (a validar com a integradora)."
	if len(d.Mortalidade.Semanas) > service.SemanasFicha {
		nota += " Há baixas depois da semana 9 no Granjex."
	}
	f.texto(x, y+0.2, 106, 3, nota, "L")
	y += 4

	// Controle semanal de cloro e pH.
	f.titulo(x, y, 106, 4.2, "CONTROLE SEMANAL DE CLORO E pH")
	y += 4.2
	lc := []float64{18, 14, 14, 60}
	f.cabecalhoTabela(x, y, 4, lc, []string{"DATA", "PPM", "pH", "AÇÕES CORRETIVAS"}, 5.6)
	y += 4
	nc := int((282 - y) / 4.2)
	for i := 0; i < nc; i++ {
		var v []string
		if i < len(d.Cloro) {
			c := d.Cloro[i]
			v = []string{c.Data.Format("02/01/06"), brNum(c.PPM, 2), brNumP(c.PH, 1, ""), c.Acao}
		}
		f.linhaTabela(x, y, 4.2, lc, v, "CCCL", 6.5)
		y += 4.2
	}

	// Coluna direita (86 mm): racao e pesagem.
	x = fichaMargem + 108
	w := 86.0
	y = y0
	f.titulo(x, y, w, 4.2, "RAÇÃO RECEBIDA")
	y += 4.2
	lr := []float64{14, 22, 30, 20}
	f.cabecalhoTabela(x, y, 4.4, lr, []string{"DIA/MÊS", "Nº DA NOTA FISCAL", "TIPO DE RAÇÃO", "PESO"}, 5.4)
	y += 4.4
	rac := d.Racao
	nr := 16
	if rac != nil && len(rac.Recebimentos) > nr {
		nr = len(rac.Recebimentos)
		if nr > 22 {
			nr = 22
		}
	}
	for i := 0; i < nr; i++ {
		var v []string
		if rac != nil && i < len(rac.Recebimentos) {
			m := rac.Recebimentos[i]
			v = []string{m.DataInterna.Format("02/01"), strOu(m.NFNumero), strOu(m.TipoRacao), brNum(m.PesoKg, 0) + " kg"}
		}
		f.linhaTabela(x, y, 3.9, lr, v, "CCLR", 6.3)
		y += 3.9
	}
	// Balanco.
	bal := []struct{ rot, v string }{
		{"FRANGOS PARA CONSUMO PRÓPRIO:", ""}, {"SOBRA DO LOTE ANTERIOR:", ""}, {"TOTAL RECEBIDO:", ""},
		{"TOTAL CONSUMIDO:", ""}, {"SOBRA DESTE LOTE:", ""}, {"DATA INÍCIO CONSUMO RAÇÃO FINAL:", ""},
	}
	if rac != nil {
		if rac.FrangosConsumoProprio > 0 {
			bal[0].v = fmt.Sprintf("%d aves", rac.FrangosConsumoProprio)
		}
		if rac.SobraLoteAnteriorKg > 0 {
			bal[1].v = brNum(rac.SobraLoteAnteriorKg, 0) + " kg"
		}
		if rac.TotalRecebidoKg > 0 {
			bal[2].v = brNum(rac.TotalRecebidoKg, 0) + " kg"
		}
		if rac.TotalConsumidoKg > 0 {
			bal[3].v = brNum(rac.TotalConsumidoKg, 0) + " kg"
			if rac.ConsumoFonte == "registros_diarios" {
				bal[3].v += " (registros diários até agora)"
			}
		}
		bal[4].v = brNumP(rac.SobraDesteLoteKg, 0, " kg")
		bal[5].v = fdataISO(rac.DataInicioRacaoFinal)
	}
	y += 1
	for _, b := range bal {
		p.Rect(x, y, w, 4.3, "D")
		f.rotulo(x+0.4, y, 40, 4.3, b.rot, "L", 5)
		f.fonte("", 6.8)
		f.texto(x+40, y, w-40.5, 4.3, b.v, "L")
		y += 4.3
	}
	// Entre criadores.
	entre := func(tit string, movs []service.MovimentoFicha) {
		y += 1
		f.titulo(x, y, w, 4.2, tit)
		y += 4.2
		le := []float64{16, 50, 20}
		f.cabecalhoTabela(x, y, 3.8, le, []string{"DATA", "NOME DO PARCEIRO", "PESO"}, 5.4)
		y += 3.8
		n := 3
		if len(movs) > n {
			n = len(movs)
			if n > 5 {
				n = 5
			}
		}
		for i := 0; i < n; i++ {
			var v []string
			if i < len(movs) {
				v = []string{movs[i].DataInterna.Format("02/01/06"), strOu(movs[i].Parceiro), brNum(movs[i].PesoKg, 0) + " kg"}
			}
			f.linhaTabela(x, y, 3.9, le, v, "CLR", 6.3)
			y += 3.9
		}
	}
	var recebidos, transferidos []service.MovimentoFicha
	if rac != nil {
		recebidos, transferidos = rac.RecebidosCriadores, rac.TransferidosCriadores
	}
	entre("RAÇÃO RECEBIDA ENTRE CRIADORES", recebidos)
	entre("RAÇÃO TRANSFERIDA ENTRE CRIADORES", transferidos)

	// Pesagem do lote.
	y += 1
	f.titulo(x, y, w, 4.2, "PESAGEM DO LOTE")
	y += 4.2
	lp := []float64{9, 9, 10, 16, 20, 22}
	marca.VerdeBroto.Preencher(p)
	p.Rect(x, y, 28, 3.6, "FD")
	f.rotulo(x, y, 28, 3.6, "IDADE", "C", 5.4)
	cx := x + 28
	for i, rot := range []string{"Nº AVES", "PESO MÉDIO", "CONVERSÃO ALIMENTAR"} {
		p.Rect(cx, y, lp[3+i], 7.2, "FD")
		f.rotuloDuasLinhas(cx, y, lp[3+i], 7.2, rot, 5.4)
		cx += lp[3+i]
	}
	f.cabecalhoTabela(x, y+3.6, 3.6, lp[:3], []string{"Leve", "Pesado", "Real"}, 5.2)
	y += 7.2
	leve, pesado := service.PlanosPesagem[service.PerfilLeve], service.PlanosPesagem[service.PerfilPesado]
	var linhas []service.LinhaPlanoPesagem
	perfil := ""
	if d.Pesagem != nil {
		linhas, perfil = d.Pesagem.Linhas, d.Pesagem.Perfil
	}
	for i := 0; i < len(leve); i++ {
		v := []string{fmt.Sprint(leve[i]), fmt.Sprint(pesado[i]), "", "", "", ""}
		if i < len(linhas) && linhas[i].IdadeReal != nil {
			l := linhas[i]
			v[2] = fmt.Sprint(*l.IdadeReal)
			v[3] = intP(l.Aves, "")
			v[4] = brNumP(l.PesoMedioG, 0, " g")
			v[5] = brNumP(l.CA, 3, "")
		}
		// Destaca a coluna do perfil do lote.
		if perfil == service.PerfilLeve {
			v[0] = "[" + v[0] + "]"
		} else if perfil == service.PerfilPesado {
			v[1] = "[" + v[1] + "]"
		}
		f.linhaTabela(x, y, 4.1, lp, v, "CCCRRR", 6.3)
		y += 4.1
	}
	if d.Pesagem != nil {
		for _, l := range d.Pesagem.Extras {
			if y > 278 {
				break
			}
			f.linhaTabela(x, y, 4.1, lp, []string{"extra", "", intP(l.IdadeReal, ""), intP(l.Aves, ""), brNumP(l.PesoMedioG, 0, " g"), brNumP(l.CA, 3, "")}, "CCCRRR", 6.3)
			y += 4.1
		}
	}
	f.fonte("I", 5)
	if perfil != "" {
		f.texto(x, y+0.2, w, 3, "[ ] = perfil do lote ("+perfil+"); idades programadas a validar com a integradora.", "L")
	}
}

// ── Pagina 3: agua, quimicos, medicamentos, intervalo, ambiente ─────────

func (f *fichaPDF) pagina3() {
	p := f.pdf
	y := f.cabecalho(3)
	d := f.d
	x := fichaMargem

	// Avaliacao do consumo de agua (dia 1..56).
	f.titulo(x, y, fichaLargura, 4.2, "AVALIAÇÃO DO CONSUMO DE ÁGUA")
	hora := "____"
	if d.Ident.HoraLeituraAgua != "" {
		hora = d.Ident.HoraLeituraAgua
	}
	f.fonte("", 5.6)
	marca.Branco.Escrever(p) // sobre a faixa verde do bloco
	f.texto(x+124, y, 69, 4.2, "A leitura deve ser feita diariamente, às "+hora+" horas", "R")
	marca.Tinta.Escrever(p)
	y += 4.2
	gw := fichaLargura / 7
	cols := []float64{6, 11.5, gw - 17.5}
	for g := 0; g < 7; g++ {
		f.cabecalhoTabela(x+float64(g)*gw, y, 5.4, cols, []string{"DIA", "LEITURA HIDRÔMETRO", "CONSUMO M³"}, 4.6)
	}
	y += 5.4
	for r := 0; r < 8; r++ {
		for g := 0; g < 7; g++ {
			dia := g*8 + r + 1
			v := []string{fmt.Sprintf("%dº", dia), "", ""}
			if a, ok := d.Agua[dia]; ok {
				v[1] = brNumP(a.Leitura, 1, "")
				v[2] = brNumP(a.ConsumoM3, 2, "")
			}
			f.linhaTabela(x+float64(g)*gw, y, 3.7, cols, v, "CRR", 5.8)
		}
		y += 3.7
	}
	y += 1.5
	ytopo := y

	// Produtos quimicos (esquerda).
	f.titulo(x, y, 106, 4.2, "PRODUTOS QUÍMICOS")
	y += 4.2
	lq := []float64{14, 36, 18, 16, 22}
	f.cabecalhoTabela(x, y, 5, lq, []string{"DATA", "PRODUTO", "QUANTIDADE", "PARTIDA", "Diluição (quando aplicável)"}, 5.2)
	y += 5
	nq := 6
	if len(d.Quimicos) > nq {
		nq = len(d.Quimicos)
		if nq > 8 {
			nq = 8
		}
	}
	for i := 0; i < nq; i++ {
		var v []string
		if i < len(d.Quimicos) {
			q := d.Quimicos[i]
			qt := brNumP(q.Quantidade, 1, "")
			if qt != "" && q.Unidade != nil {
				qt += " " + *q.Unidade
			}
			v = []string{q.Data.Format("02/01/06"), q.Produto, qt, strOu(q.Partida), strOu(q.Diluicao)}
		}
		f.linhaTabela(x, y, 3.9, lq, v, "CLRCL", 6.2)
		y += 3.9
	}
	y += 1.5
	// Limpeza e desinfeccao durante o intervalo.
	f.titulo(x, y, 106, 4.2, "LIMPEZA E DESINFECÇÃO DO GALPÃO DURANTE O INTERVALO DO LOTE")
	y += 4.2
	iv := d.Intervalo
	des := []struct {
		rot string
		v   *string
	}{{"DATA DA DESINFECÇÃO DO GALPÃO", nil}, {"DATA DA DESINFECÇÃO DO SILO", nil}, {"DATA DA DESINFECÇÃO DA CAIXA D'ÁGUA", nil}}
	if iv != nil {
		des[0].v, des[1].v, des[2].v = iv.DesinfeccaoGalpao, iv.DesinfeccaoSilo, iv.DesinfeccaoCaixaAgua
	}
	for _, it := range des {
		p.Rect(x, y, 66, 4.4, "D")
		f.rotulo(x+0.4, y, 65, 4.4, it.rot, "L", 5.4)
		f.celula(x+66, y, 40, 4.4, fdataISO(it.v), "C", 6.8)
		y += 4.4
	}
	yEsq := y

	// Medicamentos terapeuticos (direita, tabela transposta).
	x2, w2 := fichaMargem+108, 86.0
	y = ytopo
	f.titulo(x2, y, w2, 4.2, "MEDICAMENTOS TERAPÊUTICOS")
	y += 4.2
	nm := 3
	if len(d.Medicamentos) > nm {
		nm = len(d.Medicamentos)
		if nm > 6 {
			nm = 6
		}
	}
	lw := 28.0
	cw := (w2 - lw) / float64(nm)
	rotMed := []string{"Data", "Produto", "Quantidade", "Partida", "Dose", "Data Validade", "Data início administr.",
		"Data término administr.", "Período de Carência", "Médico Veterinário", "Responsável", "Data"}
	alt := (yEsq - y) / float64(len(rotMed))
	if alt < 3.6 {
		alt = 3.6
	}
	for ri, rot := range rotMed {
		marca.VerdeBroto.Preencher(p)
		p.Rect(x2, y, lw, alt, "FD")
		f.fonte("B", 5.2)
		f.texto(x2+0.4, y, lw-0.8, alt, rot, "R")
		for c := 0; c < nm; c++ {
			v := ""
			if c < len(d.Medicamentos) {
				v = valorMedicamento(&d.Medicamentos[c], ri)
			}
			f.celula(x2+lw+float64(c)*cw, y, cw, alt, v, "C", 5.6)
		}
		y += alt
	}
	if y > yEsq {
		yEsq = y
	}
	y = yEsq + 1.5

	// Acoes sobre desvio de temperatura e umidade.
	f.titulo(x, y, fichaLargura, 4.2, "AÇÕES TOMADAS SOBRE DESVIO DE TEMPERATURA E UMIDADE (MARCAR COM X NO EQUIPAMENTO UTILIZADO)")
	y += 4.2
	equip := []struct{ cod, rot string }{{"exaustor", "EXAUSTORES"}, {"nebulizador", "NEBULIZADORES"},
		{"ventilador", "VENTILADORES"}, {"cortina", "CORTINAS"}, {"aquecedor", "AQUECEDORES"}}
	marcas := map[string]map[int]bool{}
	if d.Ambiente != nil {
		for _, dia := range d.Ambiente.Dias {
			for _, a := range dia.Acoes {
				if marcas[a] == nil {
					marcas[a] = map[int]bool{}
				}
				marcas[a][dia.Dia] = true
			}
		}
	}
	labW := 17.0
	dwid := (fichaLargura - labW) / float64(d.DiasFicha)
	for _, e := range equip {
		marca.VerdeBroto.Preencher(p)
		p.Rect(x, y, labW, 3.4, "FD")
		f.rotulo(x+0.3, y, labW-0.6, 3.4, e.rot, "L", 4.8)
		for di := 1; di <= d.DiasFicha; di++ {
			cx := x + labW + float64(di-1)*dwid
			p.Rect(cx, y, dwid, 3.4, "D")
			if marcas[e.cod][di] {
				p.SetLineWidth(0.3)
				p.Line(cx+0.6, y+0.5, cx+dwid-0.6, y+2.9)
				p.Line(cx+dwid-0.6, y+0.5, cx+0.6, y+2.9)
				p.SetLineWidth(0.2)
			}
		}
		y += 3.4
	}
	f.fonte("", 4.6)
	for di := 2; di <= d.DiasFicha; di += 2 {
		f.texto(x+labW+float64(di-1)*dwid-1, y, dwid+2, 2.8, fmt.Sprint(di), "C")
	}
	y += 3.6

	// Graficos de temperatura e umidade.
	y = f.grafico(y, "CONTROLE DIÁRIO DE TEMPERATURA NO GALPÃO", 0, 40, 5, 38, true)
	y = f.grafico(y+0.5, "CONTROLE DIÁRIO DE UMIDADE RELATIVA NO GALPÃO", 0, 100, 10, 27, false)

	// Observacoes do parceiro.
	y += 0.5
	f.rotulo(x, y, 50, 3.5, "OBSERVAÇÕES DO PARCEIRO:", "L", 6)
	n := int((284 - y) / 4.0)
	if n < 2 {
		n = 2
	}
	if d.ObsParceiro != "" {
		f.fonte("", 7)
		p.SetXY(x+34, y)
		p.MultiCell(fichaLargura-34, 4.0, f.tr(f.caber(strings.ReplaceAll(d.ObsParceiro, "\n", " "), (fichaLargura-36)*float64(n))), "", "L", false)
	}
	f.linhasManuscritas(x, y-0.2, fichaLargura, 4.0, n)
}

// valorMedicamento devolve o valor da linha ri da tabela transposta.
func valorMedicamento(m *model.Medicamento, ri int) string {
	switch ri {
	case 0:
		return m.DataInicio.Format("02/01/06")
	case 1:
		return m.Medicamento
	case 2:
		q := brNumP(m.Quantidade, 2, "")
		if q != "" && m.Unidade != nil {
			q += " " + *m.Unidade
		}
		return q
	case 3:
		return strOu(m.Partida)
	case 4:
		return strOu(m.Dosagem)
	case 5:
		return fdataP(m.Validade)
	case 6:
		return m.DataInicio.Format("02/01/06")
	case 7:
		if m.DataFim == nil {
			return ""
		}
		return m.DataFim.Format("02/01/06")
	case 8:
		if m.PeriodoCarenciaDias == nil {
			return ""
		}
		s := fmt.Sprintf("%d dias", *m.PeriodoCarenciaDias)
		if lib := m.LiberacaoEm(); lib != nil {
			s += " (lib. " + lib.Format("02/01") + ")"
		}
		return s
	case 9:
		v := strOu(m.VeterinarioNome)
		if c := strOu(m.VeterinarioCRMV); c != "" {
			v += " CRMV " + c
		}
		return strings.TrimSpace(v)
	case 10:
		return strOu(m.Responsavel)
	}
	return ""
}

// grafico desenha o grafico dia 0..56 (temperatura com a faixa de conforto,
// umidade com a referencia) e devolve o y seguinte.
func (f *fichaPDF) grafico(y float64, titulo string, vmin, vmax, passo, altura float64, temperatura bool) float64 {
	p := f.pdf
	d := f.d
	x := fichaMargem
	f.titulo(x, y, fichaLargura, 4.2, titulo)
	y += 4.6
	x0, x1 := x+7, x+fichaLargura-1
	y0, y1 := y, y+altura
	dias := float64(d.DiasFicha)
	px := func(dia float64) float64 { return x0 + (x1-x0)*dia/dias }
	py := func(v float64) float64 {
		if v < vmin {
			v = vmin
		}
		if v > vmax {
			v = vmax
		}
		return y1 - (y1-y0)*(v-vmin)/(vmax-vmin)
	}
	// Faixa de conforto (temperatura) ou referencia de umidade.
	if temperatura {
		var sup, inf []fpdf.PointType
		for di := 0; di <= d.DiasFicha; di++ {
			lo, hi := service.FaixaConforto(di)
			sup = append(sup, fpdf.PointType{X: px(float64(di)), Y: py(hi)})
			inf = append(inf, fpdf.PointType{X: px(float64(di)), Y: py(lo)})
		}
		poly := append([]fpdf.PointType{}, sup...)
		for i := len(inf) - 1; i >= 0; i-- {
			poly = append(poly, inf[i])
		}
		marca.VerdeBroto.Preencher(p)
		p.Polygon(poly, "F")
	}
	// Grade.
	p.SetDrawColor(200, 200, 200)
	p.SetLineWidth(0.1)
	for di := 0; di <= d.DiasFicha; di++ {
		p.Line(px(float64(di)), y0, px(float64(di)), y1)
	}
	for v := vmin; v <= vmax+0.001; v += passo {
		p.Line(x0, py(v), x1, py(v))
	}
	p.SetDrawColor(0, 0, 0)
	p.SetLineWidth(0.25)
	p.Rect(x0, y0, x1-x0, y1-y0, "D")
	f.fonte("", 4.8)
	for v := vmin; v <= vmax+0.001; v += passo {
		ly := py(v) - 1.4
		if ly < y0-0.3 { // o rotulo do topo nao invade a faixa do titulo
			ly = y0 - 0.3
		}
		f.texto(x, ly, 6.5, 2.8, brNum(v, 0), "R")
	}
	for di := 0; di <= d.DiasFicha; di += 2 {
		f.texto(px(float64(di))-2, y1+0.2, 4, 2.6, fmt.Sprint(di), "C")
	}
	if temperatura {
		marca.VerdeCampo.Tracar(p)
		p.SetLineWidth(0.35)
		for di := 0; di < d.DiasFicha; di++ {
			lo, hi := service.FaixaConforto(di)
			lo2, hi2 := service.FaixaConforto(di + 1)
			p.Line(px(float64(di)), py(hi), px(float64(di+1)), py(hi2))
			p.Line(px(float64(di)), py(lo), px(float64(di+1)), py(lo2))
		}
		f.fonte("B", 5.5)
		marca.VerdeCampo.Escrever(p)
		_, hi40 := service.FaixaConforto(40)
		f.texto(px(36), py(hi40)+0.6, 50, 3, "FAIXA DE CONFORTO DAS AVES", "L")
		marca.Tinta.Escrever(p)
	} else if d.Ambiente != nil {
		p.SetDrawColor(60, 60, 60)
		p.SetLineWidth(0.45)
		ref := d.Ambiente.URReferencia
		p.Line(x0, py(ref), x1, py(ref))
		f.fonte("B", 5)
		f.texto(x1-40, py(ref)-3.2, 40, 3, fmt.Sprintf("REFERÊNCIA %s%%", brNum(ref, 0)), "R")
	}
	// Series: maxima (vermelho) e minima (azul), com pontos.
	serie := func(get func(DiaAmbiente) *float64, r, g, b int) {
		if d.Ambiente == nil {
			return
		}
		p.SetDrawColor(r, g, b)
		p.SetFillColor(r, g, b)
		p.SetLineWidth(0.35)
		var ant *fpdf.PointType
		antDia := -10
		for _, dia := range d.Ambiente.Dias {
			if dia.Dia < 0 || dia.Dia > d.DiasFicha {
				continue
			}
			v := get(dia)
			if v == nil {
				ant = nil
				continue
			}
			pt := fpdf.PointType{X: px(float64(dia.Dia)), Y: py(*v)}
			if ant != nil && dia.Dia == antDia+1 {
				p.Line(ant.X, ant.Y, pt.X, pt.Y)
			}
			p.Circle(pt.X, pt.Y, 0.45, "F")
			ant, antDia = &pt, dia.Dia
		}
	}
	if temperatura {
		serie(func(a DiaAmbiente) *float64 { return a.TempMax }, 200, 40, 40)
		serie(func(a DiaAmbiente) *float64 { return a.TempMin }, 40, 80, 200)
	} else {
		serie(func(a DiaAmbiente) *float64 { return a.UmidMax }, 200, 40, 40)
		serie(func(a DiaAmbiente) *float64 { return a.UmidMin }, 40, 80, 200)
	}
	p.SetDrawColor(0, 0, 0)
	p.SetLineWidth(0.2)
	// Legenda.
	ly := y1 + 2.9
	f.fonte("", 5)
	p.SetFillColor(200, 40, 40)
	p.Circle(x0+1, ly+1.3, 0.6, "F")
	f.texto(x0+2.2, ly, 20, 2.6, "Máxima do dia", "L")
	p.SetFillColor(40, 80, 200)
	p.Circle(x0+22, ly+1.3, 0.6, "F")
	f.texto(x0+23.2, ly, 20, 2.6, "Mínima do dia", "L")
	leg := "Registro manual do dia; sem ele, mínimo e máximo do sensor do galpão."
	if temperatura {
		leg = "Faixa: padrão a validar pelo veterinário. " + leg
	}
	f.texto(x0+44, ly, x1-x0-44, 2.6, leg, "R")
	return ly + 3
}

// ── Pagina 4: avaliacao tecnica, orientacoes, fechamento ───────────────

var resultadoFicha = map[string]string{"ok": "OK", "atencao": "Atenção", "nao_conforme": "Não conf.", "na": "—"}

func (f *fichaPDF) pagina4() {
	p := f.pdf
	y := f.cabecalho(4)
	d := f.d
	x := fichaMargem

	f.titulo(x, y, fichaLargura, 4.2, "AVALIAÇÃO TÉCNICA")
	y += 4.2
	n := len(d.Visitas)
	if n < 8 {
		n = 8
	}
	if n > 12 {
		n = 12
	}
	lw := 44.0
	cw := (fichaLargura - lw) / float64(n)
	lh := 4.1
	linha := func(rot string, valor func(FichaVisita) string, destaque bool) {
		marca.VerdeBroto.Preencher(p)
		p.Rect(x, y, lw, lh, "FD")
		f.rotulo(x+0.4, y, lw-0.8, lh, rot, "L", 5.4)
		for c := 0; c < n; c++ {
			v := ""
			if c < len(d.Visitas) {
				v = valor(d.Visitas[c])
			}
			tam := 6.0
			if destaque {
				tam = 6.4
			}
			f.celulaAjustada(x+lw+float64(c)*cw, y, cw, lh, v, tam)
		}
		y += lh
	}
	linha("DATA DA VISITA", func(v FichaVisita) string { return v.RealizadaEm.Format("02/01/06") }, true)
	linha("HORA DA VISITA", func(v FichaVisita) string { return v.RealizadaEm.Format("15:04") }, true)
	linha("IDADE", func(v FichaVisita) string { return fmt.Sprint(v.IdadeDias) }, true)
	for _, it := range d.ModeloVisita.Itens {
		cod := it.Codigo
		linha(strings.ToUpper(it.Rotulo), func(v FichaVisita) string {
			a, ok := v.Resultados[cod]
			if !ok {
				return ""
			}
			s := resultadoFicha[a.Resultado]
			if obs := strOu(a.Observacao); obs != "" {
				s += " " + obs
			}
			return s
		}, false)
	}
	linha("VISTOS DO TÉCNICO", func(v FichaVisita) string {
		if v.VistoEm == nil {
			return ""
		}
		return "Visto " + v.VistoEm.Format("02/01")
	}, false)
	retiradas := []string{}
	for _, v := range d.Visitas {
		if v.RetiradaEm != nil {
			retiradas = append(retiradas, v.RetiradaEm.Format("02/01/2006 15:04"))
		}
	}
	y += 0.8
	f.rotulo(x, y, 60, 4, "DATA E HORÁRIO DA RETIRADA DE RAÇÃO:", "L", 6)
	f.fonte("", 7)
	f.texto(x+50, y, fichaLargura-50, 4, strings.Join(retiradas, "   ·   "), "L")
	p.SetDrawColor(150, 150, 150)
	p.Line(x+50, y+4, x+fichaLargura, y+4)
	p.SetDrawColor(0, 0, 0)
	y += 6

	// Orientacoes tecnicas.
	f.titulo(x, y, fichaLargura, 4.2, "ORIENTAÇÕES TÉCNICAS")
	y += 4.6
	topo := y
	limite := 222.0
	passo := 4.2
	f.fonte("", 7)
	cortadas := 0
	var dataAnt time.Time
	for _, o := range d.Orientacoes {
		if y+passo > limite {
			cortadas++
			continue
		}
		f.fonte("B", 7)
		if o.Data.Equal(dataAnt) {
			f.texto(x+12, y, 6, passo, "–", "L")
		} else {
			f.texto(x, y, 18, passo, o.Data.Format("02/01/06")+" –", "L")
		}
		dataAnt = o.Data
		f.fonte("", 7)
		p.SetXY(x+18, y)
		linhas := f.quebrar(strings.ReplaceAll(o.Texto, "\n", " "), fichaLargura-19)
		for _, l := range linhas {
			if y+passo > limite {
				break
			}
			p.SetXY(x+18, y)
			p.CellFormat(fichaLargura-18, passo, f.tr(l), "", 0, "L", false, 0, "")
			y += passo
		}
	}
	if cortadas > 0 {
		f.fonte("I", 6)
		f.texto(x, limite-passo, fichaLargura, passo, naoCouberam(cortadas, "orientação", "orientações"), "R")
	}
	f.linhasManuscritas(x, topo-0.4, fichaLargura, passo, int((limite-topo)/passo))

	// Fechamento e assinaturas.
	y = limite + 6
	fech := ""
	if d.Finalizacao != nil {
		fech = fdata(*d.Finalizacao)
	}
	f.fonte("", 8)
	f.texto(x+4, y-4.4, 52, 4, fech, "C")
	p.Line(x+4, y, x+56, y)
	p.Line(x+70, y, x+128, y)
	p.Line(x+140, y, x+192, y)
	f.rotulo(x+4, y+0.4, 52, 3.4, "DATA FECHAMENTO LOTE", "C", 6)
	f.rotulo(x+70, y+0.4, 58, 3.4, "ASSINATURA DO TÉCNICO", "C", 6)
	f.rotulo(x+140, y+0.4, 52, 3.4, "ASSINATURA DO PARCEIRO", "C", 6)
	y += 10
	p.Line(x+70, y, x+128, y)
	f.rotulo(x+60, y+0.4, 78, 3.4, "ASSINATURA DO MÉDICO VETERINÁRIO", "C", 6)
	y += 6

	// Ciencia digital no Granjex (fora do conteudo hasheado).
	f.titulo(x, y, fichaLargura, 4.2, "CIÊNCIA DIGITAL NO GRANJEX (aceite com data e hora; não é assinatura com valor jurídico)")
	y += 4.2
	lc := []float64{26, 74, 26, 34, 34}
	f.cabecalhoTabela(x, y, 3.8, lc, []string{"PAPEL", "NOME", "CRMV", "DATA/HORA", "SITUAÇÃO"}, 5.4)
	y += 3.8
	cien := map[string]LoteCiencia{}
	if !f.op.Canonico {
		for _, c := range d.Ciencias {
			cien[c.Papel] = c
		}
	}
	for _, papel := range []struct{ cod, rot string }{{CienciaTecnico, "Técnico"}, {CienciaParceiro, "Parceiro"}, {CienciaVeterinario, "Médico veterinário"}} {
		v := []string{papel.rot, "", "", "", ""}
		if c, ok := cien[papel.cod]; ok {
			v[1], v[2] = c.Nome, strOu(c.CRMV)
			v[3] = c.CienteEm.In(d.Loc).Format("02/01/2006 15:04")
			v[4] = "Ciente desta versão"
			if f.op.Hash != "" && c.HashDocumento != f.op.Hash {
				v[4] = "Ciente de versão anterior"
			}
		}
		f.linhaTabela(x, y, 4.1, lc, v, "LLCCC", 6.4)
		y += 4.1
	}
	y += 0.8
	f.fonte("", 5.6)
	cod := "Código do documento (SHA-256 da versão canônica desta ficha, sem este quadro):"
	f.texto(x, y, fichaLargura, 3, cod, "L")
	f.fonte("", 6.4)
	hash := ""
	if !f.op.Canonico {
		hash = f.op.Hash
	}
	f.texto(x, y+3, fichaLargura, 3.4, hash, "L")
}

// quebrar divide o texto (UTF-8) em linhas que cabem na largura, medindo o
// texto ja traduzido para a fonte do PDF.
func (f *fichaPDF) quebrar(s string, w float64) []string {
	var out []string
	linha := ""
	for _, p := range strings.Fields(s) {
		cand := p
		if linha != "" {
			cand = linha + " " + p
		}
		if f.pdf.GetStringWidth(f.tr(cand)) <= w || linha == "" {
			linha = cand
			continue
		}
		out = append(out, linha)
		linha = p
	}
	if linha != "" {
		out = append(out, f.caber(linha, w))
	}
	return out
}

// celulaAjustada reduz a fonte (ate 4,4 pt) para o valor caber na celula.
func (f *fichaPDF) celulaAjustada(x, y, w, h float64, valor string, tam float64) {
	f.pdf.Rect(x, y, w, h, "D")
	if valor == "" {
		return
	}
	for tam > 4.4 {
		f.fonte("", tam)
		if f.pdf.GetStringWidth(f.tr(valor)) <= w-1.4 {
			break
		}
		tam -= 0.2
	}
	f.fonte("", tam)
	f.texto(x+0.3, y, w-0.6, h, valor, "C")
}

// naoCouberam: "+ 1 vacina no Granjex que não coube nesta página." /
// "+ 3 vacinas no Granjex que não couberam nesta página."
func naoCouberam(n int, um, varios string) string {
	verbo := "couberam"
	if n == 1 {
		verbo = "coube"
	}
	return "+ " + service.Plural(n, um, varios) + " no Granjex que não " + verbo + " nesta página."
}
