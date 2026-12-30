package operacional

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
)

// Foto de anotacao das paginas da ficha e da e-GTA (Onda C2, D137): GTA de
// entrada, recebimento dos pintos, cloro e pH, hidrometro, medicamento e
// avaliacao tecnica (matriz + orientacoes). Como nos tipos da D101, a rota so
// PROPOE: cada bloco ja vem com os nomes e os valores aceitos pelo sync
// (gta, lote_recebimento, medicao_cloro, consumo_agua, medicamento, visita_tecnica e
// orientacao_tecnica) e a lista "confira" do que pede conferencia.

// Novos tipos de documento.
const (
	DocGTA               = "gta"
	DocRecebimentoPintos = "recebimento_pintos"
	DocCloroPH           = "cloro_ph"
	DocHidrometro        = "hidrometro"
	DocMedicamento       = "medicamento"
	DocAvaliacao         = "avaliacao_tecnica"
)

// Modelos de papel reconhecidos pelo cabecalho.
const (
	ModeloFichaIntegradora = "PLAN_AGR_9014"
	ModeloEGTA             = "e-GTA"
)

// Limites por documento.
const (
	maxCloroDocumento       = 20
	maxHidrometroDocumento  = 56
	maxMedicamentoDocumento = 10
	maxVisitasDocumento     = 12
	maxOrientacoesDocumento = 40
	maxVacinasGTA           = 20
)

// TiposDaPagina: o que cada pagina da ficha pode conter (o primeiro e o padrao).
var TiposDaPagina = map[int][]string{
	1: {DocRecebimentoPintos},
	2: {DocMortalidade, DocRecebimento, DocPesagem, DocCloroPH},
	3: {DocHidrometro, DocMedicamento},
	4: {DocAvaliacao},
}

var (
	rePaginaFicha = regexp.MustCompile(`([1-4])\s*/\s*4`)
	reHora        = regexp.MustCompile(`(\d{1,2})\s*[:hH.]\s*(\d{2})`)
	reHoraSo      = regexp.MustCompile(`^(\d{1,2})\s*[hH]?$`)
)

// DetectarPagina reconhece o papel pelo cabecalho (ou pelo texto lido):
// "PLAN_AGR_9014 ... x/4" e a pagina x da ficha; "GUIA DE TRANSITO ANIMAL"
// (ou "e-GTA") e a guia. Devolve o modelo e a pagina (0 = sem pagina).
func DetectarPagina(cabecalho, texto string) (string, int) {
	for _, s := range []string{cabecalho, texto} {
		n := normalizar(s)
		if n == "" {
			continue
		}
		if strings.Contains(n, "guia de transito animal") || strings.Contains(n, "e-gta") {
			return ModeloEGTA, 0
		}
		if strings.Contains(n, "plan_agr_9014") || strings.Contains(n, "plan agr 9014") || strings.Contains(n, "ficha de acompanhamento do lote") {
			pag := 0
			if m := rePaginaFicha.FindStringSubmatch(n); m != nil {
				pag, _ = strconv.Atoi(m[1])
			}
			return ModeloFichaIntegradora, pag
		}
	}
	return "", 0
}

// ── Blocos normalizados ─────────────────────────────────────────────────

// GTAVacinaLida e uma vacinacao declarada na guia.
type GTAVacinaLida struct {
	Vacina string `json:"vacina"`
	Data   string `json:"data,omitempty"`
}

// GTALida e a e-GTA de entrada dos pintos (payload da entidade gta do sync).
type GTALida struct {
	Direcao                          string          `json:"direcao"`
	Numero                           string          `json:"numero,omitempty"`
	Status                           string          `json:"status,omitempty"`
	EmissorNome                      string          `json:"emissor_nome,omitempty"`
	Finalidade                       string          `json:"finalidade,omitempty"`
	MeioTransporte                   string          `json:"meio_transporte,omitempty"`
	Lacre                            string          `json:"lacre,omitempty"`
	MunicipioEmissao                 string          `json:"municipio_emissao,omitempty"`
	DataEmissao                      string          `json:"data_emissao,omitempty"`
	Validade                         string          `json:"validade,omitempty"`
	Placa                            string          `json:"placa,omitempty"`
	Especie                          string          `json:"especie,omitempty"`
	Categoria                        string          `json:"categoria,omitempty"`
	ProcedenciaDocumento             string          `json:"procedencia_documento,omitempty"`
	ProcedenciaNome                  string          `json:"procedencia_nome,omitempty"`
	ProcedenciaEstabelecimento       string          `json:"procedencia_estabelecimento,omitempty"`
	ProcedenciaPropriedade           string          `json:"procedencia_propriedade,omitempty"`
	ProcedenciaCodigoEstabelecimento string          `json:"procedencia_codigo_estabelecimento,omitempty"`
	ProcedenciaNucleoMapa            string          `json:"procedencia_nucleo_mapa,omitempty"`
	ProcedenciaUF                    string          `json:"procedencia_uf,omitempty"`
	DestinoDocumento                 string          `json:"destino_documento,omitempty"`
	DestinoNome                      string          `json:"destino_nome,omitempty"`
	DestinoEstabelecimento           string          `json:"destino_estabelecimento,omitempty"`
	DestinoUF                        string          `json:"destino_uf,omitempty"`
	Machos                           *int            `json:"machos"`
	Femeas                           *int            `json:"femeas"`
	Quantidade                       int             `json:"quantidade"`
	Vacinacoes                       []GTAVacinaLida `json:"vacinacoes"`
	Observacoes                      string          `json:"observacoes,omitempty"`
	CodigoAutenticidade              string          `json:"codigo_autenticidade,omitempty"`
	Confira                          []string        `json:"confira"`
}

