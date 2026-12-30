// Package marca reune a identidade visual do Granjex para os PDFs gerados
// pelo backend (D140): logotipo e simbolo (PNG rasterizados dos SVG oficiais
// de flutter_app/assets/brand), cores da marca (tokens de
// flutter_app/lib/core/theme/granjex_tokens.dart), tipografia Inter (texto) e
// Barlow (titulos) em UTF-8, cabecalho, faixa de secao e rodape.
//
// Tudo o que entra no PDF e fixo e embutido (go:embed): imagens e fontes sempre
// com os mesmos bytes e os mesmos nomes de recurso, para o PDF continuar
// deterministico (D135). Nada aqui usa data/hora do relogio.
package marca

import (
	"bytes"
	"embed"
	"strconv"
	"strings"
	"time"

	"github.com/go-pdf/fpdf"
)

//go:embed ativos/*.png fontes/*.ttf
var ativos embed.FS

// Familias registradas por NovoPDF.
const (
	Texto  = "Inter"  // corpo, rotulos e tabelas
	Titulo = "Barlow" // titulos, faixas e numeros de destaque

	imgLogo    = "granjex-horizontal"
	imgSimbolo = "granjex-simbolo"

	// Proporcao (largura/altura) dos PNG, iguais as dos SVG de origem.
	propLogo    = 482.34 / 82.3
	propSimbolo = 100.0 / 85.03
)

// Cor e uma cor RGB da marca.
type Cor struct{ R, G, B int }

// Cores da marca (granjex_tokens.dart). Em impressao preto e branco o verde
// campo vira um cinza escuro (texto branco legivel por cima) e o verde broto um
// cinza muito claro (texto escuro legivel por cima).
var (
	VerdeCampo = Cor{0x1B, 0x6E, 0x3A} // primaria
	VerdeMata  = Cor{0x0E, 0x3B, 0x21} // titulos
	VerdeBroto = Cor{0xE3, 0xF1, 0xE6} // fundo de cabecalho de tabela
	Ambar      = Cor{0xF2, 0xA5, 0x1A} // destaque (nunca texto sobre branco)
	AmbarTexto = Cor{0x8F, 0x4A, 0x00} // ambar para texto
	Tinta      = Cor{0x17, 0x20, 0x1B} // texto principal
	CinzaTexto = Cor{0x52, 0x5D, 0x56} // texto secundario
	CinzaBorda = Cor{0x7A, 0x84, 0x7E}
	Linha      = Cor{0xD3, 0xDA, 0xD5} // divisoria decorativa
	Erro       = Cor{0xB4, 0x23, 0x18}
	Info       = Cor{0x1D, 0x5F, 0xA6}
	Branco     = Cor{0xFF, 0xFF, 0xFF}
)

// Preencher, Tracar e Escrever aplicam a cor ao fundo, ao traco e ao texto.
func (c Cor) Preencher(p *fpdf.Fpdf) { p.SetFillColor(c.R, c.G, c.B) }
func (c Cor) Tracar(p *fpdf.Fpdf)    { p.SetDrawColor(c.R, c.G, c.B) }
func (c Cor) Escrever(p *fpdf.Fpdf)  { p.SetTextColor(c.R, c.G, c.B) }

