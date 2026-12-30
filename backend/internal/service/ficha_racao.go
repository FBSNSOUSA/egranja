package service

import (
	"database/sql"
	"errors"
	"net/http"
	"sort"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Movimentos e balanco de racao no formato da ficha (D111, D112).

// CodeTipoRacaoObrigatorio: recebimento sem tipo de racao.
const CodeTipoRacaoObrigatorio = "TIPO_RACAO_OBRIGATORIO"

func limpoStr(p *string) *string {
	if p == nil {
		return nil
	}
	s := strings.TrimSpace(*p)
	if s == "" {
		return nil
	}
	return &s
}

// NormalizarMovimentoRacao valida o movimento e devolve o registro pronto para
// gravar (sem id, lote e data). Usado pela REST e pelo sync.
func NormalizarMovimentoRacao(db *gorm.DB, in *dto.CreateFeedReceiptRequest) (*model.FeedReceipt, error) {
	mov := strings.TrimSpace(in.Movimento)
	if mov == "" {
		mov = model.MovRecebimentoFabrica
	}
	invalido := func(msg string, campo string) error {
		return erroDominio(http.StatusUnprocessableEntity, dto.CodeValidation, msg, map[string]interface{}{"campo": campo})
	}
	switch mov {
	case model.MovRecebimentoFabrica, model.MovSobraLoteAnterior, model.MovRecebidoCriador, model.MovTransferidoCriador:
	case model.MovSobraFinal:
		// A sobra e lancada pelo fechamento do lote (D22), nunca avulsa.
		return nil, invalido("A sobra final é registrada ao finalizar o lote.", "movimento")
	default:
		return nil, invalido("Movimento de ração inválido.", "movimento")
	}
	tipo := in.TipoRacaoID
	if tipo != nil {
		var ok bool
		if err := db.Raw(`SELECT EXISTS (SELECT 1 FROM tipos_racao WHERE id = ?)`, *tipo).Row().Scan(&ok); err != nil {
			return nil, err
		}
		if !ok {
			return nil, invalido("Tipo de ração desconhecido.", "tipo_racao_id")
		}
	} else if nome := limpoStr(in.TipoRacaoNome); nome != nil {
		// Row().Scan: o Scan do GORM trata uuid.UUID ([16]byte) como array de uint8 e falha.
		var id uuid.UUID
		err := db.Raw(`SELECT id FROM tipos_racao WHERE lower(nome) = lower(?)`, *nome).Row().Scan(&id)
		if errors.Is(err, sql.ErrNoRows) {
			return nil, invalido("Tipo de ração desconhecido.", "tipo_racao_nome")
		}
		if err != nil {
			return nil, err
		}
		tipo = &id
	}
	if tipo == nil && (mov == model.MovRecebimentoFabrica || mov == model.MovRecebidoCriador) {
		return nil, erroDominio(http.StatusUnprocessableEntity, CodeTipoRacaoObrigatorio,
			"Informe o tipo de ração recebida.", map[string]interface{}{"campo": "tipo_racao_id"})
	}
	fr := &model.FeedReceipt{
		TipoRacaoID: tipo, QuantidadeKg: in.QuantidadeKg, Fornecedor: limpoStr(in.Fornecedor),
		LoteRacao: limpoStr(in.LoteRacao), Movimento: mov, NFNumero: limpoStr(in.NFNumero), NFSerie: limpoStr(in.NFSerie),
		Observacao: limpoStr(in.Observacao),
	}
	if mov == model.MovRecebidoCriador || mov == model.MovTransferidoCriador {
		fr.ContraparteNome, fr.ContraparteCodigo = limpoStr(in.ContraparteNome), limpoStr(in.ContraparteCodigo)
		if fr.ContraparteNome == nil {
			return nil, invalido("Informe o nome do parceiro (criador).", "contraparte_nome")
		}
	}
	return fr, nil
}

// FeedReceiptResponse monta a resposta de um movimento.
func FeedReceiptResponse(r *model.FeedReceipt) dto.FeedReceiptResponse {
	resp := dto.FeedReceiptResponse{
		ID: r.ID, LoteID: r.LoteID, TipoRacaoID: r.TipoRacaoID, QuantidadeKg: r.QuantidadeKg,
		DataRecebimento: r.DataRecebimento, Fornecedor: r.Fornecedor, LoteRacao: r.LoteRacao, Movimento: r.Movimento,
		NFNumero: r.NFNumero, NFSerie: r.NFSerie, ContraparteNome: r.ContraparteNome, ContraparteCod: r.ContraparteCodigo,
		Observacao: r.Observacao, DocumentoFiscal: r.DocumentoFiscalID, CreatedAt: r.CreatedAt,
	}
	if r.TipoRacao != nil {
		resp.TipoRacaoNome = r.TipoRacao.Nome
	}
	return resp
}

// ── Balanco de racao (D112) ─────────────────────────────────────────────

// MovimentoFicha e uma linha das tabelas de racao da ficha.
type MovimentoFicha struct {
	ID          uuid.UUID `json:"id"`
	Data        string    `json:"data"`
	Movimento   string    `json:"movimento"`
	NFNumero    *string   `json:"nf_numero,omitempty"`
	TipoRacao   *string   `json:"tipo_racao,omitempty"`
	Parceiro    *string   `json:"parceiro,omitempty"`
	PesoKg      float64   `json:"peso_kg"`
	TipoFinal   bool      `json:"-"`
	DataInterna time.Time `json:"-"`
}

// ConsumoFicha e um consumo diario com a indicacao de racao final.
type ConsumoFicha struct {
	Data      time.Time
	Kg        float64
	TipoFinal bool
}

// BalancoRacao e o bloco "Balanco de racao" da ficha, com as tabelas.
type BalancoRacao struct {
	FrangosConsumoProprio     int              `json:"frangos_consumo_proprio"`
	SobraLoteAnteriorKg       float64          `json:"sobra_lote_anterior_kg"`
	RecebidoFabricaKg         float64          `json:"recebido_fabrica_kg"`
	RecebidoCriadoresKg       float64          `json:"recebido_criadores_kg"`
	TotalRecebidoKg           float64          `json:"total_recebido_kg"` // fabrica + outros criadores
	TransferidoCriadoresKg    float64          `json:"transferido_criadores_kg"`
	TotalConsumidoKg          float64          `json:"total_consumido_kg"`
	ConsumoFonte              string           `json:"consumo_fonte"` // estoque | registros_diarios
	ConsumoRegistradoKg       float64          `json:"consumo_registrado_kg"`
	SobraDesteLoteKg          *float64         `json:"sobra_deste_lote_kg,omitempty"`
	SaldoAtualKg              float64          `json:"saldo_atual_kg"`
	DataInicioRacaoFinal      *string          `json:"data_inicio_racao_final,omitempty"`
	DataInicioRacaoFinalFonte string           `json:"data_inicio_racao_final_fonte,omitempty"` // informada | derivada
	Recebimentos              []MovimentoFicha `json:"recebimentos"`
	RecebidosCriadores        []MovimentoFicha `json:"recebidos_criadores"`
	TransferidosCriadores     []MovimentoFicha `json:"transferidos_criadores"`
}

// CalcularBalancoRacao monta o balanco (funcao pura). Total consumido: com a
// sobra deste lote lancada (lote finalizado), pelo estoque = sobra anterior +
// recebido - transferido - sobra deste lote; antes disso, a soma dos
// consumos diarios. Inicio da racao final: a data informada ou, sem ela, o
// primeiro movimento ou consumo de racao final.
func CalcularBalancoRacao(movs []MovimentoFicha, consumos []ConsumoFicha, retiradas int, inicioInformado *time.Time) BalancoRacao {
	b := BalancoRacao{FrangosConsumoProprio: retiradas, Recebimentos: []MovimentoFicha{},
		RecebidosCriadores: []MovimentoFicha{}, TransferidosCriadores: []MovimentoFicha{}}
	sort.SliceStable(movs, func(i, j int) bool { return movs[i].DataInterna.Before(movs[j].DataInterna) })
	var inicio *time.Time
	marcar := func(t time.Time) {
		if inicio == nil || t.Before(*inicio) {
			tt := t
			inicio = &tt
		}
	}
	var sobra float64
	temSobra := false
	for _, m := range movs {
		switch m.Movimento {
		case model.MovRecebimentoFabrica:
			b.RecebidoFabricaKg += m.PesoKg
			b.Recebimentos = append(b.Recebimentos, m)
		case model.MovSobraLoteAnterior:
			b.SobraLoteAnteriorKg += m.PesoKg
		case model.MovRecebidoCriador:
			b.RecebidoCriadoresKg += m.PesoKg
			b.RecebidosCriadores = append(b.RecebidosCriadores, m)
		case model.MovTransferidoCriador:
			b.TransferidoCriadoresKg += m.PesoKg
			b.TransferidosCriadores = append(b.TransferidosCriadores, m)
		case model.MovSobraFinal:
			sobra += m.PesoKg
			temSobra = true
		}
		if m.TipoFinal && m.Movimento != model.MovTransferidoCriador && m.Movimento != model.MovSobraFinal {
			marcar(m.DataInterna)
		}
	}
	for _, c := range consumos {
		b.ConsumoRegistradoKg += c.Kg
		if c.TipoFinal {
			marcar(c.Data)
		}
	}
	b.TotalRecebidoKg = b.RecebidoFabricaKg + b.RecebidoCriadoresKg
	disponivel := b.SobraLoteAnteriorKg + b.TotalRecebidoKg - b.TransferidoCriadoresKg
	if temSobra {
		b.SobraDesteLoteKg = ptr(roundTo(sobra, 3))
		b.TotalConsumidoKg = disponivel - sobra
		b.ConsumoFonte = "estoque"
		b.SaldoAtualKg = 0
	} else {
		b.TotalConsumidoKg = b.ConsumoRegistradoKg
		b.ConsumoFonte = "registros_diarios"
		b.SaldoAtualKg = disponivel - b.ConsumoRegistradoKg
	}
	if b.TotalConsumidoKg < 0 {
		b.TotalConsumidoKg = 0
	}
	for _, v := range []*float64{&b.SobraLoteAnteriorKg, &b.RecebidoFabricaKg, &b.RecebidoCriadoresKg, &b.TotalRecebidoKg,
		&b.TransferidoCriadoresKg, &b.TotalConsumidoKg, &b.ConsumoRegistradoKg, &b.SaldoAtualKg} {
		*v = roundTo(*v, 3)
	}
	if inicioInformado != nil {
		b.DataInicioRacaoFinal = ptr(inicioInformado.Format("2006-01-02"))
		b.DataInicioRacaoFinalFonte = "informada"
	} else if inicio != nil {
		b.DataInicioRacaoFinal = ptr(inicio.Format("2006-01-02"))
		b.DataInicioRacaoFinalFonte = "derivada"
	}
	return b
}

// BalancoRacaoLote le os movimentos, consumos e retiradas do lote e calcula o balanco.
func BalancoRacaoLote(db *gorm.DB, lote *model.Lote) (*BalancoRacao, error) {
	var rows []struct {
		ID              uuid.UUID
		DataRecebimento time.Time
		Movimento       string
		NFNumero        *string
		TipoNome        *string
		TipoFinal       bool
		ContraparteNome *string
		QuantidadeKg    float64
	}
	if err := db.Raw(`SELECT f.id, f.data_recebimento, f.movimento, f.nf_numero, t.nome AS tipo_nome,
			COALESCE(t.final, false) AS tipo_final, f.contraparte_nome, f.quantidade_kg
		FROM feed_receipts f LEFT JOIN tipos_racao t ON t.id = f.tipo_racao_id
		WHERE f.lote_id = ? AND f.deleted_at IS NULL ORDER BY f.data_recebimento, f.created_at`, lote.ID).Scan(&rows).Error; err != nil {
		return nil, err
	}
	movs := make([]MovimentoFicha, 0, len(rows))
	for _, r := range rows {
		movs = append(movs, MovimentoFicha{ID: r.ID, Data: r.DataRecebimento.Format("2006-01-02"), Movimento: r.Movimento,
			NFNumero: r.NFNumero, TipoRacao: r.TipoNome, Parceiro: r.ContraparteNome, PesoKg: r.QuantidadeKg,
			TipoFinal: r.TipoFinal, DataInterna: r.DataRecebimento})
	}
	var cons []struct {
		Data         time.Time
		QuantidadeKg float64
		TipoFinal    bool
	}
	if err := db.Raw(`SELECT c.data, c.quantidade_kg, COALESCE(t.final, false) AS tipo_final
		FROM feed_consumptions c LEFT JOIN tipos_racao t ON t.id = c.tipo_racao_id
		WHERE c.lote_id = ? AND c.deleted_at IS NULL ORDER BY c.data`, lote.ID).Scan(&cons).Error; err != nil {
		return nil, err
	}
	consumos := make([]ConsumoFicha, 0, len(cons))
	for _, c := range cons {
		consumos = append(consumos, ConsumoFicha{Data: c.Data, Kg: c.QuantidadeKg, TipoFinal: c.TipoFinal})
	}
	var retiradas int
	if err := db.Raw(`SELECT `+SQLRetiradasLote, lote.ID).Row().Scan(&retiradas); err != nil {
		return nil, err
	}
	b := CalcularBalancoRacao(movs, consumos, retiradas, lote.DataInicioRacaoFinal)
	return &b, nil
}
