package cobranca

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"strconv"
	"strings"
	"time"

	"github.com/go-pdf/fpdf"
	"github.com/google/uuid"
)

// aplicarPatchPlano aplica um PATCH parcial; "max_galpoes": null = ilimitado.
func aplicarPatchPlano(p *Plano, raw []byte) error {
	var m map[string]json.RawMessage
	if err := json.Unmarshal(raw, &m); err != nil {
		return errors.New("Corpo inválido.")
	}
	str := func(k string, dst *string) error {
		if v, ok := m[k]; ok {
			return json.Unmarshal(v, dst)
		}
		return nil
	}
	if err := str("nome", &p.Nome); err != nil {
		return errors.New("nome inválido")
	}
	if err := str("descricao", &p.Descricao); err != nil {
		return errors.New("descrição inválida")
	}
	if err := str("codigo", &p.Codigo); err != nil || !codigoValido(p.Codigo) {
		return errors.New("Código só com letras minúsculas, números e hífen.")
	}
	if v, ok := m["max_galpoes"]; ok {
		if string(v) == "null" {
			p.MaxGalpoes = nil
		} else {
			var n int
			if err := json.Unmarshal(v, &n); err != nil {
				return errors.New("faixa de galpões inválida")
			}
			p.MaxGalpoes = &n
		}
	}
	nums := map[string]interface{}{"preco_centavos": &p.PrecoCentavos, "trial_dias": &p.TrialDias, "ordem": &p.Ordem, "ativo": &p.Ativo}
	for k, dst := range nums {
		if v, ok := m[k]; ok {
			if err := json.Unmarshal(v, dst); err != nil {
				return errors.New(k + " inválido")
			}
		}
	}
	if strings.TrimSpace(p.Nome) == "" {
		return errors.New("O nome do plano é obrigatório.")
	}
	return nil
}

// AssinaturaAdmin e a linha da lista de assinaturas do admin.
type AssinaturaAdmin struct {
	ID                  uuid.UUID  `json:"id"`
	PagadorTipo         string     `json:"pagador_tipo"`
	PagadorNome         string     `json:"pagador_nome"`
	PagadorEmail        string     `json:"pagador_email"`
	PlanoNome           string     `json:"plano_nome"`
	Status              string     `json:"status"`
	Situacao            string     `json:"situacao"`
	Galpoes             int        `json:"galpoes"`
	ValorMensalCentavos int64      `json:"valor_mensal_centavos"`
	TrialAte            *Data      `json:"trial_ate"`
	PeriodoFim          *Data      `json:"periodo_fim"`
	FaturaVencidaDesde  *Data      `json:"fatura_vencida_desde"`
	Patrocinados        int        `json:"patrocinados"`
	UsuarioID           *uuid.UUID `json:"-"`
	TrialAteRaw         *time.Time `json:"-"`
	PeriodoFimRaw       *time.Time `json:"-"`
	CarenciaAteRaw      *time.Time `json:"-"`
	VencidaRaw          *time.Time `json:"-"`
}

// AdminAssinaturas lista todas as assinaturas com a situacao calculada.
func (s *Service) AdminAssinaturas(ctx context.Context, q string) ([]AssinaturaAdmin, error) {
	var rows []AssinaturaAdmin
	like := "%" + strings.ToLower(strings.TrimSpace(q)) + "%"
	err := s.db.WithContext(ctx).Raw(`SELECT a.id, a.pagador_tipo, a.usuario_id, a.status,
			COALESCE(o.nome, u.nome, '') AS pagador_nome, COALESCE(o.email_cobranca, u.email, '') AS pagador_email,
			p.nome AS plano_nome, p.preco_centavos AS valor_mensal_centavos,
			a.trial_ate AS trial_ate_raw, a.periodo_fim AS periodo_fim_raw, a.carencia_ate AS carencia_ate_raw,
			(SELECT min(f.vencimento) FROM faturas f WHERE f.assinatura_id = a.id AND f.status = 'pendente' AND f.vencimento < ?) AS vencida_raw,
			(SELECT count(*) FROM patrocinios pt WHERE pt.assinatura_id = a.id AND pt.fim IS NULL) AS patrocinados,
			CASE WHEN a.usuario_id IS NOT NULL AND a.pagador_tipo = 'produtor'
				THEN (SELECT count(*) FROM galpaos g JOIN granjas gr ON gr.id = g.granja_id WHERE gr.usuario_id = a.usuario_id)
				ELSE (SELECT count(*) FROM patrocinios pt JOIN granjas gr ON gr.usuario_id = pt.produtor_id
					JOIN galpaos g ON g.granja_id = gr.id WHERE pt.assinatura_id = a.id AND pt.fim IS NULL) END AS galpoes
		FROM assinaturas a JOIN planos p ON p.id = a.plano_id
		LEFT JOIN organizacoes o ON o.id = a.organizacao_id
		LEFT JOIN usuarios u ON u.id = a.usuario_id
		WHERE (? = '%%' OR lower(COALESCE(o.nome, u.nome, '')) LIKE ? OR lower(COALESCE(o.email_cobranca, u.email, '')) LIKE ?)
		ORDER BY a.updated_at DESC LIMIT 500`, s.Hoje(), like, like, like).Scan(&rows).Error
	if err != nil {
		return nil, err
	}
	par, _ := s.Parametros(ctx)
	hoje := s.Hoje()
	for i := range rows {
		r := &rows[i]
		conv := func(t *time.Time) *Data {
			if t == nil {
				return nil
			}
			return PData(*t)
		}
		r.TrialAte, r.PeriodoFim, r.FaturaVencidaDesde = conv(r.TrialAteRaw), conv(r.PeriodoFimRaw), conv(r.VencidaRaw)
		if r.PagadorTipo == PagadorProdutor && r.UsuarioID != nil {
			if c, err := s.carregarConta(ctx, s.db, *r.UsuarioID); err == nil {
				r.Situacao = Avaliar(c.entrada(hoje)).Situacao
				continue
			}
		}
		r.Situacao = Avaliar(Entrada{Hoje: hoje, Status: r.Status, TrialAte: r.TrialAteRaw, PeriodoFim: r.PeriodoFimRaw,
			CarenciaAte: r.CarenciaAteRaw, VencidaDesde: r.VencidaRaw, CarenciaDias: par.CarenciaInadimplenciaDias}).Situacao
	}
	if rows == nil {
		rows = []AssinaturaAdmin{}
	}
	return rows, nil
}

