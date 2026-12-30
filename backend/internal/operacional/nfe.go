package operacional

import (
	"bytes"
	"encoding/json"
	"encoding/xml"
	"io"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// NFeMaxXML limita o tamanho do XML aceito.
const NFeMaxXML = 2 << 20

const codigoNFDuplicada = "NF_DUPLICADA"

var reChave = regexp.MustCompile(`^\d{44}$`)

// ItemNFe e um item da nota (quantidade e peso em unidades de base).
type ItemNFe struct {
	Codigo     string   `json:"codigo"`
	Descricao  string   `json:"descricao"`
	Unidade    string   `json:"unidade"`
	Quantidade float64  `json:"quantidade"`
	ValorUnit  float64  `json:"valor_unitario"`
	Valor      float64  `json:"valor"`
	PesoKg     *float64 `json:"peso_kg,omitempty"` // KG ou TON; nil para outras unidades
}

// NFe e o resumo extraido do XML (NF-e 4.00) ou da chave.
type NFe struct {
	Chave        string    `json:"chave"`
	Numero       string    `json:"numero"`
	Serie        string    `json:"serie"`
	EmitidoEm    time.Time `json:"emitido_em"`
	EmitenteCNPJ string    `json:"emitente_cnpj"`
	EmitenteNome string    `json:"emitente_nome"`
	ValorTotal   float64   `json:"valor_total"`
	PesoBrutoKg  *float64  `json:"peso_bruto_kg,omitempty"`
	PesoLiqKg    *float64  `json:"peso_liquido_kg,omitempty"`
	Itens        []ItemNFe `json:"itens"`
}

// Estruturas minimas do XML (encoding/xml da biblioteca padrao, sem dependencia).
type xmlNFe struct {
	InfNFe struct {
		ID  string `xml:"Id,attr"`
		Ide struct {
			NNF   string `xml:"nNF"`
			Serie string `xml:"serie"`
			DhEmi string `xml:"dhEmi"`
			DEmi  string `xml:"dEmi"`
		} `xml:"ide"`
		Emit struct {
			CNPJ  string `xml:"CNPJ"`
			XNome string `xml:"xNome"`
		} `xml:"emit"`
		Det []struct {
			Prod struct {
				CProd  string `xml:"cProd"`
				XProd  string `xml:"xProd"`
				UCom   string `xml:"uCom"`
				QCom   string `xml:"qCom"`
				VUnCom string `xml:"vUnCom"`
				VProd  string `xml:"vProd"`
			} `xml:"prod"`
		} `xml:"det"`
		Total struct {
			ICMSTot struct {
				VNF string `xml:"vNF"`
			} `xml:"ICMSTot"`
		} `xml:"total"`
		Transp struct {
			Vol []struct {
				PesoL string `xml:"pesoL"`
				PesoB string `xml:"pesoB"`
			} `xml:"vol"`
		} `xml:"transp"`
	} `xml:"infNFe"`
}

type xmlProc struct {
	NFe xmlNFe `xml:"NFe"`
}

// ValidarChaveNFe confere os 44 digitos e o digito verificador (modulo 11).
func ValidarChaveNFe(chave string) error {
	if !reChave.MatchString(chave) {
		return invalido("A chave de acesso deve ter 44 digitos.")
	}
	soma, peso := 0, 2
	for i := 42; i >= 0; i-- {
		soma += int(chave[i]-'0') * peso
		if peso++; peso > 9 {
			peso = 2
		}
	}
	dv := 11 - soma%11
	if dv >= 10 {
		dv = 0
	}
	if int(chave[43]-'0') != dv {
		return invalido("Chave de acesso invalida: o digito verificador nao confere.")
	}
	return nil
}

func num(s string) float64 {
	v, _ := strconv.ParseFloat(strings.TrimSpace(s), 64)
	return v
}

// ParseNFe le o XML de NF-e (com ou sem o envelope nfeProc) sem consultar a SEFAZ.
func ParseNFe(raw []byte) (*NFe, error) {
	if len(raw) == 0 || len(raw) > NFeMaxXML {
		return nil, invalido("O XML esta vazio ou passa de 2 MB.")
	}
	var nf xmlNFe
	dec := xml.NewDecoder(bytes.NewReader(raw))
	dec.Strict = true
	// Procura o primeiro elemento NFe, com ou sem o envelope nfeProc.
	for {
		tok, err := dec.Token()
		if err == io.EOF {
			return nil, invalido("XML sem o elemento NFe: nao parece uma NF-e.")
		}
		if err != nil {
			return nil, invalido("XML invalido: " + err.Error())
		}
		if se, ok := tok.(xml.StartElement); ok && se.Name.Local == "NFe" {
			if err := dec.DecodeElement(&nf, &se); err != nil {
				return nil, invalido("XML invalido: " + err.Error())
			}
			break
		}
	}
	chave := strings.TrimPrefix(nf.InfNFe.ID, "NFe")
	if err := ValidarChaveNFe(chave); err != nil {
		return nil, err
	}
	out := &NFe{Chave: chave, Numero: nf.InfNFe.Ide.NNF, Serie: nf.InfNFe.Ide.Serie,
		EmitenteCNPJ: nf.InfNFe.Emit.CNPJ, EmitenteNome: nf.InfNFe.Emit.XNome,
		ValorTotal: Centavos(num(nf.InfNFe.Total.ICMSTot.VNF)), Itens: []ItemNFe{}}
	emissao := nf.InfNFe.Ide.DhEmi
	if emissao == "" {
		emissao = nf.InfNFe.Ide.DEmi
	}
	for _, layout := range []string{time.RFC3339, "2006-01-02"} {
		if t, err := time.Parse(layout, emissao); err == nil {
			out.EmitidoEm = t.UTC()
			break
		}
	}
	if out.EmitidoEm.IsZero() {
		return nil, invalido("XML sem data de emissao valida.")
	}
	for _, d := range nf.InfNFe.Det {
		it := ItemNFe{Codigo: d.Prod.CProd, Descricao: d.Prod.XProd, Unidade: strings.ToUpper(strings.TrimSpace(d.Prod.UCom)),
			Quantidade: num(d.Prod.QCom), ValorUnit: num(d.Prod.VUnCom), Valor: Centavos(num(d.Prod.VProd))}
		switch it.Unidade {
		case "KG", "KGS":
			p := it.Quantidade
			it.PesoKg = &p
		case "TON", "T":
			p := it.Quantidade * 1000
			it.PesoKg = &p
		}
		out.Itens = append(out.Itens, it)
	}
	var pl, pb float64
	for _, v := range nf.InfNFe.Transp.Vol {
		pl += num(v.PesoL)
		pb += num(v.PesoB)
	}
	if pl > 0 {
		out.PesoLiqKg = &pl
	}
	if pb > 0 {
		out.PesoBrutoKg = &pb
	}
	return out, nil
}

// DocumentoFiscal e a nota importada (rascunho ate a confirmacao).
type DocumentoFiscal struct {
	ID                uuid.UUID      `gorm:"primaryKey" json:"id"`
	GranjaID          uuid.UUID      `json:"granja_id"`
	Chave             string         `json:"chave"`
	Origem            string         `json:"origem"`
	Status            string         `json:"status"`
	EmitenteCNPJ      *string        `gorm:"column:emitente_cnpj" json:"emitente_cnpj,omitempty"`
	EmitenteNome      *string        `json:"emitente_nome,omitempty"`
	Numero            *string        `json:"numero,omitempty"`
	Serie             *string        `json:"serie,omitempty"`
	EmitidoEm         *time.Time     `json:"emitido_em,omitempty"`
	ValorTotal        *float64       `json:"valor_total,omitempty"`
	Itens             string         `gorm:"type:jsonb;default:'[]'" json:"-"`
	ItensJSON         []ItemNFe      `gorm:"-" json:"itens"`
	XMLBruto          *string        `gorm:"column:xml_bruto" json:"-"`
	FeedReceiptID     *uuid.UUID     `json:"feed_receipt_id,omitempty"`
	CaixaLancamentoID *uuid.UUID     `json:"caixa_lancamento_id,omitempty"`
	RetencaoAte       time.Time      `gorm:"type:date;->" json:"retencao_ate"`
	CriadoPor         *uuid.UUID     `json:"criado_por,omitempty"`
	CreatedAt         time.Time      `json:"created_at"`
	UpdatedAt         time.Time      `json:"updated_at"`
	DeletedAt         gorm.DeletedAt `json:"-"`
}

// TableName da tabela.
func (DocumentoFiscal) TableName() string { return "documentos_fiscais" }

func (a *API) notaDuplicada(c *gin.Context, granjaID uuid.UUID, chave string) bool {
	var n int64
	if err := a.DB.Model(&DocumentoFiscal{}).Where("granja_id = ? AND chave = ?", granjaID, chave).Count(&n).Error; err != nil {
		a.responderErro(c, err)
		return true
	}
	if n > 0 {
		dto.RespondErrorDetails(c, http.StatusConflict, codigoNFDuplicada, "Esta nota fiscal já foi importada.", map[string]interface{}{"chave": chave})
		return true
	}
	return false
}

func itensParaJSON(itens []ItemNFe) string {
	b, _ := json.Marshal(itens)
	return string(b)
}

func decodeItens(s string) []ItemNFe {
	out := []ItemNFe{}
	_ = json.Unmarshal([]byte(s), &out)
	return out
}

// ImportarXML: POST /granjas/:id/notas/importar-xml (multipart "arquivo" ou JSON {"xml": "..."}).
func (a *API) ImportarXML(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var raw []byte
	if strings.HasPrefix(c.ContentType(), "multipart/") {
		f, err := c.FormFile("arquivo")
		if err != nil || f.Size > NFeMaxXML {
			a.responderErro(c, invalido("Envie o arquivo XML (ate 2 MB) no campo 'arquivo'."))
			return
		}
		fh, err := f.Open()
		if err != nil {
			a.responderErro(c, err)
			return
		}
		defer fh.Close()
		raw, _ = io.ReadAll(io.LimitReader(fh, NFeMaxXML+1))
	} else {
		var in struct {
			XML string `json:"xml" validate:"required"`
		}
		if !bind(c, &in) {
			return
		}
		raw = []byte(in.XML)
	}
	nf, err := ParseNFe(raw)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	if a.notaDuplicada(c, g.ID, nf.Chave) {
		return
	}
	uid := usuario(c)
	xmlStr := string(raw)
	doc := DocumentoFiscal{ID: uuid.New(), GranjaID: g.ID, Chave: nf.Chave, Origem: "xml", Status: "rascunho",
		EmitenteCNPJ: &nf.EmitenteCNPJ, EmitenteNome: &nf.EmitenteNome, Numero: &nf.Numero, Serie: &nf.Serie,
		EmitidoEm: &nf.EmitidoEm, ValorTotal: &nf.ValorTotal, Itens: itensParaJSON(nf.Itens), XMLBruto: &xmlStr, CriadoPor: &uid}
	if err := a.DB.Omit("RetencaoAte").Create(&doc).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	doc.ItensJSON = nf.Itens
	dto.RespondSuccess(c, http.StatusCreated, gin.H{"documento": doc, "nota": nf})
}

// PorChave: POST /granjas/:id/notas/por-chave { chave } (rascunho sem consultar a SEFAZ).
func (a *API) PorChave(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in struct {
		Chave string `json:"chave" validate:"required"`
	}
	if !bind(c, &in) {
		return
	}
	chave := regexp.MustCompile(`\D`).ReplaceAllString(in.Chave, "")
	if err := ValidarChaveNFe(chave); err != nil {
		a.responderErro(c, err)
		return
	}
	if a.notaDuplicada(c, g.ID, chave) {
		return
	}
	// Dados que a propria chave carrega: CNPJ do emitente, serie e numero.
	cnpj, serie, numero := chave[6:20], strings.TrimLeft(chave[22:25], "0"), strings.TrimLeft(chave[25:34], "0")
	uid := usuario(c)
	doc := DocumentoFiscal{ID: uuid.New(), GranjaID: g.ID, Chave: chave, Origem: "chave", Status: "rascunho",
		EmitenteCNPJ: &cnpj, Serie: &serie, Numero: &numero, Itens: "[]", CriadoPor: &uid}
	if err := a.DB.Omit("RetencaoAte").Create(&doc).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	doc.ItensJSON = []ItemNFe{}
	dto.RespondSuccess(c, http.StatusCreated, doc)
}

// ListarNotas: GET /granjas/:id/notas
func (a *API) ListarNotas(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	page, size, off := paginar(c)
	q := a.DB.Model(&DocumentoFiscal{}).Where("granja_id = ?", g.ID)
	if st := c.Query("status"); st != "" {
		q = q.Where("status = ?", st)
	}
	var total int64
	var itens []DocumentoFiscal
	if err := q.Count(&total).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	if err := q.Order("emitido_em DESC NULLS LAST, created_at DESC").Limit(size).Offset(off).Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	for i := range itens {
		itens[i].ItensJSON = decodeItens(itens[i].Itens)
	}
	respostaLista(c, itens, page, size, total)
}

// ConfirmarNotaInput revisa os campos e escolhe o vinculo.
type ConfirmarNotaInput struct {
	Numero     *string  `json:"numero" validate:"omitempty,max=12"`
	ValorTotal *float64 `json:"valor_total" validate:"omitempty,gt=0"`
	Data       *string  `json:"data"`
	Vinculo    *struct {
		Tipo       string     `json:"tipo" validate:"required,oneof=caixa recebimento_racao"`
		Categoria  string     `json:"categoria" validate:"omitempty,oneof=mao_de_obra energia aquecimento cama manutencao depreciacao agua insumos outros"`
		LoteID     *uuid.UUID `json:"lote_id"`
		ItemIndice int        `json:"item_indice" validate:"gte=0"`
		// TipoRacaoID e obrigatorio no recebimento de racao (D112).
		TipoRacaoID *uuid.UUID `json:"tipo_racao_id"`
	} `json:"vinculo"`
}

// ConfirmarNota: POST /notas/:id/confirmar
func (a *API) ConfirmarNota(c *gin.Context) {
	g, ok := authz.GranjaFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in ConfirmarNotaInput
	if c.Request.ContentLength != 0 && !bind(c, &in) {
		return
	}
	var doc DocumentoFiscal
	err := a.DB.Transaction(func(tx *gorm.DB) error {
		if err := tx.First(&doc, "id = ? AND granja_id = ?", c.Param("id"), g.ID).Error; err != nil {
			return negocio(http.StatusNotFound, dto.CodeNotFound, "Nota nao encontrada.")
		}
		if doc.Status == "confirmado" {
			return negocio(http.StatusConflict, dto.CodeConflict, "A nota ja foi confirmada.")
		}
		if in.Numero != nil {
			doc.Numero = in.Numero
		}
		if in.ValorTotal != nil {
			v := Centavos(*in.ValorTotal)
			doc.ValorTotal = &v
		}
		itens := decodeItens(doc.Itens)
		data := a.Now()
		if doc.EmitidoEm != nil {
			data = *doc.EmitidoEm
		}
		if in.Data != nil {
			d, err := parseData("data", *in.Data)
			if err != nil {
				return err
			}
			data = d
		}
		if in.Vinculo != nil {
			v := in.Vinculo
			switch v.Tipo {
			case "caixa":
				if doc.ValorTotal == nil || *doc.ValorTotal <= 0 {
					return invalido("Informe o valor total para lancar no caixa.")
				}
				cat := v.Categoria
				if cat == "" {
					cat = "insumos"
				}
				desc := "NF-e " + deref(doc.Numero) + " " + deref(doc.EmitenteNome)
				if len(desc) > 200 {
					desc = desc[:200]
				}
				l, err := CriarLancamento(tx, g.ID, usuario(c), CaixaInput{Tipo: "despesa", Categoria: cat, Valor: *doc.ValorTotal,
					Data: data.Format(layoutData), Descricao: &desc}, uuid.New())
				if err != nil {
					return err
				}
				doc.CaixaLancamentoID = &l.ID
			case "recebimento_racao":
				if v.LoteID == nil || v.ItemIndice >= len(itens) || itens[v.ItemIndice].PesoKg == nil {
					return invalido("Escolha o lote e um item da nota em KG ou TON para o recebimento de racao.")
				}
				var n int64
				if err := tx.Table("lotes lo").Joins("JOIN galpaos ga ON ga.id = lo.galpao_id").
					Where("lo.id = ? AND ga.granja_id = ?", *v.LoteID, g.ID).Count(&n).Error; err != nil {
					return err
				}
				if n == 0 {
					return invalido("O lote informado nao pertence a esta granja.")
				}
				if v.TipoRacaoID == nil {
					return negocio(http.StatusUnprocessableEntity, service.CodeTipoRacaoObrigatorio, "Informe o tipo de ração recebida.")
				}
				var tipoOK bool
				if err := tx.Raw(`SELECT EXISTS (SELECT 1 FROM tipos_racao WHERE id = ?)`, *v.TipoRacaoID).Row().Scan(&tipoOK); err != nil {
					return err
				}
				if !tipoOK {
					return invalido("Tipo de ração desconhecido.")
				}
				// D112: o recebimento guarda o numero, a serie e a nota de origem.
				rid := uuid.New()
				if err := tx.Exec(`INSERT INTO feed_receipts (id, lote_id, tipo_racao_id, quantidade_kg, data_recebimento, fornecedor,
				                   movimento, nf_numero, nf_serie, documento_fiscal_id)
				                   VALUES (?, ?, ?, ?, ?, ?, 'recebimento_fabrica', ?, ?, ?)`, rid, *v.LoteID, *v.TipoRacaoID,
					*itens[v.ItemIndice].PesoKg, data, doc.EmitenteNome, doc.Numero, doc.Serie, doc.ID).Error; err != nil {
					return err
				}
				doc.FeedReceiptID = &rid
			}
		}
		doc.Status = "confirmado"
		return tx.Omit("RetencaoAte").Save(&doc).Error
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	doc.ItensJSON = decodeItens(doc.Itens)
	dto.RespondSuccess(c, http.StatusOK, doc)
}

func deref(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}