// NovoPDF cria um A4 retrato em mm com as fontes e imagens da marca
// registradas, metadados do Granjex, catalogo ordenado e a data de criacao
// informada (use uma data do conteudo, nunca o relogio, quando o PDF precisar
// ser deterministico).
func NovoPDF(titulo string, criadoEm time.Time) *fpdf.Fpdf {
	p := fpdf.New("P", "mm", "A4", "")
	p.SetTitle(titulo, true)
	p.SetAuthor("Granjex", true)
	p.SetCreator("Granjex", true)
	p.SetProducer("Granjex", true)
	p.SetCreationDate(criadoEm)
	p.SetModificationDate(criadoEm)
	p.SetCatalogSort(true)
	for _, f := range []struct{ familia, estilo, arquivo string }{
		{Texto, "", "Inter-Regular.ttf"},
		{Texto, "B", "Inter-SemiBold.ttf"},
		{Titulo, "B", "Barlow-Bold.ttf"},
	} {
		b, err := ativos.ReadFile("fontes/" + f.arquivo)
		if err != nil {
			p.SetError(err)
			return p
		}
		p.AddUTF8FontFromBytes(f.familia, f.estilo, b)
	}
	for _, nome := range []string{imgLogo, imgSimbolo} {
		b, err := ativos.ReadFile("ativos/" + nome + ".png")
		if err != nil {
			p.SetError(err)
			return p
		}
		p.RegisterImageOptionsReader(nome, fpdf.ImageOptions{ImageType: "PNG"}, bytes.NewReader(b))
	}
	Tinta.Escrever(p)
	return p
}

// Fonte seleciona a familia da marca. O estilo "I" (que a marca nao usa) cai
// no regular, para o texto nunca sair numa fonte sem acentos; a Barlow so
// existe em negrito.
func Fonte(p *fpdf.Fpdf, familia, estilo string, tam float64) {
	estilo = strings.ReplaceAll(strings.ToUpper(estilo), "I", "")
	estilo = strings.ReplaceAll(estilo, "U", "")
	if familia == Titulo {
		estilo = "B"
	}
	p.SetFont(familia, estilo, tam)
}

// Logo desenha o logotipo horizontal com altura h e devolve a largura.
func Logo(p *fpdf.Fpdf, x, y, h float64) float64 {
	w := h * propLogo
	p.ImageOptions(imgLogo, x, y, w, h, false, fpdf.ImageOptions{ImageType: "PNG"}, 0, "")
	return w
}

// Simbolo desenha o simbolo (versao para tamanhos pequenos) com altura h e
// devolve a largura.
func Simbolo(p *fpdf.Fpdf, x, y, h float64) float64 {
	w := h * propSimbolo
	p.ImageOptions(imgSimbolo, x, y, w, h, false, fpdf.ImageOptions{ImageType: "PNG"}, 0, "")
	return w
}

// Ajustar reduz o tamanho da fonte (ate min) para s caber em w.
func Ajustar(p *fpdf.Fpdf, familia, estilo string, tam, min float64, s string, w float64) float64 {
	for tam > min {
		Fonte(p, familia, estilo, tam)
		if p.GetStringWidth(s) <= w {
			return tam
		}
		tam -= 0.25
	}
	Fonte(p, familia, estilo, min)
	return min
}

// Filete desenha a linha da marca (verde com um trecho ambar a esquerda)
// abaixo do cabecalho.
func Filete(p *fpdf.Fpdf, x, y, w float64) {
	p.SetLineWidth(0.5)
	VerdeCampo.Tracar(p)
	p.Line(x, y, x+w, y)
	Ambar.Tracar(p)
	p.SetLineWidth(0.9)
	p.Line(x, y, x+16, y)
	p.SetLineWidth(0.2)
	p.SetDrawColor(0, 0, 0)
}

// Faixa e a faixa de titulo de bloco: fundo verde campo e texto branco em
// Barlow (em preto e branco, cinza escuro com texto branco).
func Faixa(p *fpdf.Fpdf, x, y, w, h float64, texto, alinha string, tam float64) {
	VerdeCampo.Preencher(p)
	VerdeCampo.Tracar(p)
	p.Rect(x, y, w, h, "FD")
	pad := 1.6
	tam = Ajustar(p, Titulo, "B", tam, 4, texto, w-2*pad)
	Branco.Escrever(p)
	p.SetXY(x+pad, y)
	p.CellFormat(w-2*pad, h, texto, "", 0, alinha, false, 0, "")
	Tinta.Escrever(p)
	p.SetDrawColor(0, 0, 0)
}