// RecebimentoPintosLido e o recebimento dos pintos (payload de lote_recebimento).
type RecebimentoPintosLido struct {
	Data                     string   `json:"data"`
	CarregamentoEm           string   `json:"carregamento_em,omitempty"` // AAAA-MM-DDTHH:MM (hora da granja)
	ChegadaEm                string   `json:"chegada_em,omitempty"`
	TempPinteiraCarregamento *float64 `json:"temp_pinteira_carregamento"`
	TempPinteiraChegada      *float64 `json:"temp_pinteira_chegada"`
	PessoasDescarregamento   *int     `json:"pessoas_descarregamento"`
	TempAviario              *float64 `json:"temp_aviario"`
	PesoMedioPintoG          *float64 `json:"peso_medio_pinto_g"`
	MortosChegada            int      `json:"mortos_chegada"`
	Uniformidade             string   `json:"uniformidade,omitempty"` // bom | regular | ruim
	Aspecto                  string   `json:"aspecto,omitempty"`
	RacaoComedouro           *bool    `json:"racao_comedouro"`
	CampanulasLigadas        *bool    `json:"campanulas_ligadas"`
	AguaBebedouro            *bool    `json:"agua_bebedouro"`
	Placa                    string   `json:"placa,omitempty"`
	Motorista                string   `json:"motorista,omitempty"`
	Observacao               string   `json:"observacao,omitempty"`
	Lido                     bool     `json:"lido"`
	Confira                  []string `json:"confira"`
}

// CloroLido e uma linha do controle semanal de cloro e pH (payload de medicao_cloro).
type CloroLido struct {
	Data          string   `json:"data"`
	Ponto         string   `json:"ponto"`
	PPM           float64  `json:"ppm"`
	PH            *float64 `json:"ph"`
	AcaoCorretiva string   `json:"acao_corretiva,omitempty"`
	Confira       []string `json:"confira"`
}

// HidrometroLido e um dia da grade de agua (payload de consumo_agua).
type HidrometroLido struct {
	Data                string   `json:"data"`
	Dia                 *int     `json:"dia"`
	LeituraHidrometroM3 *float64 `json:"leitura_hidrometro_m3"`
	QuantidadeLitros    *float64 `json:"quantidade_litros"`
	Confira             []string `json:"confira"`
}

// MedicamentoLido e um medicamento terapeutico (payload de medicamento).
type MedicamentoLido struct {
	DataInicio          string   `json:"data_inicio"`
	DataFim             string   `json:"data_fim,omitempty"`
	Medicamento         string   `json:"medicamento"`
	Dosagem             string   `json:"dosagem,omitempty"`
	Quantidade          *float64 `json:"quantidade"`
	Unidade             string   `json:"unidade,omitempty"` // kg g L mL un dose
	Partida             string   `json:"partida,omitempty"`
	Validade            string   `json:"validade,omitempty"`
	PeriodoCarenciaDias *int     `json:"periodo_carencia_dias"`
	VeterinarioNome     string   `json:"veterinario_nome,omitempty"`
	VeterinarioCRMV     string   `json:"veterinario_crmv,omitempty"`
	Responsavel         string   `json:"responsavel,omitempty"`
	Confira             []string `json:"confira"`
}

// AvaliacaoItemLido e um item da matriz (payload de visita_tecnica.avaliacoes).
type AvaliacaoItemLido struct {
	ItemCodigo string `json:"item_codigo"`
	Resultado  string `json:"resultado"` // ok | atencao | nao_conforme | na
	Observacao string `json:"observacao,omitempty"`
	Marca      string `json:"marca,omitempty"` // o que estava escrito
}

// VisitaLida e uma coluna da avaliacao tecnica.
type VisitaLida struct {
	Data            string              `json:"data"`
	Hora            string              `json:"hora"`
	RealizadaEm     string              `json:"realizada_em"` // RFC 3339 no fuso da granja
	IdadeDias       *int                `json:"idade_dias"`
	Avaliacoes      []AvaliacaoItemLido `json:"avaliacoes"`
	Visto           bool                `json:"visto"`
	RetiradaRacaoEm string              `json:"retirada_racao_em,omitempty"`
	Confira         []string            `json:"confira"`
}

// OrientacaoLida e uma orientacao tecnica por data (payload de orientacao_tecnica).
type OrientacaoLida struct {
	Data    string   `json:"data"`
	Texto   string   `json:"texto"`
	Confira []string `json:"confira"`
}

// AvaliacaoLida e a pagina 4: visitas (colunas) e orientacoes.
type AvaliacaoLida struct {
	Modelo      string           `json:"modelo"`
	Visitas     []VisitaLida     `json:"visitas"`
	Orientacoes []OrientacaoLida `json:"orientacoes"`
}

// ── JSON da IA ──────────────────────────────────────────────────────────

