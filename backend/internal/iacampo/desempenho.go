package iacampo

import (
	"context"
	"fmt"
	"math"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
)

// prioridadePapel: o rotulo do veterinario vale mais que o do tecnico, que
// vale mais que o do produtor.
func prioridadePapel(p string) int {
	switch p {
	case PapelVeterinario:
		return 3
	case PapelTecnico:
		return 2
	}
	return 1
}

// melhoresRotulos devolve, por captura, o valor do rotulo de maior peso
// (empate: o mais recente). Rotulo "confirmado" sem valor usa a estimativa.
func (s *Service) melhoresRotulos(ctx context.Context, capturas []uuid.UUID) (map[uuid.UUID]float64, error) {
	out := map[uuid.UUID]float64{}
	if len(capturas) == 0 {
		return out, nil
	}
	var rots []Rotulo
	if err := s.db.WithContext(ctx).Where("captura_id IN ? AND valor IS NOT NULL", capturas).Order("updated_at").Find(&rots).Error; err != nil {
		return nil, err
	}
	melhor := map[uuid.UUID]int{}
	for _, r := range rots {
		if p := prioridadePapel(r.Papel); p >= melhor[r.CapturaID] {
			melhor[r.CapturaID] = p
			out[r.CapturaID] = *r.Valor
		}
	}
	return out, nil
}

// paresPeso junta as estimativas de peso do lote com a verdade de campo:
// o rotulo (peso real informado pelo tecnico) ou a pesagem com balanca do
// mesmo lote ate 1 dia de distancia.
func (s *Service) paresPeso(ctx context.Context, loteID uuid.UUID) ([]ParPeso, error) {
	var rs []Resultado
	if err := s.db.WithContext(ctx).Where("lote_id = ? AND tipo = ? AND valor_bruto IS NOT NULL", loteID, TipoPeso).
		Order("medido_em").Find(&rs).Error; err != nil {
		return nil, err
	}
	if len(rs) == 0 {
		return nil, nil
	}
	ids := make([]uuid.UUID, len(rs))
	for i, r := range rs {
		ids[i] = r.CapturaID
	}
	rots, err := s.melhoresRotulos(ctx, ids)
	if err != nil {
		return nil, err
	}
	var pesagens []struct {
		Data       time.Time
		PesoMedioG float64
	}
	if err := s.db.WithContext(ctx).Raw(`SELECT data, peso_medio_g FROM pesagens WHERE lote_id = ? AND deleted_at IS NULL ORDER BY data`, loteID).
		Scan(&pesagens).Error; err != nil {
		return nil, err
	}
	var pares []ParPeso
	for _, r := range rs {
		if v, ok := rots[r.CapturaID]; ok {
			pares = append(pares, ParPeso{Quando: r.MedidoEm, BrutoG: *r.ValorBruto, RealG: v, Origem: "rotulo", Captura: r.CapturaID.String()})
			continue
		}
		dia := time.Date(r.MedidoEm.Year(), r.MedidoEm.Month(), r.MedidoEm.Day(), 0, 0, 0, 0, time.UTC)
		melhor, dist := -1.0, math.MaxFloat64
		for _, p := range pesagens {
			d := math.Abs(p.Data.UTC().Sub(dia).Hours())
			if d <= 24 && d < dist {
				melhor, dist = p.PesoMedioG, d
			}
		}
		if melhor > 0 {
			pares = append(pares, ParPeso{Quando: r.MedidoEm, BrutoG: *r.ValorBruto, RealG: melhor, Origem: "pesagem", Captura: r.CapturaID.String()})
		}
	}
	return pares, nil
}

// DesempenhoCama e a concordancia do escore estimado com os rotulos.
type DesempenhoCama struct {
	NRotulos        int      `json:"n_rotulos"`
	MAE             *float64 `json:"mae"`
	ConcordanciaPct *float64 `json:"concordancia_pct"`
}

// DesempenhoSom resume o feedback dos alertas acusticos.
type DesempenhoSom struct {
	NLeituras       int `json:"n_leituras"`
	Alertas         int `json:"alertas"`
	FalsosPositivos int `json:"falsos_positivos"`
	Reconhecidos    int `json:"reconhecidos"`
}

// DesempenhoPeso e a calibracao do lote com os pares usados.
type DesempenhoPeso struct {
	Calibracao
	Pares []ParPeso `json:"pares"`
}