// DemonstrativoPDF gera o demonstrativo da fatura (go-pdf/fpdf, MIT). O
// documento fiscal e a NFS-e emitida pelo gateway (nfse_url).
func DemonstrativoPDF(f *Fatura) ([]byte, error) {
	pdf := fpdf.New("P", "mm", "A4", "")
	pdf.SetTitle("Fatura Granjex", true)
	pdf.SetAuthor("Granjex", true)
	pdf.SetMargins(18, 18, 18)
	tr := pdf.UnicodeTranslatorFromDescriptor("")
	pdf.AddPage()

	pdf.SetFillColor(0x1B, 0x6E, 0x3A)
	pdf.Rect(0, 0, 210, 28, "F")
	pdf.SetTextColor(255, 255, 255)
	pdf.SetFont("Helvetica", "B", 20)
	pdf.SetXY(18, 9)
	pdf.CellFormat(0, 10, "Granjex", "", 1, "L", false, 0, "")
	pdf.SetTextColor(0x0E, 0x3B, 0x21)
	pdf.SetXY(18, 36)
	pdf.SetFont("Helvetica", "B", 15)
	pdf.CellFormat(0, 8, tr("Demonstrativo da fatura"), "", 1, "L", false, 0, "")
	pdf.SetFont("Helvetica", "", 10)
	pdf.SetTextColor(60, 60, 60)
	linha := func(rot, val string) {
		pdf.SetFont("Helvetica", "B", 10)
		pdf.CellFormat(50, 7, tr(rot), "", 0, "L", false, 0, "")
		pdf.SetFont("Helvetica", "", 10)
		pdf.CellFormat(0, 7, tr(val), "", 1, "L", false, 0, "")
	}
	pdf.Ln(2)
	linha("Pagador", f.PagadorNome)
	linha("Período", DataBR(f.PeriodoInicio.Time)+" a "+DataBR(f.PeriodoFim.Time.AddDate(0, 0, -1)))
	linha("Vencimento", DataBR(f.Vencimento.Time))
	linha("Situação", map[string]string{FaturaPendente: "Em aberto", FaturaPaga: "Paga", FaturaCancelada: "Cancelada", FaturaEstornada: "Estornada"}[f.Status])
	if f.PagaEm != nil {
		linha("Paga em", DataBR(*f.PagaEm))
	}
	pdf.Ln(4)
	pdf.SetFillColor(0xF2, 0xF5, 0xF0)
	pdf.SetFont("Helvetica", "B", 10)
	pdf.CellFormat(110, 8, tr("Descrição"), "B", 0, "L", true, 0, "")
	pdf.CellFormat(25, 8, tr("Galpões"), "B", 0, "R", true, 0, "")
	pdf.CellFormat(39, 8, "Valor", "B", 1, "R", true, 0, "")
	pdf.SetFont("Helvetica", "", 10)
	for _, it := range f.Itens {
		desc := it.Descricao
		if it.ProdutorNome != "" {
			desc += ": " + it.ProdutorNome
		}
		g, v := "", ""
		if it.Galpoes != nil {
			g = strconv.Itoa(*it.Galpoes)
		}
		if it.ValorCentavos != nil {
			v = Reais(*it.ValorCentavos)
		}
		pdf.CellFormat(110, 7, tr(desc), "", 0, "L", false, 0, "")
		pdf.CellFormat(25, 7, g, "", 0, "R", false, 0, "")
		pdf.CellFormat(39, 7, tr(v), "", 1, "R", false, 0, "")
	}
	pdf.SetFont("Helvetica", "B", 12)
	pdf.CellFormat(135, 10, "Total", "T", 0, "R", false, 0, "")
	pdf.CellFormat(39, 10, tr(Reais(f.ValorCentavos)), "T", 1, "R", false, 0, "")
	pdf.Ln(4)
	pdf.SetFont("Helvetica", "", 9)
	if f.LinhaDigitavel != nil {
		pdf.MultiCell(0, 5, tr("Linha digitável: "+*f.LinhaDigitavel), "", "L", false)
	}
	if f.PixCopiaCola != nil {
		pdf.MultiCell(0, 5, tr("PIX copia e cola: "+*f.PixCopiaCola), "", "L", false)
	}
	pdf.Ln(2)
	pdf.SetTextColor(110, 110, 110)
	pdf.MultiCell(0, 4.5, tr("Este demonstrativo não é documento fiscal. A nota fiscal de serviço (NFS-e) é emitida após a confirmação do pagamento."), "", "L", false)
	var buf bytes.Buffer
	if err := pdf.Output(&buf); err != nil {
		return nil, err
	}
	return buf.Bytes(), nil
}