type iaGTA struct {
	Numero                           string    `json:"numero"`
	Status                           string    `json:"status"`
	EmitidoPor                       string    `json:"emitido_por"`
	Finalidade                       string    `json:"finalidade"`
	MeioTransporte                   string    `json:"meio_transporte"`
	Lacre                            string    `json:"lacre"`
	MunicipioEmissao                 string    `json:"municipio_emissao"`
	Emissao                          string    `json:"emissao"`
	Validade                         string    `json:"validade"`
	Placa                            string    `json:"placa"`
	Descricao                        string    `json:"descricao"`
	ProcedenciaDocumento             string    `json:"procedencia_documento"`
	ProcedenciaNome                  string    `json:"procedencia_nome"`
	ProcedenciaEstabelecimento       string    `json:"procedencia_estabelecimento"`
	ProcedenciaPropriedade           string    `json:"procedencia_propriedade"`
	ProcedenciaCodigoEstabelecimento string    `json:"procedencia_codigo_estabelecimento"`
	ProcedenciaNucleoMapa            string    `json:"procedencia_nucleo_mapa"`
	ProcedenciaUF                    string    `json:"procedencia_uf"`
	DestinoDocumento                 string    `json:"destino_documento"`
	DestinoNome                      string    `json:"destino_nome"`
	DestinoEstabelecimento           string    `json:"destino_estabelecimento"`
	DestinoUF                        string    `json:"destino_uf"`
	Machos                           numFlex   `json:"machos"`
	Femeas                           numFlex   `json:"femeas"`
	Total                            numFlex   `json:"total"`
	Vacinacoes                       []iaVacGT `json:"vacinacoes"`
	Observacoes                      string    `json:"observacoes"`
	CodigoAutenticidade              string    `json:"codigo_autenticidade"`
	Duvidosos                        []string  `json:"duvidosos"`
}

type iaVacGT struct {
	Vacina string `json:"vacina"`
	Data   string `json:"data"`
}

type iaRecebimentoPintos struct {
	Data                     string   `json:"data"`
	HoraCarregamento         string   `json:"hora_carregamento"`
	TempPinteiraCarregamento numFlex  `json:"temp_pinteira_carregamento"`
	HoraChegada              string   `json:"hora_chegada"`
	TempPinteiraChegada      numFlex  `json:"temp_pinteira_chegada"`
	PessoasDescarregamento   numFlex  `json:"pessoas_descarregamento"`
	PesoMedioPinto           numFlex  `json:"peso_medio_pinto"`
	TempAviario              numFlex  `json:"temp_aviario"`
	PintosMortos             numFlex  `json:"pintos_mortos"`
	Uniformidade             string   `json:"uniformidade"`
	Aspecto                  string   `json:"aspecto"`
	RacaoComedouro           *bool    `json:"racao_comedouro"`
	CampanulasLigadas        *bool    `json:"campanulas_ligadas"`
	AguaBebedouro            *bool    `json:"agua_bebedouro"`
	Placa                    string   `json:"placa"`
	Motorista                string   `json:"motorista"`
	Observacao               string   `json:"observacao"`
	Duvidosos                []string `json:"duvidosos"`
}

type iaCloro struct {
	Data      string   `json:"data"`
	PPM       numFlex  `json:"ppm"`
	PH        numFlex  `json:"ph"`
	Acao      string   `json:"acao_corretiva"`
	Duvidosos []string `json:"duvidosos"`
}

type iaHidrometro struct {
	Dia       numFlex  `json:"dia"`
	Data      string   `json:"data"`
	Leitura   numFlex  `json:"leitura"`
	ConsumoM3 numFlex  `json:"consumo_m3"`
	Duvidosos []string `json:"duvidosos"`
}

type iaMedicamento struct {
	Data          string   `json:"data"`
	Produto       string   `json:"produto"`
	Quantidade    numFlex  `json:"quantidade"`
	Unidade       string   `json:"unidade"`
	Partida       string   `json:"partida"`
	Dose          string   `json:"dose"`
	Validade      string   `json:"validade"`
	DataInicio    string   `json:"data_inicio"`
	DataTermino   string   `json:"data_termino"`
	Carencia      numFlex  `json:"carencia_dias"`
	Veterinario   string   `json:"veterinario"`
	CRMV          string   `json:"crmv"`
	Responsavel   string   `json:"responsavel"`
	Duvidosos     []string `json:"duvidosos"`
	VeterinarioNm string   `json:"veterinario_nome"`
}

type iaItemAvaliacao struct {
	Item      string `json:"item"`
	Marca     string `json:"marca"`
	Resultado string `json:"resultado"`
}

type iaVisita struct {
	Data      string            `json:"data"`
	Hora      string            `json:"hora"`
	Idade     numFlex           `json:"idade"`
	Itens     []iaItemAvaliacao `json:"itens"`
	Visto     *bool             `json:"visto"`
	Retirada  string            `json:"retirada_racao"`
	Duvidosos []string          `json:"duvidosos"`
}

type iaOrientacao struct {
	Data  string `json:"data"`
	Texto string `json:"texto"`
}

type iaAvaliacao struct {
	Visitas     []iaVisita     `json:"visitas"`
	Orientacoes []iaOrientacao `json:"orientacoes"`
}

// ── Normalizacao ────────────────────────────────────────────────────────

var ufPorNome = map[string]string{
	"acre": "AC", "alagoas": "AL", "amapa": "AP", "amazonas": "AM", "bahia": "BA", "ceara": "CE", "distrito federal": "DF",
	"espirito santo": "ES", "goias": "GO", "maranhao": "MA", "mato grosso do sul": "MS", "mato grosso": "MT",
	"minas gerais": "MG", "para": "PA", "paraiba": "PB", "parana": "PR", "pernambuco": "PE", "piaui": "PI",
	"rio de janeiro": "RJ", "rio grande do norte": "RN", "rio grande do sul": "RS", "rondonia": "RO", "roraima": "RR",
	"santa catarina": "SC", "sao paulo": "SP", "sergipe": "SE", "tocantins": "TO",
}

var ufsValidas = func() map[string]bool {
	m := map[string]bool{}
	for _, uf := range ufPorNome {
		m[uf] = true
	}
	return m
}()

