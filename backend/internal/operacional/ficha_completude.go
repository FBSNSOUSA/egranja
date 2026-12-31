package operacional

import (
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"gorm.io/gorm"
)

// Completude da ficha por pagina (Onda C2, D136): o que ja foi lancado e o
// que falta, pelo que ja e devido na idade do lote. Itens que so existem se
// acontecerem (medicamento, racao entre criadores, acoes de ambiente) sao
// "opcional"; o que so vem no fechamento (sobra, data de fechamento,
// ciencias) e "depois" enquanto o lote esta ativo. So "falta" e "parcial"
// contam como pendencia (e para o alerta "ficha incompleta", D138).

func init() {
	service.CompletudeFichaFn = func(db *gorm.DB, lote *model.Lote, hoje time.Time) (*service.CompletudeFicha, error) {
		d, err := ColetarFicha(db, lote.ID)
		if err != nil {
			return nil, err
		}
		return CalcularCompletude(d, lote, hoje), nil
	}
}

func pInt(v int) *int { return &v }

func item(chave, rotulo, situacao, detalhe string) service.ItemCompletude {
	return service.ItemCompletude{Chave: chave, Rotulo: rotulo, Situacao: situacao, Detalhe: detalhe}
}

// contagem classifica feitos x esperados.
func contagem(chave, rotulo string, feitos, esperados int, unidade string) service.ItemCompletude {
	it := service.ItemCompletude{Chave: chave, Rotulo: rotulo, Feitos: pInt(feitos), Esperados: pInt(esperados)}
	switch {
	case esperados <= 0 && feitos > 0:
		it.Situacao = service.ItemFichaOK
	case esperados <= 0:
		it.Situacao = service.ItemFichaDepois
	case feitos >= esperados:
		it.Situacao = service.ItemFichaOK
	case feitos > 0:
		it.Situacao = service.ItemFichaParcial
	default:
		it.Situacao = service.ItemFichaFalta
	}
	it.Detalhe = fmt.Sprintf("%d de %d %s", feitos, esperados, unidade)
	if esperados <= 0 {
		it.Detalhe = fmt.Sprintf("%d %s", feitos, unidade)
	}
	return it
}