// Documento configura um PDF de texto corrido (relatorios) com o cabecalho e o
// rodape da marca em todas as paginas.
type Documento struct {
	Titulo    string // titulo do documento (cabecalho)
	Subtitulo string // linha abaixo do titulo (granja, periodo, data...)
	Aviso     string // texto do rodape
	Margem    float64
}

// AplicarDocumento define margens, cabecalho e rodape em p e adiciona a
// primeira pagina. O conteudo comeca logo abaixo do cabecalho.
func AplicarDocumento(p *fpdf.Fpdf, d Documento) {
	m := d.Margem
	if m == 0 {
		m = 15
	}
	larg := 210 - 2*m
	topo := m + 15.5
	p.SetMargins(m, topo, m)
	p.SetAutoPageBreak(true, 16)
	p.AliasNbPages("{nb}")
	p.SetHeaderFuncMode(func() {
		Logo(p, m, m, 9)
		Ajustar(p, Titulo, "B", 13, 8, d.Titulo, larg-62)
		VerdeMata.Escrever(p)
		p.SetXY(m+60, m-0.5)
		p.CellFormat(larg-60, 6.5, d.Titulo, "", 0, "R", false, 0, "")
		if d.Subtitulo != "" {
			Ajustar(p, Texto, "", 7.5, 5, d.Subtitulo, larg-62)
			CinzaTexto.Escrever(p)
			p.SetXY(m+60, m+6)
			p.CellFormat(larg-60, 4, d.Subtitulo, "", 0, "R", false, 0, "")
		}
		Tinta.Escrever(p)
		Filete(p, m, m+12, larg)
		p.SetXY(m, topo)
	}, true)
	p.SetFooterFunc(func() {
		Rodape(p, m, larg, 297-11, d.Aviso, "Página "+strconv.Itoa(p.PageNo())+"/{nb}")
	})
	p.AddPage()
}

// Rodape desenha o rodape da marca em y: divisoria, simbolo pequeno, aviso a
// esquerda e o texto da direita (pagina, codigo de conferencia).
func Rodape(p *fpdf.Fpdf, x, w, y float64, aviso, direita string) {
	Linha.Tracar(p)
	p.SetLineWidth(0.25)
	p.Line(x, y, x+w, y)
	p.SetLineWidth(0.2)
	p.SetDrawColor(0, 0, 0)
	sw := Simbolo(p, x, y+1.2, 3.6)
	Fonte(p, Texto, "B", 6.5)
	wd := p.GetStringWidth(direita) + 1
	CinzaTexto.Escrever(p)
	p.SetXY(x+w-wd, y+1)
	p.CellFormat(wd, 4, direita, "", 0, "R", false, 0, "")
	Ajustar(p, Texto, "", 6.5, 4.5, aviso, w-wd-sw-4)
	p.SetXY(x+sw+1.5, y+1)
	p.CellFormat(w-wd-sw-3, 4, aviso, "", 0, "L", false, 0, "")
	Tinta.Escrever(p)
}

// Secao escreve a faixa de secao em texto corrido (largura total).
func Secao(p *fpdf.Fpdf, texto string) {
	l, _, r, b := p.GetMargins()
	pw, ph := p.GetPageSize()
	if p.GetY()+7+12 > ph-b { // nao deixa a faixa sozinha no pe da pagina
		p.AddPage()
	}
	y := p.GetY()
	Faixa(p, l, y, pw-l-r, 6.5, texto, "L", 10.5)
	p.SetXY(l, y+6.5)
	Fonte(p, Texto, "", 9)
}

// Caber corta s com reticencias para caber em w na fonte atual.
func Caber(p *fpdf.Fpdf, s string, w float64) string {
	if p.GetStringWidth(s) <= w {
		return s
	}
	r := []rune(s)
	for len(r) > 0 && p.GetStringWidth(string(r)+"…") > w {
		r = r[:len(r)-1]
	}
	return string(r) + "…"
}