// ufDe aceita a sigla ("PR") ou o nome do estado ("PARANA (4111803-Jacarezinho)").
func ufDe(s string) (string, bool) {
	t := strings.TrimSpace(s)
	if t == "" {
		return "", true
	}
	if len(t) == 2 && ufsValidas[strings.ToUpper(t)] {
		return strings.ToUpper(t), true
	}
	n := normalizar(t)
	if i := strings.IndexAny(n, "(-0123456789"); i > 0 {
		n = strings.TrimSpace(n[:i])
	}
	// O nome mais longo primeiro ("mato grosso do sul" antes de "mato grosso").
	melhor := ""
	for nome := range ufPorNome {
		if strings.HasPrefix(n, nome) && len(nome) > len(melhor) {
			melhor = nome
		}
	}
	if melhor != "" {
		return ufPorNome[melhor], true
	}
	return "", false
}

func soDigitos(s string, max int) string {
	var b strings.Builder
	for _, r := range s {
		if r >= '0' && r <= '9' {
			b.WriteRune(r)
		}
	}
	return cortar(b.String(), max)
}

// dataOpcional le a data; vazia = "" (sem conferencia).
func dataOpcional(s string, ref ReferenciaDocumento, campo string, c *confira, futuroOK bool) string {
	if strings.TrimSpace(s) == "" {
		return ""
	}
	t, ok := lerData(s, ref.Hoje)
	if !ok {
		c.add(campo)
		return ""
	}
	if !futuroOK && t.After(ref.Hoje) {
		c.add(campo)
	}
	return t.Format(layoutData)
}

// horaDe le "15:00", "15h", "02.30", "2:30" (HH:MM).
func horaDe(s string) (int, int, bool) {
	s = strings.TrimSpace(s)
	if m := reHora.FindStringSubmatch(s); m != nil {
		h, _ := strconv.Atoi(m[1])
		mi, _ := strconv.Atoi(m[2])
		if h < 24 && mi < 60 {
			return h, mi, true
		}
	}
	if m := reHoraSo.FindStringSubmatch(s); m != nil {
		h, _ := strconv.Atoi(m[1])
		if h < 24 {
			return h, 0, true
		}
	}
	return 0, 0, false
}

func faixa(n numFlex, min, max float64) (*float64, bool) {
	if !n.ok {
		return nil, true
	}
	v := math.Round(n.v*100) / 100
	return &v, v >= min && v <= max
}

func qualidade(s string) (string, bool) {
	n := normalizar(strings.TrimSpace(s))
	switch {
	case n == "":
		return "", true
	case strings.HasPrefix(n, "bo") || n == "b" || n == "otimo" || n == "excelente":
		return "bom", true
	case strings.HasPrefix(n, "reg") || n == "r":
		return "regular", true
	case strings.HasPrefix(n, "ru") || n == "m" || strings.HasPrefix(n, "mau") || strings.HasPrefix(n, "pess"):
		return "ruim", true
	}
	return "", false
}

func normalizarGTA(g *iaGTA, ref ReferenciaDocumento) GTALida {
	var c confira = []string{}
	out := GTALida{Direcao: "entrada", Vacinacoes: []GTAVacinaLida{}}
	out.Numero = cortar(g.Numero, 40)
	out.Status = cortar(g.Status, 40)
	out.EmissorNome = cortar(g.EmitidoPor, 200)
	out.Finalidade = cortar(g.Finalidade, 100)
	out.MeioTransporte = cortar(g.MeioTransporte, 40)
	out.Lacre = cortar(g.Lacre, 40)
	out.MunicipioEmissao = cortar(g.MunicipioEmissao, 100)
	out.DataEmissao = dataOpcional(g.Emissao, ref, "data_emissao", &c, false)
	if out.DataEmissao == "" {
		c.add("data_emissao")
	}
	out.Validade = dataOpcional(g.Validade, ref, "validade", &c, true)
	out.Placa = strings.ToUpper(strings.ReplaceAll(cortar(g.Placa, 10), " ", ""))
	desc := normalizar(g.Descricao)
	out.Especie = "Galinha"
	if desc != "" && !strings.Contains(desc, "galinha") && !strings.Contains(desc, "frango") && !strings.Contains(desc, "ave") {
		out.Especie = cortar(g.Descricao, 60)
		c.add("especie")
	}
	out.Categoria = "Aves de 1 dia"
	if strings.Contains(desc, ",") {
		out.Categoria = cortar(strings.TrimSpace(g.Descricao[strings.Index(g.Descricao, ",")+1:]), 100)
	}
	out.ProcedenciaDocumento = soDigitos(g.ProcedenciaDocumento, 18)
	out.ProcedenciaNome = cortar(g.ProcedenciaNome, 200)
	out.ProcedenciaEstabelecimento = cortar(g.ProcedenciaEstabelecimento, 200)
	out.ProcedenciaPropriedade = cortar(g.ProcedenciaPropriedade, 40)
	out.ProcedenciaCodigoEstabelecimento = cortar(g.ProcedenciaCodigoEstabelecimento, 40)
	out.ProcedenciaNucleoMapa = cortar(g.ProcedenciaNucleoMapa, 40)
	out.DestinoDocumento = soDigitos(g.DestinoDocumento, 18)
	out.DestinoNome = cortar(g.DestinoNome, 200)
	out.DestinoEstabelecimento = cortar(g.DestinoEstabelecimento, 200)
	var ok bool
	if out.ProcedenciaUF, ok = ufDe(g.ProcedenciaUF); !ok {
		c.add("procedencia_uf")
	}
	if out.DestinoUF, ok = ufDe(g.DestinoUF); !ok {
		c.add("destino_uf")
	}
	inteiro := func(n numFlex, campo string) *int {
		if !n.ok {
			return nil
		}
		if n.v < 0 || n.v > 1e6 || n.v != math.Trunc(n.v) {
			c.add(campo)
		}
		v := int(math.Round(math.Abs(n.v)))
		return &v
	}
	out.Machos, out.Femeas = inteiro(g.Machos, "machos"), inteiro(g.Femeas, "femeas")
	total := inteiro(g.Total, "quantidade")
	soma := 0
	if out.Machos != nil {
		soma += *out.Machos
	}
	if out.Femeas != nil {
		soma += *out.Femeas
	}
	switch {
	case out.Machos != nil || out.Femeas != nil:
		out.Quantidade = soma
		if total != nil && *total != soma {
			c.add("quantidade")
		}
	case total != nil:
		out.Quantidade = *total
	}
	if out.Quantidade <= 0 {
		c.add("quantidade")
	}
	for _, v := range g.Vacinacoes {
		if len(out.Vacinacoes) >= maxVacinasGTA {
			break
		}
		nome := cortar(v.Vacina, 120)
		if nome == "" {
			continue
		}
		out.Vacinacoes = append(out.Vacinacoes, GTAVacinaLida{Vacina: nome, Data: dataOpcional(v.Data, ref, "vacinacoes", &c, false)})
	}
	out.Observacoes = cortar(g.Observacoes, 2000)
	out.CodigoAutenticidade = strings.ReplaceAll(cortar(g.CodigoAutenticidade, 80), " ", "")
	if out.Numero == "" {
		c.add("numero")
	}
	duvidosos(g.Duvidosos, map[string]string{"numero": "numero", "emissao": "data_emissao", "data_emissao": "data_emissao",
		"validade": "validade", "placa": "placa", "lacre": "lacre", "machos": "machos", "femeas": "femeas", "total": "quantidade",
		"quantidade": "quantidade", "procedencia_nome": "procedencia_nome", "destino_nome": "destino_nome",
		"codigo_autenticidade": "codigo_autenticidade", "vacinacoes": "vacinacoes"}, &c)
	out.Confira = c
	return out
}