// CalcularCompletude avalia a ficha na data hoje (funcao pura sobre os dados).
func CalcularCompletude(d *FichaDados, lote *model.Lote, hoje time.Time) *service.CompletudeFicha {
	ref := diaUTC(hoje)
	finalizado := d.Finalizacao != nil
	if finalizado && diaUTC(*d.Finalizacao).Before(ref) {
		ref = diaUTC(*d.Finalizacao)
	}
	idade := model.DiasEntre(d.Alojamento, ref)
	if idade < 0 {
		idade = 0
	}
	c := &service.CompletudeFicha{DiasParaAbate: model.DiasEntre(diaUTC(hoje), diaUTC(lote.DataPrevistaAbate))}

	// Pagina 1.
	id := d.Ident
	var faltaId []string
	for _, x := range []struct{ v, nome string }{{id.CodigoParceiro, "código do parceiro"}, {id.NumeroAviario, "nº do aviário"},
		{id.Municipio, "município"}, {id.Tecnico, "técnico"}, {id.Lote, "nº do lote"}} {
		if x.v == "" {
			faltaId = append(faltaId, x.nome)
		}
	}
	if id.Cama == nil {
		faltaId = append(faltaId, "nº da cama")
	}
	ident := item("identificacao", "Identificação", service.ItemFichaOK, "")
	switch {
	case len(faltaId) == 6:
		ident.Situacao, ident.Detalhe = service.ItemFichaFalta, "falta: "+strings.Join(faltaId, ", ")
	case len(faltaId) > 0:
		ident.Situacao, ident.Detalhe = service.ItemFichaParcial, "falta: "+strings.Join(faltaId, ", ")
	}
	receb := item("recebimento", "Recebimento dos pintos", service.ItemFichaFalta, "")
	if d.Recebimento != nil {
		receb.Situacao = service.ItemFichaOK
		receb.Detalhe = service.Plural(d.Recebimento.MortosChegada, "pinto morto", "pintos mortos") + " na chegada"
	}
	form := item("formacao", "Formação do lote", service.ItemFichaFalta, "")
	if len(d.Origens) > 0 {
		form.Situacao = service.ItemFichaOK
		form.Detalhe = fmt.Sprintf("%s, %s aves alojadas", service.Plural(len(d.Origens), "origem", "origens"), brNum(float64(d.Formacao.Alojada), 0))
	}
	incub, campo := 0, 0
	for _, v := range d.Vacinas {
		if v.Local == "incubatorio" {
			incub++
		} else {
			campo++
		}
	}
	vac := item("vacinas", "Vacinas no incubatório e campo", service.ItemFichaFalta, "")
	if incub > 0 {
		vac.Situacao = service.ItemFichaOK
	}
	vac.Detalhe = fmt.Sprintf("%d do incubatório, %d de campo", incub, campo)
	c.Paginas = append(c.Paginas, service.PaginaCompletude{Pagina: 1, Titulo: "Identificação e formação do lote",
		Itens: []service.ItemCompletude{ident, receb, form, vac}})

	// Pagina 2.
	mort := item("mortalidade", "Mortalidade diária", service.ItemFichaOK, "")
	registros := 0
	for _, s := range d.Mortalidade.Semanas {
		for _, l := range s.Linhas {
			for _, v := range l.Dias {
				if v > 0 {
					registros++
				}
			}
		}
	}
	mort.Detalhe = fmt.Sprintf("%s em %s de dia × tipo", avesBr(d.Mortalidade.Total), service.Plural(registros, "lançamento", "lançamentos"))
	if registros == 0 {
		mort.Situacao = service.ItemFichaFalta
		if idade < 2 {
			mort.Situacao = service.ItemFichaDepois
		}
	}
	racao := item("racao_recebida", "Ração recebida", service.ItemFichaFalta, "")
	if d.Racao != nil && len(d.Racao.Recebimentos) > 0 {
		racao.Situacao = service.ItemFichaOK
		racao.Detalhe = fmt.Sprintf("%s, %s kg", service.Plural(len(d.Racao.Recebimentos), "entrega", "entregas"), brNum(d.Racao.RecebidoFabricaKg, 0))
	}
	bal := item("balanco_racao", "Balanço de ração (sobra deste lote)", service.ItemFichaDepois, "no fechamento")
	if d.Racao != nil && d.Racao.SobraDesteLoteKg != nil {
		bal.Situacao, bal.Detalhe = service.ItemFichaOK, ""
	} else if finalizado {
		bal.Situacao, bal.Detalhe = service.ItemFichaFalta, "falta a sobra deste lote"
	}
	entre := item("racao_criadores", "Ração entre criadores", service.ItemFichaOpcional, "só se houver")
	if d.Racao != nil && len(d.Racao.RecebidosCriadores)+len(d.Racao.TransferidosCriadores) > 0 {
		entre.Situacao, entre.Detalhe = service.ItemFichaOK, ""
	}
	feitas, devidas := 0, 0
	if d.Pesagem != nil {
		for _, l := range d.Pesagem.Linhas {
			prevista, _ := time.Parse(layoutData, l.DataPrevista)
			switch {
			case l.Situacao == "realizada":
				feitas++
				devidas++
			case prevista.Before(ref):
				devidas++
			}
		}
	}
	pes := contagem("pesagens", "Pesagens programadas", feitas, devidas, "pesagens devidas")
	semanas := idade / 7
	if semanas > service.SemanasFicha {
		semanas = service.SemanasFicha
	}
	comCloro := map[int]bool{}
	for _, cl := range d.Cloro {
		s := model.DiasEntre(d.Alojamento, time.Date(cl.Data.Year(), cl.Data.Month(), cl.Data.Day(), 0, 0, 0, 0, time.UTC)) / 7
		if s < semanas {
			comCloro[s] = true
		}
	}
	cloro := contagem("cloro_ph", "Cloro e pH semanal", len(comCloro), semanas, "semanas")
	c.Paginas = append(c.Paginas, service.PaginaCompletude{Pagina: 2, Titulo: "Mortalidade, ração e pesagem",
		Itens: []service.ItemCompletude{mort, racao, bal, entre, pes, cloro}})

	// Pagina 3. A leitura de hoje ainda pode ser feita: conta ate ontem.
	diasAgua := idade - 1
	if finalizado {
		diasAgua = idade
	}
	if diasAgua > d.DiasFicha {
		diasAgua = d.DiasFicha
	}
	lidos := 0
	for dia := range d.Agua {
		if dia <= diasAgua {
			lidos++
		}
	}
	agua := contagem("hidrometro", "Consumo de água (hidrômetro)", lidos, diasAgua, "dias")
	quim := item("produtos_quimicos", "Produtos químicos", service.ItemFichaOpcional, "nenhum lançado")
	if len(d.Quimicos) > 0 {
		quim.Situacao, quim.Detalhe = service.ItemFichaOK, service.Plural(len(d.Quimicos), "produto", "produtos")
	}
	med := item("medicamentos", "Medicamentos terapêuticos", service.ItemFichaOpcional, "nenhum lançado")
	if len(d.Medicamentos) > 0 {
		med.Situacao, med.Detalhe = service.ItemFichaOK, service.Plural(len(d.Medicamentos), "medicamento", "medicamentos")
	}
	inter := item("intervalo", "Limpeza e desinfecção no intervalo", service.ItemFichaOK, "")
	if d.Intervalo != nil && len(d.Intervalo.Pendentes) > 0 {
		nomes := map[string]string{"galpao": "galpão", "silo": "silo", "caixa_agua": "caixa d'água"}
		var f []string
		for _, p := range d.Intervalo.Pendentes {
			f = append(f, nomes[p])
		}
		inter.Situacao, inter.Detalhe = service.ItemFichaParcial, "falta: "+strings.Join(f, ", ")
		if len(d.Intervalo.Pendentes) == 3 {
			inter.Situacao = service.ItemFichaFalta
		}
	}
	diasAmb := idade - 1
	if finalizado {
		diasAmb = idade
	}
	if diasAmb > d.DiasFicha {
		diasAmb = d.DiasFicha
	}
	comTemp, foraFaixa, acoes := 0, 0, 0
	if d.Ambiente != nil {
		for _, dia := range d.Ambiente.Dias {
			if dia.Dia >= 0 && dia.Dia <= diasAmb && (dia.TempMin != nil || dia.TempMax != nil) {
				comTemp++
			}
			if dia.Desvio != "" {
				foraFaixa++
			}
			acoes += len(dia.Acoes)
		}
	}
	amb := contagem("temperatura_umidade", "Temperatura e umidade diárias", comTemp, diasAmb+1, "dias")
	if diasAmb < 0 {
		amb = contagem("temperatura_umidade", "Temperatura e umidade diárias", comTemp, 0, "dias")
	}
	acao := item("acoes_ambiente", "Ações sobre desvio de temperatura e umidade", service.ItemFichaOpcional,
		service.Plural(foraFaixa, "dia", "dias")+" fora da faixa, "+service.Plural(acoes, "ação", "ações"))
	if acoes > 0 {
		acao.Situacao = service.ItemFichaOK
	}
	c.Paginas = append(c.Paginas, service.PaginaCompletude{Pagina: 3, Titulo: "Água, sanidade e ambiente",
		Itens: []service.ItemCompletude{agua, quim, med, inter, amb, acao}})

	// Pagina 4.
	vistos := 0
	for _, v := range d.Visitas {
		if v.VistoEm != nil {
			vistos++
		}
	}
	vis := item("visitas", "Avaliação técnica (visitas)", service.ItemFichaFalta, "nenhuma visita")
	switch {
	case len(d.Visitas) > 0 && vistos < len(d.Visitas):
		vis.Situacao, vis.Detalhe = service.ItemFichaParcial, service.Plural(len(d.Visitas), "visita", "visitas")+fmt.Sprintf(", %d sem visto do técnico", len(d.Visitas)-vistos)
	case len(d.Visitas) > 0:
		vis.Situacao, vis.Detalhe = service.ItemFichaOK, service.Plural(len(d.Visitas), "visita", "visitas")+" com visto"
	case idade < 7:
		vis.Situacao = service.ItemFichaDepois
	}
	ori := item("orientacoes", "Orientações técnicas", service.ItemFichaOpcional, "nenhuma")
	if len(d.Orientacoes) > 0 {
		ori.Situacao, ori.Detalhe = service.ItemFichaOK, service.Plural(len(d.Orientacoes), "orientação", "orientações")
	}
	fech := item("fechamento", "Data de fechamento do lote", service.ItemFichaDepois, "no fechamento")
	if finalizado {
		fech.Situacao, fech.Detalhe = service.ItemFichaOK, fdata(*d.Finalizacao)
	}
	papeis := map[string]bool{}
	for _, ci := range d.Ciencias {
		papeis[ci.Papel] = true
	}
	cien := contagem("ciencias", "Ciências do técnico, parceiro e veterinário", len(papeis), 3, "ciências")
	if !finalizado && len(papeis) < 3 {
		cien.Situacao = service.ItemFichaDepois
	}
	c.Paginas = append(c.Paginas, service.PaginaCompletude{Pagina: 4, Titulo: "Avaliação técnica e fechamento",
		Itens: []service.ItemCompletude{vis, ori, fech, cien}})
	c.Totalizar()
	return c
}

// ── Handlers ────────────────────────────────────────────────────────────

// FichaCompletudeHTTP: GET /lotes/:id/ficha/completude
func (a *API) FichaCompletudeHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	d, err := ColetarFicha(a.DB, l.ID)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	loc := d.Loc
	if loc == nil {
		loc = time.UTC
	}
	dto.RespondSuccess(c, http.StatusOK, CalcularCompletude(d, l, model.DataCivil(a.Now(), loc)))
}

// avesBr escreve a quantidade de aves com milhar pt-BR e concordância:
// "1 ave", "25.000 aves".
func avesBr(n int) string {
	if n == 1 {
		return "1 ave"
	}
	return brNum(float64(n), 0) + " aves"
}
