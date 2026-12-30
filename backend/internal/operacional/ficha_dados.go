package operacional

import (
	"errors"
	"sort"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Espelho da Ficha de Acompanhamento do Lote (Onda C2, D134): reune num so
// lugar tudo o que as 4 paginas da ficha da integradora pedem, a partir dos
// servicos das Ondas A a C1. Os dados alimentam o PDF (ficha_pdf.go), o hash
// do dossie (dossie.go) e a completude (ficha_completude.go).

// FichaIdent e o cabecalho da pagina 1.
type FichaIdent struct {
	Parceiro        string
	CodigoParceiro  string
	Localizacao     string
	Municipio       string
	UF              string
	NumeroAviario   string
	Galpao          string
	Cama            *int
	Tecnico         string
	Lote            string
	IntervaloDias   *int
	HoraLeituraAgua string
}

// FichaVacina e uma linha de "Vacinas no incubatorio e campo".
type FichaVacina struct {
	Incubatorio string
	Local       string
	Data        time.Time
	Vacina      string
	Partida     string
	Dose        string
	Fornecedor  string
}

// FichaAgua e um dia da grade do hidrometro.
type FichaAgua struct {
	Leitura   *float64 // m3 acumulado
	ConsumoM3 *float64
}

// FichaCloro e uma linha do controle semanal de cloro e pH.
type FichaCloro struct {
	Data  time.Time
	PPM   float64
	PH    *float64
	Acao  string
	Ponto string
}

// FichaVisita e uma coluna da avaliacao tecnica.
type FichaVisita struct {
	RealizadaEm time.Time // no fuso da granja
	IdadeDias   int
	Tecnico     string
	Resultados  map[string]VisitaAvaliacao
	VistoEm     *time.Time
	RetiradaEm  *time.Time
}

// FichaDados e o conteudo da ficha.
type FichaDados struct {
	LoteID       uuid.UUID
	Loc          *time.Location
	Alojamento   time.Time
	Finalizacao  *time.Time
	AvesAlojadas int
	Ident        FichaIdent
	Recebimento  *LoteRecebimento
	Origens      []LoteOrigem
	Formacao     Formacao
	Vacinas      []FichaVacina
	Mortalidade  service.GradeMortalidade
	Racao        *service.BalancoRacao
	Pesagem      *service.PlanoPesagemRelatorio
	Cloro        []FichaCloro
	Agua         map[int]FichaAgua // dia de vida 1..56
	Quimicos     []ProdutoQuimico
	Medicamentos []model.Medicamento
	Intervalo    *IntervaloLotes
	Ambiente     *Ambiente
	ObsParceiro  string
	ModeloVisita ModeloVisita
	Visitas      []FichaVisita
	Orientacoes  []OrientacaoTecnica
	Ciencias     []LoteCiencia
	EstadoDossie string
	DiasFicha    int // 56: dias da grade de agua e dos graficos
}

// DiasFichaPadrao e o horizonte das grades da ficha (dia 1 a 56).
const DiasFichaPadrao = 56

func strOu(p *string) string {
	if p == nil {
		return ""
	}
	return strings.TrimSpace(*p)
}

// ColetarFicha le o lote e monta o conteudo das 4 paginas.
func ColetarFicha(db *gorm.DB, loteID uuid.UUID) (*FichaDados, error) {
	var l model.Lote
	if err := db.First(&l, "id = ?", loteID).Error; err != nil {
		return nil, err
	}
	loc, err := fusoDoLote(db, &l)
	if err != nil {
		return nil, err
	}
	f := &FichaDados{LoteID: l.ID, Loc: loc, Alojamento: diaUTC(l.DataAlojamento), Finalizacao: l.DataFinalizacao,
		AvesAlojadas: l.Quantidade, ObsParceiro: strOu(l.ObservacoesParceiro), Agua: map[int]FichaAgua{}, DiasFicha: DiasFichaPadrao}

	// Identificacao (D102).
	var id struct {
		Parceiro        string
		CodigoParceiro  *string
		Granja          string
		Cidade          string
		Estado          string
		NumeroAviario   *string
		Galpao          string
		HoraLeituraAgua *string
		Tecnico         *string
	}
	if err := db.Raw(`SELECT u.nome AS parceiro, gr.codigo_parceiro, gr.nome AS granja, COALESCE(gr.cidade, '') AS cidade,
	                         COALESCE(gr.estado, '') AS estado, ga.numero_aviario, ga.nome AS galpao,
	                         to_char(ga.hora_leitura_agua, 'HH24:MI') AS hora_leitura_agua, t.nome AS tecnico
	                  FROM galpaos ga JOIN granjas gr ON gr.id = ga.granja_id JOIN usuarios u ON u.id = gr.usuario_id
	                  LEFT JOIN usuarios t ON t.id = ?
	                  WHERE ga.id = ?`, l.TecnicoID, l.GalpaoID).Scan(&id).Error; err != nil {
		return nil, err
	}
	f.Ident = FichaIdent{Parceiro: id.Parceiro, CodigoParceiro: strOu(id.CodigoParceiro), Localizacao: id.Granja,
		Municipio: id.Cidade, UF: id.Estado, NumeroAviario: strOu(id.NumeroAviario), Galpao: id.Galpao,
		Cama: l.CamaCiclo, Tecnico: strOu(id.Tecnico), Lote: strOu(l.CodigoIntegradora), HoraLeituraAgua: strOu(id.HoraLeituraAgua)}
	if f.Ident.IntervaloDias, err = service.IntervaloDias(db, l.GalpaoID, l.ID, l.DataAlojamento); err != nil {
		return nil, err
	}

	// Recebimento e formacao (D103 a D105).
	if f.Origens, err = origensAtivas(db, l.ID); err != nil {
		return nil, err
	}
	var r LoteRecebimento
	switch err := db.Where("lote_id = ?", l.ID).First(&r).Error; {
	case err == nil:
		f.Recebimento = &r
	case !errors.Is(err, gorm.ErrRecordNotFound):
		return nil, err
	}
	doa := 0
	if f.Recebimento != nil {
		doa = f.Recebimento.MortosChegada
	}
	f.Formacao = CalcularFormacao(f.Origens, doa)

	// Vacinas do incubatorio (primeiro) e do campo (D106).
	var vac []struct {
		Local       string
		Data        time.Time
		Vacina      string
		LoteProduto *string
		Dose        *string
		Fabricante  *string
		Incubatorio *string
	}
	if err := db.Raw(`SELECT v.local, v.data, v.vacina, v.lote_produto, v.dose, v.fabricante, o.incubatorio FROM vacinacoes v LEFT JOIN lote_origens o ON o.id = v.lote_origem_id
	                  WHERE v.lote_id = ? AND v.deleted_at IS NULL
	                  ORDER BY CASE WHEN v.local = 'incubatorio' THEN 0 ELSE 1 END, o.incubatorio NULLS LAST, v.data, v.created_at, v.id`,
		l.ID).Scan(&vac).Error; err != nil {
		return nil, err
	}
	for _, v := range vac {
		inc := strOu(v.Incubatorio)
		if v.Local != "incubatorio" {
			inc = "Campo"
		}
		f.Vacinas = append(f.Vacinas, FichaVacina{Incubatorio: inc, Local: v.Local, Data: v.Data, Vacina: v.Vacina,
			Partida: strOu(v.LoteProduto), Dose: strOu(v.Dose), Fornecedor: strOu(v.Fabricante)})
	}

	// Pagina 2: mortalidade (D111), racao (D112), pesagem (D116), cloro e pH (D120).
	baixas, err := service.BaixasFicha(db, l.ID)
	if err != nil {
		return nil, err
	}
	f.Mortalidade = service.MontarGradeMortalidade(l.DataAlojamento, l.Quantidade, baixas)
	if f.Racao, err = service.BalancoRacaoLote(db, &l); err != nil {
		return nil, err
	}
	if f.Pesagem, err = service.PlanoPesagemDB(db, &l); err != nil {
		return nil, err
	}
	fimLote := f.Alojamento.AddDate(0, 0, 120)
	if l.DataFinalizacao != nil {
		fimLote = diaUTC(*l.DataFinalizacao).AddDate(0, 0, 1)
	}
	var cloros []MedicaoCloro
	if err := db.Where("galpao_id = ? AND medido_em >= ? AND medido_em < ?", l.GalpaoID,
		time.Date(f.Alojamento.Year(), f.Alojamento.Month(), f.Alojamento.Day(), 0, 0, 0, 0, loc),
		time.Date(fimLote.Year(), fimLote.Month(), fimLote.Day(), 0, 0, 0, 0, loc)).
		Order("medido_em, created_at, id").Find(&cloros).Error; err != nil {
		return nil, err
	}
	for _, c := range cloros {
		f.Cloro = append(f.Cloro, FichaCloro{Data: c.MedidoEm.In(loc), PPM: c.PPM, PH: c.PH, Acao: strOu(c.AcaoCorretiva), Ponto: c.Ponto})
	}

	// Pagina 3: agua (D118), quimicos (D122), medicamentos (D121), intervalo (D125), ambiente (D123, D124).
	var aguas []model.WaterConsumption
	if err := db.Where("lote_id = ?", l.ID).Order("data, lido_em NULLS FIRST, created_at, id").Find(&aguas).Error; err != nil {
		return nil, err
	}
	for _, a := range aguas {
		dia := model.DiasEntre(f.Alojamento, a.Data)
		if dia < 1 || dia > f.DiasFicha {
			continue
		}
		cel := f.Agua[dia]
		if a.LeituraHidrometroM3 != nil {
			v := *a.LeituraHidrometroM3
			cel.Leitura = &v
		}
		if a.QuantidadeLitros != nil {
			v := *a.QuantidadeLitros / 1000
			if cel.ConsumoM3 != nil {
				v += *cel.ConsumoM3
			}
			cel.ConsumoM3 = &v
		}
		f.Agua[dia] = cel
	}
	if err := db.Where("lote_id = ?", l.ID).Order("data, created_at, id").Find(&f.Quimicos).Error; err != nil {
		return nil, err
	}
	if err := db.Where("lote_id = ?", l.ID).Order("data_inicio, created_at, id").Find(&f.Medicamentos).Error; err != nil {
		return nil, err
	}
	for i := range f.Medicamentos {
		m := &f.Medicamentos[i]
		if m.VeterinarioNome == nil && m.VeterinarioID != nil {
			var nome string
			if err := db.Raw(`SELECT nome FROM usuarios WHERE id = ?`, *m.VeterinarioID).Row().Scan(&nome); err == nil {
				m.VeterinarioNome = &nome
			}
		}
	}
	if f.Intervalo, err = MontarIntervalo(db, &l); err != nil {
		return nil, err
	}
	if f.Ambiente, err = MontarAmbiente(db, &l); err != nil {
		return nil, err
	}

	// Pagina 4: avaliacao tecnica (D126, D127), orientacoes (D130), fechamento (D132, D133).
	modelo, _ := ModeloVisitaDe("")
	visitas, err := CarregarVisitas(db, l.ID)
	if err != nil {
		return nil, err
	}
	sort.SliceStable(visitas, func(i, j int) bool { return visitas[i].RealizadaEm.Before(visitas[j].RealizadaEm) })
	for _, v := range visitas {
		if m, ok := ModeloVisitaDe(v.Modelo); ok {
			modelo = m
		}
		fv := FichaVisita{RealizadaEm: v.RealizadaEm.In(loc), IdadeDias: v.IdadeDias, Tecnico: v.TecnicoNome,
			Resultados: map[string]VisitaAvaliacao{}}
		for _, a := range v.Avaliacoes {
			fv.Resultados[a.ItemCodigo] = a
		}
		if v.VistoEm != nil {
			t := v.VistoEm.In(loc)
			fv.VistoEm = &t
		}
		if v.RetiradaRacaoEm != nil {
			t := v.RetiradaRacaoEm.In(loc)
			fv.RetiradaEm = &t
		}
		f.Visitas = append(f.Visitas, fv)
	}
	f.ModeloVisita = modelo
	if err := db.Where("lote_id = ?", l.ID).Order("data, created_at, id").Find(&f.Orientacoes).Error; err != nil {
		return nil, err
	}
	if err := db.Where("lote_id = ?", l.ID).Order("ciente_em, papel").Find(&f.Ciencias).Error; err != nil {
		return nil, err
	}
	if f.EstadoDossie, err = EstadoDossie(db, l.ID); err != nil {
		return nil, err
	}
	return f, nil
}