func normalizarRecebimentoPintos(r *iaRecebimentoPintos, ref ReferenciaDocumento) RecebimentoPintosLido {
	var c confira = []string{}
	out := RecebimentoPintosLido{Lido: true}
	data := ref.Alojamento
	if strings.TrimSpace(r.Data) != "" {
		if t, ok := lerData(r.Data, ref.Hoje); ok {
			data = t
			if !ref.Alojamento.IsZero() && !t.Equal(ref.Alojamento) {
				c.add("data") // o recebimento e o dia do alojamento
			}
		} else {
			c.add("data")
		}
	}
	if data.IsZero() {
		data = ref.Hoje
	}
	out.Data = data.Format(layoutData)
	hc, mc, okC := horaDe(r.HoraCarregamento)
	hg, mg, okG := horaDe(r.HoraChegada)
	if okG {
		out.ChegadaEm = fmt.Sprintf("%sT%02d:%02d", out.Data, hg, mg)
	} else if strings.TrimSpace(r.HoraChegada) != "" {
		c.add("chegada_em")
	}
	if okC {
		dc := data
		// Carregou a tarde e chegou de madrugada: o carregamento foi na vespera.
		if okG && hc*60+mc > hg*60+mg {
			dc = data.AddDate(0, 0, -1)
		}
		out.CarregamentoEm = fmt.Sprintf("%sT%02d:%02d", dc.Format(layoutData), hc, mc)
	} else if strings.TrimSpace(r.HoraCarregamento) != "" {
		c.add("carregamento_em")
	}
	var ok bool
	if out.TempPinteiraCarregamento, ok = faixa(r.TempPinteiraCarregamento, -10, 60); !ok {
		c.add("temp_pinteira_carregamento")
		out.TempPinteiraCarregamento = nil
	}
	if out.TempPinteiraChegada, ok = faixa(r.TempPinteiraChegada, -10, 60); !ok {
		c.add("temp_pinteira_chegada")
		out.TempPinteiraChegada = nil
	}
	if out.TempAviario, ok = faixa(r.TempAviario, -10, 60); !ok {
		c.add("temp_aviario")
		out.TempAviario = nil
	}
	if r.PessoasDescarregamento.ok {
		v := int(math.Round(r.PessoasDescarregamento.v))
		if v >= 0 && v <= 100 {
			out.PessoasDescarregamento = &v
		} else {
			c.add("pessoas_descarregamento")
		}
	}
	if r.PesoMedioPinto.ok && r.PesoMedioPinto.v > 0 {
		g := r.PesoMedioPinto.v
		if g < 1 { // "0,047" = kg
			g *= 1000
		}
		g = math.Round(g*10) / 10
		if g > 0 && g <= 200 {
			out.PesoMedioPintoG = &g
			if g < 25 || g > 70 {
				c.add("peso_medio_pinto_g")
			}
		} else {
			c.add("peso_medio_pinto_g")
		}
	}
	if r.PintosMortos.ok {
		v := int(math.Round(r.PintosMortos.v))
		if v >= 0 {
			out.MortosChegada = v
		}
		if ref.AvesLote > 0 && float64(v) > float64(ref.AvesLote)*0.05 {
			c.add("mortos_chegada")
		}
	}
	if out.Uniformidade, ok = qualidade(r.Uniformidade); !ok {
		c.add("uniformidade")
	}
	if out.Aspecto, ok = qualidade(r.Aspecto); !ok {
		c.add("aspecto")
	}
	out.RacaoComedouro, out.CampanulasLigadas, out.AguaBebedouro = r.RacaoComedouro, r.CampanulasLigadas, r.AguaBebedouro
	out.Placa = strings.ToUpper(strings.ReplaceAll(cortar(r.Placa, 10), " ", ""))
	out.Motorista = cortar(r.Motorista, 120)
	out.Observacao = cortar(r.Observacao, 2000)
	duvidosos(r.Duvidosos, map[string]string{"data": "data", "hora_carregamento": "carregamento_em", "hora_chegada": "chegada_em",
		"temp_pinteira_carregamento": "temp_pinteira_carregamento", "temp_pinteira_chegada": "temp_pinteira_chegada",
		"pessoas_descarregamento": "pessoas_descarregamento", "peso_medio_pinto": "peso_medio_pinto_g", "temp_aviario": "temp_aviario",
		"pintos_mortos": "mortos_chegada", "uniformidade": "uniformidade", "aspecto": "aspecto"}, &c)
	out.Confira = c
	return out
}