// Desempenho e a precisao medida exibida ao usuario.
type Desempenho struct {
	Selo string         `json:"selo"`
	Peso DesempenhoPeso `json:"peso"`
	Cama DesempenhoCama `json:"cama"`
	Som  DesempenhoSom  `json:"som"`
}

// Desempenho calcula a precisao medida do lote.
func (s *Service) Desempenho(ctx context.Context, loteID uuid.UUID) (Desempenho, error) {
	d := Desempenho{Selo: SeloBeta}
	pares, err := s.paresPeso(ctx, loteID)
	if err != nil {
		return d, err
	}
	if pares == nil {
		pares = []ParPeso{}
	}
	d.Peso = DesempenhoPeso{Calibracao: Calibrar(pares), Pares: pares}

	var camas []Resultado
	if err := s.db.WithContext(ctx).Where("lote_id = ? AND tipo = ? AND valor IS NOT NULL", loteID, TipoCama).Find(&camas).Error; err != nil {
		return d, err
	}
	ids := make([]uuid.UUID, len(camas))
	for i, r := range camas {
		ids[i] = r.CapturaID
	}
	rots, err := s.melhoresRotulos(ctx, ids)
	if err != nil {
		return d, err
	}
	var pc []ParCama
	for _, r := range camas {
		if v, ok := rots[r.CapturaID]; ok {
			pc = append(pc, ParCama{Estimado: *r.Valor, Rotulo: v})
		}
	}
	d.Cama.NRotulos = len(pc)
	d.Cama.MAE, d.Cama.ConcordanciaPct = ConcordanciaCama(pc)

	var som struct {
		N, Alertas, Falsos, Reconhecidos int
	}
	err = s.db.WithContext(ctx).Raw(`SELECT
		(SELECT count(*) FROM ia_campo_resultados WHERE lote_id = @l AND tipo = 'som') AS n,
		(SELECT count(*) FROM ia_campo_alertas WHERE lote_id = @l) AS alertas,
		(SELECT count(*) FROM ia_campo_alertas WHERE lote_id = @l AND estado = 'falso_positivo') AS falsos,
		(SELECT count(*) FROM ia_campo_alertas WHERE lote_id = @l AND estado = 'reconhecido') AS reconhecidos`,
		map[string]interface{}{"l": loteID}).Scan(&som).Error
	d.Som = DesempenhoSom{NLeituras: som.N, Alertas: som.Alertas, FalsosPositivos: som.Falsos, Reconhecidos: som.Reconhecidos}
	return d, err
}

// TendenciaSom devolve a serie do indice respiratorio do galpao.
func (s *Service) TendenciaSom(ctx context.Context, galpaoID uuid.UUID, dias int) (Tendencia, error) {
	if dias <= 0 || dias > 90 {
		dias = 21
	}
	var rs []Resultado
	desde := s.now().UTC().AddDate(0, 0, -dias)
	if err := s.db.WithContext(ctx).Where("galpao_id = ? AND tipo = ? AND valor IS NOT NULL AND medido_em >= ?", galpaoID, TipoSom, desde).
		Order("medido_em").Find(&rs).Error; err != nil {
		return Tendencia{}, err
	}
	pts := make([]Ponto, len(rs))
	for i, r := range rs {
		pts[i] = Ponto{Em: r.MedidoEm, Valor: *r.Valor}
	}
	return CalcularTendencia(pts), nil
}

// Ultimo e o resultado mais recente de um tipo.
type Ultimo struct {
	Resultado
	Regiao *string `json:"regiao,omitempty"`
}

// Resumo alimenta a tela "IA de campo (Beta)" do lote.
type Resumo struct {
	Selo         string           `json:"selo"`
	Config       ConfigGranja     `json:"config"`
	Inferencia   StatusInferencia `json:"inferencia"`
	Cama         *Ultimo          `json:"cama,omitempty"`
	Peso         *Ultimo          `json:"peso,omitempty"`
	Som          *Ultimo          `json:"som,omitempty"`
	Desempenho   Desempenho       `json:"desempenho"`
	TendenciaSom Tendencia        `json:"tendencia_som"`
	Alertas      []Alerta         `json:"alertas"`
	Pendentes    int64            `json:"pendentes"`
}

