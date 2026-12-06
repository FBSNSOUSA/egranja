package service

import (
	"bytes"
	"fmt"
	"strings"

	"github.com/go-pdf/fpdf"
)

// RenderizarFechamentoPDF monta o PDF do relatorio de fechamento (REQ-004)
// com github.com/go-pdf/fpdf (MIT). As fontes padrao do PDF usam cp1252; o
// tradutor converte os acentos do texto em UTF-8.
func RenderizarFechamentoPDF(d *FechamentoData) ([]byte, error) {
	pdf := fpdf.New("P", "mm", "A4", "")
	pdf.SetTitle("Relatório de fechamento de lote", true)
	pdf.SetAuthor("Granjex", true)
	pdf.SetMargins(15, 15, 15)
	pdf.SetAutoPageBreak(true, 15)
	tr := pdf.UnicodeTranslatorFromDescriptor("")
	pdf.AddPage()

	pdf.SetFont("Helvetica", "B", 16)
	titulo := "Relatório de Fechamento de Lote"
	if d.Provisorio {
		titulo = "Relatório Parcial do Lote (lote em andamento)"
	}
	pdf.CellFormat(0, 9, tr(titulo), "", 1, "L", false, 0, "")
	pdf.SetFont("Helvetica", "", 9)
	pdf.SetTextColor(90, 90, 90)
	pdf.CellFormat(0, 5, tr("Granjex - gerado em "+d.GeradoEm.Format("02/01/2006 15:04")+" (UTC)"), "", 1, "L", false, 0, "")
	pdf.SetTextColor(0, 0, 0)
	pdf.Ln(3)

	secao := func(nome string) {
		pdf.Ln(2)
		pdf.SetFont("Helvetica", "B", 11)
		pdf.SetFillColor(230, 240, 230)
		pdf.CellFormat(0, 7, tr(nome), "", 1, "L", true, 0, "")
		pdf.SetFont("Helvetica", "", 10)
	}
	linha := func(rotulo, valor string) {
		pdf.SetFont("Helvetica", "", 10)
		pdf.CellFormat(75, 6, tr(rotulo), "B", 0, "L", false, 0, "")
		pdf.SetFont("Helvetica", "B", 10)
		pdf.CellFormat(0, 6, tr(valor), "B", 1, "R", false, 0, "")
	}
	num := func(v float64, casas int) string {
		s := fmt.Sprintf("%.*f", casas, v)
		inteiro, dec := s, ""
		if i := strings.IndexByte(s, '.'); i >= 0 {
			inteiro, dec = s[:i], s[i+1:]
		}
		neg := strings.HasPrefix(inteiro, "-")
		inteiro = strings.TrimPrefix(inteiro, "-")
		var b strings.Builder
		for i, c := range inteiro {
			if i > 0 && (len(inteiro)-i)%3 == 0 {
				b.WriteByte('.')
			}
			b.WriteRune(c)
		}
		out := b.String()
		if neg {
			out = "-" + out
		}
		if dec != "" {
			out += "," + dec
		}
		return out
	}
	opt := func(v *float64, casas int, suf string) string {
		if v == nil {
			return "-"
		}
		return num(*v, casas) + suf
	}

	secao("Identificação")
	if d.Granja != "" {
		linha("Granja", d.Granja)
	}
	linha("Galpão", d.Galpao)
	if d.Linhagem != "" {
		linha("Linhagem / sexo", d.Linhagem+" / "+d.Sexo)
	}
	linha("Alojamento", d.DataAlojamento.Format("02/01/2006"))
	if d.DataFinalizacao != nil {
		linha("Finalização (abate)", d.DataFinalizacao.Format("02/01/2006"))
	}
	linha("Aves alojadas", num(float64(d.AvesAlojadas), 0))

	if f := d.Oficial; f != nil {
		secao("Indicadores oficiais do abate")
		linha("Idade ao abate", fmt.Sprintf("%d dias", f.IdadeDias))
		linha("Aves entregues", num(float64(f.AvesEntregues), 0))
		linha("Peso entregue", num(float64(f.PesoEntregueG)/1000, 1)+" kg")
		linha("Peso médio entregue", num(f.PesoMedioEntregueG/1000, 3)+" kg")
		linha("Viabilidade (entregues / alojadas)", num(f.ViabilidadePct, 2)+" %")
		linha("Mortalidade registrada", fmt.Sprintf("%s aves (%s %%)", num(float64(f.MortalidadeRegistrada), 0), num(f.MortalidadePct, 2)))
		linha("Ração recebida", num(f.RacaoRecebidaKg, 1)+" kg")
		linha("Sobra de ração", num(f.SobraRacaoKg, 1)+" kg")
		linha("Consumo líquido", num(f.ConsumoLiquidoKg, 1)+" kg")
		linha("GPD", opt(f.GPDG, 1, " g/dia"))
		linha("Conversão alimentar (CA)", opt(f.CA, 3, ""))
		linha("Eficiência alimentar (IEA)", opt(f.IEA, 3, ""))
		iep := opt(f.IEP, 1, "")
		if f.ClassificacaoIEP != nil {
			iep += " (" + *f.ClassificacaoIEP + ")"
		}
		linha("IEP", iep)
		if f.DensidadeKgM2 != nil {
			linha("Densidade de abate", num(*f.DensidadeKgM2, 1)+" kg/m²")
		}
		if f.CarenciaJustificativa != nil {
			linha("Abate em carência - justificativa", "ver abaixo")
			pdf.SetFont("Helvetica", "I", 9)
			pdf.MultiCell(0, 5, tr(*f.CarenciaJustificativa), "", "L", false)
		}
	}

	if ind := d.Indicadores; ind != nil {
		titulo := "Indicadores zootécnicos (última pesagem)"
		if ind.IdadePesagem != nil {
			titulo = fmt.Sprintf("Indicadores zootécnicos (pesagem do dia %d)", *ind.IdadePesagem)
		}
		secao(titulo)
		linha("Dias de vida", fmt.Sprintf("%d", ind.DiasDeVida))
		linha("Aves vivas", num(float64(ind.AvesVivas), 0))
		linha("Mortalidade", fmt.Sprintf("%s aves (%s %%)", num(float64(ind.MortalidadeTotal), 0), num(ind.MortalidadePct, 2)))
		linha("Viabilidade", num(ind.Viabilidade, 2)+" %")
		linha("Peso médio", opt(ind.UltimoPesoMedio, 0, " g"))
		pad := opt(ind.PesoPadraoG, 0, " g")
		if ind.DesvioPesoPct != nil {
			pad += " (" + num(*ind.DesvioPesoPct, 1) + " %)"
		}
		linha("Peso padrão da linhagem (desvio)", pad)
		if ind.CVPct != nil {
			linha("CV / uniformidade", opt(ind.CVPct, 1, " %")+" / "+opt(ind.UniformidadePct, 1, " %"))
		}
		linha("GPD", opt(ind.GPD, 1, " g/dia"))
		linha("CA / IEA", opt(ind.ICA, 3, "")+" / "+opt(ind.IEA, 3, ""))
		iep := opt(ind.IEP, 1, "")
		if ind.ClassificacaoIEP != nil {
			iep += " (" + *ind.ClassificacaoIEP + ")"
		}
		linha("IEP", iep)
		linha("Consumo de ração", opt(ind.ConsumoTotalRacaoKg, 1, " kg"))
		if ind.CurvaReferencia != nil {
			ref := *ind.CurvaReferencia
			if ind.CurvaStatus != nil {
				ref += " (" + *ind.CurvaStatus + ")"
			}
			linha("Curva de referência", ref)
		}
	}

	secao("Consumo e financeiro")
	linha("Consumo de água", num(d.ConsumoAguaL, 0)+" L")
	linha("Custo total", "R$ "+num(d.CustoTotal, 2))
	linha("Receita", "R$ "+num(d.Receita, 2))
	linha("Resultado", "R$ "+num(d.Resultado, 2))

	pdf.Ln(4)
	pdf.SetFont("Helvetica", "I", 8)
	pdf.SetTextColor(90, 90, 90)
	pdf.MultiCell(0, 4, tr("Fórmulas (especificação §5.1): CA = ração consumida / peso vivo total; GPD = (peso médio - peso inicial) / idade; "+
		"IEP = GPD x viabilidade / (CA x 10). No fechamento, CA e IEP usam aves e peso entregues e o consumo líquido (recebida - sobra)."), "", "L", false)

	if pdf.Err() {
		return nil, pdf.Error()
	}
	var buf bytes.Buffer
	if err := pdf.Output(&buf); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}