func normalizarCloro(cl iaCloro, ref ReferenciaDocumento) (CloroLido, bool) {
	if !cl.PPM.ok && !cl.PH.ok {
		return CloroLido{}, false
	}
	var c confira = []string{}
	out := CloroLido{Ponto: "caixa", Data: dataDocumento(cl.Data, ref, "data", &c)}
	if cl.PPM.ok {
		out.PPM = math.Round(cl.PPM.v*100) / 100
		if out.PPM < 0 || out.PPM > 20 {
			c.add("ppm")
			out.PPM = 0
		}
	} else {
		c.add("ppm")
	}
	if ph, ok := faixa(cl.PH, 0, 14); ph != nil {
		if ok {
			out.PH = ph
		} else {
			c.add("ph")
		}
	}
	out.AcaoCorretiva = cortar(cl.Acao, 2000)
	duvidosos(cl.Duvidosos, map[string]string{"data": "data", "ppm": "ppm", "ph": "ph", "acao_corretiva": "acao_corretiva"}, &c)
	out.Confira = c
	return out, true
}

func normalizarHidrometro(h iaHidrometro, ref ReferenciaDocumento) (HidrometroLido, bool) {
	if !h.Leitura.ok && !h.ConsumoM3.ok {
		return HidrometroLido{}, false
	}
	var c confira = []string{}
	out := HidrometroLido{}
	switch {
	case h.Dia.ok && h.Dia.v >= 1 && h.Dia.v <= 90 && !ref.Alojamento.IsZero():
		d := int(math.Round(h.Dia.v))
		out.Dia = &d
		t := ref.Alojamento.AddDate(0, 0, d)
		out.Data = t.Format(layoutData)
		if t.After(ref.Hoje) {
			c.add("data")
		}
	default:
		out.Data = dataDocumento(h.Data, ref, "data", &c)
		if !ref.Alojamento.IsZero() {
			if t, err := time.Parse(layoutData, out.Data); err == nil {
				d := model.DiasEntre(ref.Alojamento, t)
				out.Dia = &d
			}
		}
	}
	if v, ok := faixa(h.Leitura, 0, 9999999); v != nil {
		if ok {
			out.LeituraHidrometroM3 = v
		} else {
			c.add("leitura_hidrometro_m3")
		}
	}
	// Sem leitura, o consumo do dia (m3) vira litros (registro direto).
	if out.LeituraHidrometroM3 == nil && h.ConsumoM3.ok {
		l := math.Round(h.ConsumoM3.v * 1000)
		if l > 0 && l <= 10000000 {
			out.QuantidadeLitros = &l
		} else {
			c.add("quantidade_litros")
		}
	}
	if out.LeituraHidrometroM3 == nil && out.QuantidadeLitros == nil {
		return HidrometroLido{}, false
	}
	duvidosos(h.Duvidosos, map[string]string{"dia": "data", "data": "data", "leitura": "leitura_hidrometro_m3", "consumo_m3": "quantidade_litros"}, &c)
	out.Confira = c
	return out, true
}

var unidadesMedicamento = map[string]string{"kg": "kg", "g": "g", "l": "L", "litro": "L", "litros": "L", "ml": "mL",
	"un": "un", "und": "un", "unidade": "un", "unidades": "un", "dose": "dose", "doses": "dose", "frasco": "un", "frascos": "un"}

func normalizarMedicamento(m iaMedicamento, ref ReferenciaDocumento) (MedicamentoLido, bool) {
	nome := cortar(m.Produto, 200)
	if nome == "" {
		return MedicamentoLido{}, false
	}
	var c confira = []string{}
	out := MedicamentoLido{Medicamento: nome}
	inicio := m.DataInicio
	if strings.TrimSpace(inicio) == "" {
		inicio = m.Data
	}
	out.DataInicio = dataDocumento(inicio, ref, "data_inicio", &c)
	out.DataFim = dataOpcional(m.DataTermino, ref, "data_fim", &c, true)
	if out.DataFim != "" && out.DataFim < out.DataInicio {
		c.add("data_fim")
	}
	out.Dosagem = cortar(m.Dose, 100)
	if q, ok := faixa(m.Quantidade, 0.0001, 1000000); q != nil {
		if ok {
			out.Quantidade = q
		} else {
			c.add("quantidade")
		}
	}
	if u := normalizar(strings.TrimSpace(m.Unidade)); u != "" {
		if v, ok := unidadesMedicamento[u]; ok {
			out.Unidade = v
		} else {
			c.add("unidade")
		}
	}
	out.Partida = cortar(m.Partida, 60)
	out.Validade = dataOpcional(m.Validade, ref, "validade", &c, true)
	if m.Carencia.ok {
		v := int(math.Round(m.Carencia.v))
		if v >= 0 && v <= 365 {
			out.PeriodoCarenciaDias = &v
		} else {
			c.add("periodo_carencia_dias")
		}
	}
	vet := m.Veterinario
	if strings.TrimSpace(vet) == "" {
		vet = m.VeterinarioNm
	}
	out.VeterinarioNome = cortar(vet, 200)
	out.VeterinarioCRMV = strings.ToUpper(cortar(m.CRMV, 30))
	out.Responsavel = cortar(m.Responsavel, 200)
	duvidosos(m.Duvidosos, map[string]string{"data": "data_inicio", "data_inicio": "data_inicio", "data_termino": "data_fim",
		"produto": "medicamento", "quantidade": "quantidade", "unidade": "unidade", "partida": "partida", "dose": "dosagem",
		"validade": "validade", "carencia_dias": "periodo_carencia_dias", "veterinario": "veterinario_nome"}, &c)
	out.Confira = c
	return out, true
}