func (s *Service) ultimo(ctx context.Context, loteID uuid.UUID, tipo string) (*Ultimo, error) {
	var u Ultimo
	res := s.db.WithContext(ctx).Table("ia_campo_resultados r").Select("r.*, c.regiao").
		Joins("JOIN ia_campo_capturas c ON c.id = r.captura_id").
		Where("r.lote_id = ? AND r.tipo = ?", loteID, tipo).Order("r.medido_em DESC").Limit(1).Scan(&u)
	if res.Error != nil || res.RowsAffected == 0 {
		return nil, res.Error
	}
	return &u, nil
}

// Resumo monta os cards da tela do lote.
func (s *Service) Resumo(ctx context.Context, lote *model.Lote) (*Resumo, error) {
	granjaID, err := s.GranjaDoLote(ctx, lote)
	if err != nil {
		return nil, err
	}
	r := &Resumo{Selo: SeloBeta, Inferencia: s.Status(ctx)}
	if r.Config, err = s.Config(ctx, granjaID); err != nil {
		return nil, err
	}
	for tipo, dst := range map[string]**Ultimo{TipoCama: &r.Cama, TipoPeso: &r.Peso, TipoSom: &r.Som} {
		if *dst, err = s.ultimo(ctx, lote.ID, tipo); err != nil {
			return nil, err
		}
	}
	if r.Desempenho, err = s.Desempenho(ctx, lote.ID); err != nil {
		return nil, err
	}
	if r.TendenciaSom, err = s.TendenciaSom(ctx, lote.GalpaoID, 21); err != nil {
		return nil, err
	}
	if r.Alertas, err = s.Alertas(ctx, lote.ID, 10); err != nil {
		return nil, err
	}
	err = s.db.WithContext(ctx).Model(&Captura{}).Where("lote_id = ? AND status IN ?", lote.ID, []string{StatusPendente, StatusProcessando}).
		Count(&r.Pendentes).Error
	return r, err
}

func numBR(v float64, casas int) string {
	return strings.Replace(fmt.Sprintf("%.*f", casas, v), ".", ",", 1)
}

// ResumoAssistente devolve linhas de texto para o contexto do assistente
// (so numeros agregados, nunca midia; selo Beta e precisao medida).
func (s *Service) ResumoAssistente(ctx context.Context, loteID uuid.UUID) []string {
	var lote model.Lote
	if err := s.db.WithContext(ctx).Select("id", "galpao_id").First(&lote, "id = ?", loteID).Error; err != nil {
		return nil
	}
	desde := s.now().UTC().AddDate(0, 0, -7)
	var linhas []string
	if u, err := s.ultimo(ctx, loteID, TipoSom); err == nil && u != nil && u.Valor != nil && u.MedidoEm.After(desde) {
		t, _ := s.TendenciaSom(ctx, lote.GalpaoID, 21)
		l := fmt.Sprintf("Som do galpão (Beta, heurístico, precisão ainda não validada): índice respiratório %s/100", numBR(*u.Valor, 0))
		if t.Inclinacao48h != nil {
			l += fmt.Sprintf(", variação de %s/dia em 48 h", numBR(*t.Inclinacao48h, 1))
		}
		if t.Estado == EstadoAtencao {
			l += ", acima da linha de base do galpão (sinal de atenção, não é diagnóstico)"
		}
		linhas = append(linhas, l)
	}
	d, err := s.Desempenho(ctx, loteID)
	if err != nil {
		return linhas
	}
	if u, err := s.ultimo(ctx, loteID, TipoPeso); err == nil && u != nil && u.Valor != nil && u.MedidoEm.After(desde) {
		prec := "ainda sem comparação com a balança"
		if d.Peso.MAPEPct != nil {
			prec = fmt.Sprintf("erro médio medido de %s%% em %d comparações com a balança", numBR(*d.Peso.MAPEPct, 1), d.Peso.NPares)
		}
		linhas = append(linhas, fmt.Sprintf("Peso estimado por câmera (Beta, %s; não substitui a balança): %s g", prec, numBR(*u.Valor, 0)))
	}
	if u, err := s.ultimo(ctx, loteID, TipoCama); err == nil && u != nil && u.Valor != nil && u.MedidoEm.After(desde) {
		prec := "ainda sem rótulos do técnico"
		if d.Cama.ConcordanciaPct != nil {
			prec = fmt.Sprintf("concordância de %s%% com o técnico, tolerância de 1 ponto", numBR(*d.Cama.ConcordanciaPct, 0))
		}
		linhas = append(linhas, fmt.Sprintf("Escore de cama estimado por foto (Beta, escala 0 a 4, %s): %s", prec, numBR(*u.Valor, 1)))
	}
	return linhas
}
