package operacional

import (
	"bytes"
	"fmt"
	"net/http"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/marca"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/sanidade"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// PDF de auditoria sanitaria (L12): por lote ou por granja. So reune o que foi
// registrado; nao faz diagnostico nem atesta conformidade sanitaria.

// JanelaAuditoriaDias e o periodo padrao dos registros da granja (biosseguridade,
// cloro, pragas e visitantes).
const JanelaAuditoriaDias = 90

type audVacina struct {
	Data        time.Time
	Vacina      string
	LoteProduto *string
	Responsavel *string
}

type audMedicamento struct {
	Nome        string
	Inicio      time.Time
	Fim         *time.Time
	Carencia    int
	LiberacaoEm *time.Time
	Dosagem     *string
}

type audMortalidade struct {
	Causa string
	Aves  int
}

// AudLote e a parte da auditoria de um lote.
type AudLote struct {
	Galpao         string
	Alojamento     time.Time
	Status         string
	AvesAlojadas   int
	Vacinas        []audVacina
	Medicamentos   []audMedicamento
	EmCarencia     bool // na data prevista de abate (ou hoje, se o lote ja foi finalizado)
	DataReferencia time.Time
	MortalidadeTot int
	PorCausa       []audMortalidade
}

type audBiosseg struct {
	Data      time.Time
	Conformes int
	Total     int
	Score     float64
}

type audCloro struct {
	Galpao string
	Data   time.Time
	Ponto  string
	PPM    float64
	Faixa  string
}

type audPragas struct {
	Galpao      string
	Pontos      int
	Inspecoes   int
	ComAtivid   int
	Atrasados   int
	UltimaLimpa *time.Time
}

type audVisitante struct {
	Entrada   time.Time
	Nome      string
	Documento string
	Origem    string
}

// Auditoria e o conjunto de dados do PDF.
type Auditoria struct {
	Titulo     string
	Granja     string
	GeradoEm   time.Time
	De, Ate    time.Time
	Lotes      []AudLote
	Biosseg    []audBiosseg
	Cloro      []audCloro
	Pragas     []audPragas
	Visitantes []audVisitante
	TotalLotes int
	Truncado   bool
}

const maxLotesAuditoria = 30

// ColetarAuditoria le os registros. galpaoIDs vazio = todos os da granja.
func ColetarAuditoria(db *gorm.DB, granjaID uuid.UUID, lote *model.Lote, agora time.Time) (*Auditoria, error) {
	a := &Auditoria{GeradoEm: agora.UTC(), Ate: diaUTC(agora)}
	a.De = a.Ate.AddDate(0, 0, -JanelaAuditoriaDias)
	if err := db.Raw(`SELECT nome FROM granjas WHERE id = ?`, granjaID).Row().Scan(&a.Granja); err != nil {
		return nil, err
	}

	type galpaoRow struct {
		ID   uuid.UUID
		Nome string
	}
	var galpoes []galpaoRow
	var lotes []model.Lote
	if lote != nil {
		a.Titulo = "Auditoria sanitária do lote"
		lotes = []model.Lote{*lote}
		if err := db.Raw(`SELECT id, nome FROM galpaos WHERE id = ?`, lote.GalpaoID).Scan(&galpoes).Error; err != nil {
			return nil, err
		}
		// O periodo dos registros da granja cobre o ciclo inteiro do lote.
		if lote.DataAlojamento.Before(a.De) {
			a.De = diaUTC(lote.DataAlojamento)
		}
		if lote.DataFinalizacao != nil && lote.DataFinalizacao.Before(a.Ate) {
			a.Ate = diaUTC(*lote.DataFinalizacao)
		}
	} else {
		a.Titulo = "Auditoria sanitária da granja"
		if err := db.Raw(`SELECT id, nome FROM galpaos WHERE granja_id = ? AND deleted_at IS NULL ORDER BY nome`, granjaID).Scan(&galpoes).Error; err != nil {
			return nil, err
		}
		var total int64
		db.Raw(`SELECT count(*) FROM lotes l JOIN galpaos g ON g.id = l.galpao_id WHERE g.granja_id = ? AND l.deleted_at IS NULL`, granjaID).Scan(&total)
		a.TotalLotes = int(total)
		if err := db.Raw(`SELECT l.* FROM lotes l JOIN galpaos g ON g.id = l.galpao_id
		   WHERE g.granja_id = ? AND l.deleted_at IS NULL ORDER BY l.data_alojamento DESC LIMIT ?`, granjaID, maxLotesAuditoria).Scan(&lotes).Error; err != nil {
			return nil, err
		}
		a.Truncado = total > int64(len(lotes))
	}
	nomeGalpao := map[uuid.UUID]string{}
	for _, g := range galpoes {
		nomeGalpao[g.ID] = g.Nome
	}

	// Lotes: vacinas, medicamentos (carencia, D26) e mortalidade.
	for _, l := range lotes {
		al := AudLote{Galpao: nomeGalpao[l.GalpaoID], Alojamento: l.DataAlojamento, Status: l.Status, AvesAlojadas: l.Quantidade}
		if al.Galpao == "" {
			db.Raw(`SELECT nome FROM galpaos WHERE id = ?`, l.GalpaoID).Row().Scan(&al.Galpao)
		}
		if err := db.Raw(`SELECT data, vacina, lote_produto, responsavel FROM vacinacoes WHERE lote_id = ? ORDER BY data`, l.ID).Scan(&al.Vacinas).Error; err != nil {
			return nil, err
		}
		var meds []model.Medicamento
		if err := db.Where("lote_id = ?", l.ID).Order("data_inicio").Find(&meds).Error; err != nil {
			return nil, err
		}
		ref := l.DataPrevistaAbate
		if l.DataFinalizacao != nil {
			ref = *l.DataFinalizacao
		}
		al.DataReferencia = ref
		em, lista := sanidade.CalcularCarencia(meds, ref)
		al.EmCarencia = em
		lib := map[uuid.UUID]*time.Time{}
		for _, m := range lista {
			lib[m.ID] = m.LiberacaoEm
		}
		for _, m := range meds {
			am := audMedicamento{Nome: m.Medicamento, Inicio: m.DataInicio, Fim: m.DataFim, Dosagem: m.Dosagem}
			if m.PeriodoCarenciaDias != nil {
				am.Carencia = *m.PeriodoCarenciaDias
			}
			if m.DataFim != nil && am.Carencia > 0 {
				d := diaUTC(*m.DataFim).AddDate(0, 0, am.Carencia)
				am.LiberacaoEm = &d
			}
			al.Medicamentos = append(al.Medicamentos, am)
		}
		if err := db.Raw(`SELECT COALESCE(causa, 'Indefinida') AS causa, sum(quantidade)::int AS aves FROM mortalidades
		   WHERE lote_id = ? AND deleted_at IS NULL GROUP BY 1 ORDER BY 2 DESC`, l.ID).Scan(&al.PorCausa).Error; err != nil {
			return nil, err
		}
		for _, c := range al.PorCausa {
			al.MortalidadeTot += c.Aves
		}
		a.Lotes = append(a.Lotes, al)
	}

	// Biosseguridade e visitantes (granja), no periodo.
	if err := db.Raw(`SELECT data, conformes, total, score FROM biosseguranca_checklists
	   WHERE granja_id = ? AND data BETWEEN ? AND ? ORDER BY data DESC LIMIT 20`, granjaID, a.De, a.Ate).Scan(&a.Biosseg).Error; err != nil {
		return nil, err
	}
	var vis []struct {
		DataEntrada time.Time
		Nome        string
		Documento   *string
		Origem      *string
	}
	if err := db.Raw(`SELECT data_entrada, nome, documento, origem FROM visitantes
	   WHERE granja_id = ? AND data_entrada >= ? AND data_entrada < ? ORDER BY data_entrada DESC LIMIT 100`,
		granjaID, a.De, a.Ate.AddDate(0, 0, 1)).Scan(&vis).Error; err != nil {
		return nil, err
	}
	for _, v := range vis {
		av := audVisitante{Entrada: v.DataEntrada, Nome: v.Nome}
		if v.Documento != nil {
			av.Documento = sanidade.MascararDocumento(*v.Documento) // D62: nunca o documento inteiro
		}
		if v.Origem != nil {
			av.Origem = *v.Origem
		}
		a.Visitantes = append(a.Visitantes, av)
	}

	// Cloro e pragas, por galpao.
	var faixa struct{ Min, Max float64 }
	db.Raw(`SELECT cloro_min_ppm AS min, cloro_max_ppm AS max FROM granjas WHERE id = ?`, granjaID).Scan(&faixa)
	for _, g := range galpoes {
		var cl []audCloro
		if err := db.Raw(`SELECT ? AS galpao, medido_em AS data, ponto, ppm FROM medicoes_cloro
		   WHERE galpao_id = ? AND deleted_at IS NULL AND medido_em >= ? AND medido_em < ? ORDER BY medido_em DESC LIMIT 15`,
			g.Nome, g.ID, a.De, a.Ate.AddDate(0, 0, 1)).Scan(&cl).Error; err != nil {
			return nil, err
		}
		for i := range cl {
			cl[i].Faixa = SemaforoCloro(cl[i].PPM, faixa.Min, faixa.Max)
		}
		a.Cloro = append(a.Cloro, cl...)

		p := audPragas{Galpao: g.Nome}
		db.Raw(`SELECT count(*) FROM pontos_controle_pragas WHERE galpao_id = ? AND deleted_at IS NULL AND ativo`, g.ID).Row().Scan(&p.Pontos)
		db.Raw(`SELECT count(*), count(*) FILTER (WHERE atividade) FROM inspecoes_pragas
		   WHERE galpao_id = ? AND deleted_at IS NULL AND data BETWEEN ? AND ?`, g.ID, a.De, a.Ate).Row().Scan(&p.Inspecoes, &p.ComAtivid)
		db.Raw(`SELECT count(*) FROM pontos_controle_pragas pt WHERE pt.galpao_id = ? AND pt.deleted_at IS NULL AND pt.ativo
		   AND COALESCE((SELECT max(i.data) FROM inspecoes_pragas i WHERE i.ponto_id = pt.id AND i.deleted_at IS NULL), pt.created_at::date)
		       + pt.periodicidade_dias < ?`, g.ID, a.Ate).Row().Scan(&p.Atrasados)
		var u time.Time
		if err := db.Raw(`SELECT max(data) FROM higienizacoes_caixa WHERE galpao_id = ? AND deleted_at IS NULL`, g.ID).Row().Scan(&u); err == nil && !u.IsZero() {
			p.UltimaLimpa = &u
		}
		a.Pragas = append(a.Pragas, p)
	}
	return a, nil
}

func dmy(t time.Time) string { return t.UTC().Format("02/01/2006") }

func dmyp(t *time.Time) string {
	if t == nil {
		return "-"
	}
	return dmy(*t)
}

func sp(s *string) string {
	if s == nil {
		return "-"
	}
	return *s
}

// RenderizarAuditoriaPDF monta o PDF com go-pdf/fpdf (MIT), como o relatorio de
// fechamento, na identidade visual do Granjex (D140, pacote marca).
func RenderizarAuditoriaPDF(a *Auditoria) ([]byte, error) {
	pdf := marca.NovoPDF(a.Titulo, a.GeradoEm)
	marca.AplicarDocumento(pdf, marca.Documento{Titulo: a.Titulo, Margem: 15,
		Subtitulo: fmt.Sprintf("Granja: %s  ·  registros de %s a %s  ·  gerado em %s (UTC)",
			a.Granja, dmy(a.De), dmy(a.Ate), a.GeradoEm.Format("02/01/2006 15:04")),
		Aviso: "Gerado pelo Granjex — documento de apoio; não atesta conformidade sanitária."})
	tr := func(s string) string { return s } // fontes UTF-8: sem traducao
	marca.Fonte(pdf, marca.Texto, "", 8.5)
	marca.CinzaTexto.Escrever(pdf)
	pdf.MultiCell(0, 4.3, tr("Documento de apoio: reúne apenas o que foi registrado no Granjex. Não atesta conformidade sanitária; os limiares de cloro, vazio e pragas estão a validar pelo veterinário."), "", "L", false)
	marca.Tinta.Escrever(pdf)

	secao := func(nome string) {
		pdf.Ln(3)
		marca.Secao(pdf, nome)
		pdf.Ln(0.5)
	}
	linha := func(cols ...string) {
		w := 180.0 / float64(len(cols))
		marca.Linha.Tracar(pdf)
		for _, c := range cols {
			pdf.CellFormat(w, 5.5, marca.Caber(pdf, tr(c), w-1.5), "B", 0, "L", false, 0, "")
		}
		pdf.SetDrawColor(0, 0, 0)
		pdf.Ln(-1)
	}
	vazio := func(msg string) {
		marca.Fonte(pdf, marca.Texto, "I", 9)
		pdf.CellFormat(0, 6, tr(msg), "", 1, "L", false, 0, "")
		marca.Fonte(pdf, marca.Texto, "", 9)
	}

	if a.Truncado {
		vazio(fmt.Sprintf("Mostrando os %d lotes mais recentes de %s.", len(a.Lotes), brNum(float64(a.TotalLotes), 0)))
	}
	for _, l := range a.Lotes {
		secao(fmt.Sprintf("Lote do %s - alojado em %s (%s, %s)", l.Galpao, dmy(l.Alojamento), avesBr(l.AvesAlojadas), l.Status))
		marca.Fonte(pdf, marca.Texto, "B", 9)
		pdf.CellFormat(0, 6, tr("Vacinas"), "", 1, "L", false, 0, "")
		marca.Fonte(pdf, marca.Texto, "", 9)
		if len(l.Vacinas) == 0 {
			vazio("Nenhuma vacinação registrada.")
		}
		for _, v := range l.Vacinas {
			linha(dmy(v.Data), v.Vacina, "lote: "+sp(v.LoteProduto), "resp.: "+sp(v.Responsavel))
		}
		marca.Fonte(pdf, marca.Texto, "B", 9)
		pdf.CellFormat(0, 6, tr("Medicamentos e carência (data de referência "+dmy(l.DataReferencia)+")"), "", 1, "L", false, 0, "")
		marca.Fonte(pdf, marca.Texto, "", 9)
		if len(l.Medicamentos) == 0 {
			vazio("Nenhum medicamento registrado.")
		}
		for _, m := range l.Medicamentos {
			lib := "sem carência"
			if m.Carencia > 0 {
				lib = fmt.Sprintf("carência %d d, liberação %s", m.Carencia, dmyp(m.LiberacaoEm))
				if m.Fim == nil {
					lib = fmt.Sprintf("carência %d d, em tratamento", m.Carencia)
				}
			}
			linha(m.Nome, dmy(m.Inicio)+" a "+dmyp(m.Fim), lib)
		}
		if l.EmCarencia {
			marca.Erro.Escrever(pdf)
			vazio("Atenção: há medicamento em carência na data de referência.")
			marca.Tinta.Escrever(pdf)
		}
		marca.Fonte(pdf, marca.Texto, "B", 9)
		pdf.CellFormat(0, 6, tr("Mortalidade registrada: "+avesBr(l.MortalidadeTot)), "", 1, "L", false, 0, "")
		marca.Fonte(pdf, marca.Texto, "", 9)
		for _, c := range l.PorCausa {
			linha(c.Causa, avesBr(c.Aves))
		}
	}

	secao("Biosseguridade (checklists no período)")
	if len(a.Biosseg) == 0 {
		vazio("Nenhum checklist de biosseguridade no período.")
	}
	for _, b := range a.Biosseg {
		linha(dmy(b.Data), fmt.Sprintf("%d de %d itens conformes", b.Conformes, b.Total), fmt.Sprintf("score %.0f%%", b.Score))
	}

	secao("Cloro da água (medições no período)")
	if len(a.Cloro) == 0 {
		vazio("Nenhuma medição de cloro no período.")
	}
	for _, c := range a.Cloro {
		linha(c.Galpao, dmy(c.Data), c.Ponto, fmt.Sprintf("%.2f ppm (%s)", c.PPM, c.Faixa))
	}

	secao("Pragas e roedores (por galpão)")
	if len(a.Pragas) == 0 {
		vazio("Nenhum galpão.")
	}
	for _, p := range a.Pragas {
		linha(p.Galpao, service.Plural(p.Pontos, "ponto ativo", "pontos ativos")+fmt.Sprintf(", %d atrasados", p.Atrasados),
			service.Plural(p.Inspecoes, "inspeção", "inspeções")+fmt.Sprintf(", %d com atividade", p.ComAtivid), "limpeza da caixa: "+dmyp(p.UltimaLimpa))
	}

	secao("Visitantes (documento mascarado)")
	if len(a.Visitantes) == 0 {
		vazio("Nenhum visitante no período.")
	}
	for _, v := range a.Visitantes {
		linha(dmy(v.Entrada), v.Nome, "doc.: "+v.Documento, v.Origem)
	}

	var buf bytes.Buffer
	if err := pdf.Output(&buf); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}

func (a *API) responderPDF(c *gin.Context, aud *Auditoria, nome string) {
	b, err := RenderizarAuditoriaPDF(aud)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	c.Header("Content-Disposition", fmt.Sprintf(`attachment; filename="%s"`, nome))
	c.Data(http.StatusOK, "application/pdf", b)
}

// AuditoriaLote: GET /lotes/:id/auditoria-sanitaria.pdf
func (a *API) AuditoriaLote(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var granjaID uuid.UUID
	if err := a.DB.Raw(`SELECT granja_id FROM galpaos WHERE id = ?`, l.GalpaoID).Row().Scan(&granjaID); err != nil {
		a.responderErro(c, err)
		return
	}
	aud, err := ColetarAuditoria(a.DB, granjaID, l, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	a.responderPDF(c, aud, "auditoria-sanitaria-lote.pdf")
}

// AuditoriaGranja: GET /granjas/:id/auditoria-sanitaria.pdf
func (a *API) AuditoriaGranja(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	aud, err := ColetarAuditoria(a.DB, g.ID, nil, a.Now())
	if err != nil {
		a.responderErro(c, err)
		return
	}
	a.responderPDF(c, aud, "auditoria-sanitaria-granja.pdf")
}