// resultadoDaMarca traduz a marca do papel (check, OK, X, traco...) e o
// resultado sugerido pela IA. Valores (ex.: "30 °C") viram OK com observacao.
func resultadoDaMarca(marca, resultado string) (string, string, bool) {
	switch r := normalizar(strings.TrimSpace(resultado)); r {
	case "ok", "atencao", "nao_conforme", "na":
		obs := ""
		if strings.ContainsAny(marca, "0123456789") {
			obs = cortar(marca, 200)
		}
		return r, obs, true
	}
	m := normalizar(strings.TrimSpace(marca))
	switch {
	case m == "" || m == "-" || m == "—" || m == "–" || m == "na" || m == "n/a" || m == "n.a.":
		return "na", "", true
	case m == "ok" || m == "v" || m == "✓" || m == "✔" || m == "sim" || m == "bom" || m == "c":
		return "ok", "", true
	case m == "x" || strings.HasPrefix(m, "nao") || m == "nc" || m == "ruim":
		return "nao_conforme", "", true
	case strings.HasPrefix(m, "aten") || m == "!" || m == "~" || m == "regular":
		return "atencao", "", true
	case strings.ContainsAny(m, "0123456789"):
		return "ok", cortar(marca, 200), true
	}
	return "ok", cortar(marca, 200), false
}

// itemDoModelo acha o item do catalogo pelo codigo ou pelo rotulo do papel.
func itemDoModelo(m ModeloVisita, s string) (string, bool) {
	n := normalizar(strings.TrimSpace(s))
	if n == "" {
		return "", false
	}
	for _, it := range m.Itens {
		if normalizar(it.Codigo) == n || normalizar(it.Rotulo) == n {
			return it.Codigo, true
		}
	}
	// Rotulo abreviado ou com quebra de linha ("condicao na pinteira").
	for _, it := range m.Itens {
		r := normalizar(it.Rotulo)
		if strings.HasPrefix(r, n) || strings.HasPrefix(n, r) || strings.Contains(r, n) {
			return it.Codigo, true
		}
	}
	return "", false
}

func normalizarAvaliacao(a *iaAvaliacao, ref ReferenciaDocumento) AvaliacaoLida {
	modelo, _ := ModeloVisitaDe("")
	out := AvaliacaoLida{Modelo: modelo.Codigo, Visitas: []VisitaLida{}, Orientacoes: []OrientacaoLida{}}
	loc := ref.Loc
	if loc == nil {
		loc = time.UTC
	}
	for _, v := range a.Visitas {
		if len(out.Visitas) >= maxVisitasDocumento {
			break
		}
		if strings.TrimSpace(v.Data) == "" && len(v.Itens) == 0 {
			continue
		}
		var c confira = []string{}
		vl := VisitaLida{Avaliacoes: []AvaliacaoItemLido{}, Data: dataDocumento(v.Data, ref, "data", &c)}
		h, mi, ok := horaDe(v.Hora)
		if !ok {
			h, mi = 12, 0
			c.add("hora")
		}
		vl.Hora = fmt.Sprintf("%02d:%02d", h, mi)
		dia, _ := time.Parse(layoutData, vl.Data)
		vl.RealizadaEm = time.Date(dia.Year(), dia.Month(), dia.Day(), h, mi, 0, 0, loc).Format(time.RFC3339)
		if v.Idade.ok {
			id := int(math.Round(v.Idade.v))
			vl.IdadeDias = &id
			if !ref.Alojamento.IsZero() && model.DiasEntre(ref.Alojamento, dia) != id {
				c.add("idade")
			}
		}
		vistos := map[string]bool{}
		for _, it := range v.Itens {
			cod, ok := itemDoModelo(modelo, it.Item)
			if !ok || vistos[cod] {
				continue
			}
			vistos[cod] = true
			res, obs, certo := resultadoDaMarca(it.Marca, it.Resultado)
			if !certo {
				c.add("avaliacoes")
			}
			vl.Avaliacoes = append(vl.Avaliacoes, AvaliacaoItemLido{ItemCodigo: cod, Resultado: res, Observacao: obs, Marca: cortar(it.Marca, 60)})
		}
		vl.Visto = v.Visto != nil && *v.Visto
		if strings.TrimSpace(v.Retirada) != "" {
			parte := strings.Fields(v.Retirada)
			if t, ok := lerData(parte[0], ref.Hoje); ok {
				hr, mr := 0, 0
				if len(parte) > 1 {
					hr, mr, _ = horaDe(parte[1])
				}
				vl.RetiradaRacaoEm = time.Date(t.Year(), t.Month(), t.Day(), hr, mr, 0, 0, loc).Format(time.RFC3339)
			} else {
				c.add("retirada_racao_em")
			}
		}
		duvidosos(v.Duvidosos, map[string]string{"data": "data", "hora": "hora", "idade": "idade", "itens": "avaliacoes", "retirada_racao": "retirada_racao_em"}, &c)
		vl.Confira = c
		out.Visitas = append(out.Visitas, vl)
	}
	for _, o := range a.Orientacoes {
		if len(out.Orientacoes) >= maxOrientacoesDocumento {
			break
		}
		txt := cortar(o.Texto, 4000)
		if txt == "" {
			continue
		}
		var c confira = []string{}
		out.Orientacoes = append(out.Orientacoes, OrientacaoLida{Data: dataDocumento(o.Data, ref, "data", &c), Texto: txt, Confira: c})
	}
	return out
}

// ── Mortalidade nos 4 tipos da ficha (D110) ─────────────────────────────

// grupoDaCausaFoto: a linha da ficha das causas de eliminacao (migration 001110).
var grupoDaCausaFoto = map[string]string{
	"Problemas Locomotores": model.GrupoLocomotor, "Refugo": model.GrupoRefugo, "Caquetico": model.GrupoRefugo,
	"Descarte": model.GrupoOutros, "Eliminado Outros": model.GrupoOutros,
}

// causaPadraoGrupo: a causa de cada contador do lancamento rapido (D114).
var causaPadraoGrupo = map[string]string{
	model.GrupoNatural: "Natural", model.GrupoLocomotor: "Problemas Locomotores",
	model.GrupoRefugo: "Refugo", model.GrupoOutros: "Eliminado Outros",
}

func grupoFicha(s string) string {
	n := normalizar(strings.TrimSpace(s))
	switch {
	case n == "":
		return ""
	case strings.HasPrefix(n, "natur"):
		return model.GrupoNatural
	case strings.Contains(n, "locomo"):
		return model.GrupoLocomotor
	case strings.Contains(n, "refugo") || strings.Contains(n, "caquet"):
		return model.GrupoRefugo
	case strings.Contains(n, "outro") || strings.Contains(n, "elimin"):
		return model.GrupoOutros
	}
	return ""
}

// classificarBaixa decide a linha da ficha, o tipo de baixa e a causa
// compativel (a causa lida, se aceitar o tipo; senao a padrao da linha).
func classificarBaixa(grupoLido, causa string, causaReconhecida bool, c *confira) (grupo, tipo, causaFinal string) {
	grupo = grupoFicha(grupoLido)
	gCausa, eliminacao := grupoDaCausaFoto[causa]
	if grupo == "" {
		grupo = model.GrupoNatural
		if eliminacao {
			grupo = gCausa
		}
	}
	tipo = model.TipoBaixaNatural
	if grupo != model.GrupoNatural {
		tipo = model.TipoBaixaElimin
	}
	causaFinal = causa
	compativel := false
	switch {
	case causa == "Indefinida" || causa == "Outra":
		compativel = grupo == model.GrupoNatural || grupo == model.GrupoOutros
	case causa == "Problemas Locomotores":
		compativel = grupo == model.GrupoLocomotor || grupo == model.GrupoNatural
	case eliminacao:
		compativel = gCausa == grupo
	default: // causas de morte natural
		compativel = grupo == model.GrupoNatural
	}
	// Linha da grade sem causa escrita: a causa padrao da linha (D114).
	semCausa := causa == "Indefinida" && !causaReconhecida && grupoFicha(grupoLido) != ""
	if !compativel || semCausa || (causa == "Indefinida" && grupo != model.GrupoNatural) {
		causaFinal = causaPadraoGrupo[grupo]
		if causaReconhecida && causa != "Indefinida" {
			c.add("causa")
		}
	}
	return grupo, tipo, causaFinal
}

// todosOsTipos: os tipos com dados (sem cabecalho, qualquer um vale).
var todosOsTipos = []string{DocPesagem, DocMortalidade, DocRecebimento, DocGTA, DocRecebimentoPintos, DocCloroPH,
	DocHidrometro, DocMedicamento, DocAvaliacao}

func contem(lista []string, s string) bool {
	for _, x := range lista {
		if x == s {
			return true
		}
	}
	return false
}

// interpretarBlocosFicha normaliza os blocos dos tipos da Onda C2.
func interpretarBlocosFicha(r *iaDocumento, ref ReferenciaDocumento, out *LeituraDocumento) {
	if r.GTA != nil {
		out.GTA = normalizarGTA(r.GTA, ref)
	}
	if r.RecebimentoPintos != nil {
		out.RecebimentoPintos = normalizarRecebimentoPintos(r.RecebimentoPintos, ref)
	}
	for _, cl := range r.CloroPH {
		if len(out.CloroPH) >= maxCloroDocumento {
			break
		}
		if v, ok := normalizarCloro(cl, ref); ok {
			out.CloroPH = append(out.CloroPH, v)
		}
	}
	dias := map[string]bool{}
	for _, h := range r.Hidrometro {
		if len(out.Hidrometro) >= maxHidrometroDocumento {
			break
		}
		if v, ok := normalizarHidrometro(h, ref); ok && !dias[v.Data] {
			dias[v.Data] = true
			out.Hidrometro = append(out.Hidrometro, v)
		}
	}
	for _, m := range r.Medicamentos {
		if len(out.Medicamentos) >= maxMedicamentoDocumento {
			break
		}
		if v, ok := normalizarMedicamento(m, ref); ok {
			out.Medicamentos = append(out.Medicamentos, v)
		}
	}
	if r.Avaliacao != nil {
		out.Avaliacao = normalizarAvaliacao(r.Avaliacao, ref)
	}
}
