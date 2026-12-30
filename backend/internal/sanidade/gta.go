package sanidade

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Direcoes da GTA (D106).
const (
	GTAEntrada = "entrada" // pintos de um dia: do incubatorio para a granja
	GTASaida   = "saida"   // frangos: da granja para o abate
)

// GTA e o REGISTRO de uma Guia de Transito Animal emitida pelo orgao estadual
// de defesa agropecuaria (D106). O Granjex nao emite GTA: guarda os dados da
// guia (digitados ou conferidos na foto) para a rastreabilidade do lote.
type GTA struct {
	ID                               uuid.UUID       `gorm:"type:uuid;primaryKey" json:"id"`
	LoteID                           uuid.UUID       `gorm:"type:uuid;not null" json:"lote_id"`
	Direcao                          string          `json:"direcao"`
	Numero                           *string         `json:"numero,omitempty"`
	Status                           *string         `json:"status,omitempty"`
	EmissorNome                      *string         `json:"emissor_nome,omitempty"`
	DataEmissao                      time.Time       `gorm:"type:date" json:"data_emissao"`
	Validade                         *time.Time      `gorm:"type:date" json:"validade,omitempty"`
	MunicipioEmissao                 *string         `json:"municipio_emissao,omitempty"`
	MeioTransporte                   *string         `json:"meio_transporte,omitempty"`
	Placa                            *string         `json:"placa,omitempty"`
	Lacre                            *string         `json:"lacre,omitempty"`
	Finalidade                       string          `json:"finalidade"`
	Especie                          string          `json:"especie"`
	Categoria                        *string         `json:"categoria,omitempty"`
	ProcedenciaDocumento             *string         `json:"procedencia_documento,omitempty"`
	ProcedenciaNome                  string          `json:"procedencia_nome"`
	ProcedenciaEstabelecimento       *string         `json:"procedencia_estabelecimento,omitempty"`
	ProcedenciaPropriedade           *string         `json:"procedencia_propriedade,omitempty"`
	ProcedenciaCodigoEstabelecimento *string         `json:"procedencia_codigo_estabelecimento,omitempty"`
	ProcedenciaNucleoMapa            *string         `json:"procedencia_nucleo_mapa,omitempty"`
	ProcedenciaUF                    *string         `gorm:"column:procedencia_uf" json:"procedencia_uf,omitempty"`
	DestinoDocumento                 *string         `json:"destino_documento,omitempty"`
	DestinoNome                      string          `json:"destino_nome"`
	DestinoEstabelecimento           *string         `json:"destino_estabelecimento,omitempty"`
	DestinoUF                        *string         `gorm:"column:destino_uf" json:"destino_uf,omitempty"`
	Machos                           *int            `json:"machos,omitempty"`
	Femeas                           *int            `json:"femeas,omitempty"`
	Quantidade                       int             `json:"quantidade"`
	Vacinacoes                       json.RawMessage `gorm:"type:jsonb" json:"vacinacoes"`
	Observacoes                      *string         `json:"observacoes,omitempty"`
	CodigoAutenticidade              *string         `json:"codigo_autenticidade,omitempty"`
	MidiaID                          *uuid.UUID      `gorm:"type:uuid" json:"midia_id,omitempty"`
	DataAbate                        *time.Time      `gorm:"type:date" json:"data_abate,omitempty"`
	CertificadoSanitario             *string         `json:"certificado_sanitario,omitempty"`
	JustificativaCarencia            *string         `json:"justificativa_carencia,omitempty"`
	RegistradoPor                    uuid.UUID       `gorm:"type:uuid" json:"registrado_por"`
	CreatedAt                        time.Time       `json:"created_at"`
	UpdatedAt                        time.Time       `json:"updated_at"`
	DeletedAt                        gorm.DeletedAt  `json:"-"`
	OpID                             *uuid.UUID      `gorm:"type:uuid" json:"-"`
}

// TableName da GTA.
func (GTA) TableName() string { return "gtas" }

// GTAVacinacao e uma vacinacao declarada na guia (ex.: Marek em 08/12).
type GTAVacinacao struct {
	Vacina string `json:"vacina" validate:"required,max=120"`
	Data   string `json:"data,omitempty" validate:"omitempty,len=10"`
}

// GTAInput e o corpo de POST /lotes/:id/gta e o payload da entidade gta do
// sync. Datas em AAAA-MM-DD.
type GTAInput struct {
	ID                               *uuid.UUID     `json:"id"`
	Direcao                          string         `json:"direcao" validate:"required,oneof=entrada saida"`
	Numero                           *string        `json:"numero" validate:"omitempty,max=40"`
	Status                           *string        `json:"status" validate:"omitempty,max=40"`
	EmissorNome                      *string        `json:"emissor_nome" validate:"omitempty,max=200"`
	DataEmissao                      string         `json:"data_emissao" validate:"omitempty,len=10"`
	Validade                         *string        `json:"validade" validate:"omitempty,len=10"`
	MunicipioEmissao                 *string        `json:"municipio_emissao" validate:"omitempty,max=100"`
	MeioTransporte                   *string        `json:"meio_transporte" validate:"omitempty,max=40"`
	Placa                            *string        `json:"placa" validate:"omitempty,max=10"`
	Lacre                            *string        `json:"lacre" validate:"omitempty,max=40"`
	Finalidade                       string         `json:"finalidade" validate:"omitempty,max=100"`
	Especie                          string         `json:"especie" validate:"omitempty,max=60"`
	Categoria                        *string        `json:"categoria" validate:"omitempty,max=100"`
	ProcedenciaDocumento             *string        `json:"procedencia_documento" validate:"omitempty,max=18"`
	ProcedenciaNome                  string         `json:"procedencia_nome" validate:"omitempty,max=200"`
	ProcedenciaEstabelecimento       *string        `json:"procedencia_estabelecimento" validate:"omitempty,max=200"`
	ProcedenciaPropriedade           *string        `json:"procedencia_propriedade" validate:"omitempty,max=40"`
	ProcedenciaCodigoEstabelecimento *string        `json:"procedencia_codigo_estabelecimento" validate:"omitempty,max=40"`
	ProcedenciaNucleoMapa            *string        `json:"procedencia_nucleo_mapa" validate:"omitempty,max=40"`
	ProcedenciaUF                    *string        `json:"procedencia_uf" validate:"omitempty,len=2"`
	DestinoDocumento                 *string        `json:"destino_documento" validate:"omitempty,max=18"`
	DestinoNome                      string         `json:"destino_nome" validate:"omitempty,max=200"`
	DestinoEstabelecimento           *string        `json:"destino_estabelecimento" validate:"omitempty,max=200"`
	DestinoUF                        *string        `json:"destino_uf" validate:"omitempty,len=2"`
	Machos                           *int           `json:"machos" validate:"omitempty,gte=0"`
	Femeas                           *int           `json:"femeas" validate:"omitempty,gte=0"`
	Quantidade                       int            `json:"quantidade" validate:"gte=0"`
	Vacinacoes                       []GTAVacinacao `json:"vacinacoes" validate:"omitempty,max=20,dive"`
	Observacoes                      *string        `json:"observacoes" validate:"omitempty,max=2000"`
	CodigoAutenticidade              *string        `json:"codigo_autenticidade" validate:"omitempty,max=80"`
	MidiaID                          *uuid.UUID     `json:"midia_id"`
	DataAbate                        *string        `json:"data_abate" validate:"omitempty,len=10"`
	CertificadoSanitario             *string        `json:"certificado_sanitario" validate:"omitempty,max=100"`
	JustificativaCarencia            *string        `json:"justificativa_carencia" validate:"omitempty,max=1000"`
}

// Erros do registro de GTA.
var ErrQuantidadeExcede = errors.New("quantidade maior que as aves vivas do lote")

// ValidacaoError e um dado invalido do registro (vira 422 / recusa do sync).
type ValidacaoError struct {
	Campo    string
	Mensagem string
}

func (e *ValidacaoError) Error() string { return e.Campo + ": " + e.Mensagem }

func invalida(campo, msg string) *ValidacaoError { return &ValidacaoError{Campo: campo, Mensagem: msg} }

// CarenciaError: lote em carencia na data de abate e sem justificativa (D26).
type CarenciaError struct{ Medicamentos []Medicamento }

func (e *CarenciaError) Error() string {
	nomes := make([]string, 0, len(e.Medicamentos))
	for _, m := range e.Medicamentos {
		nomes = append(nomes, m.Nome)
	}
	return "lote em carencia de medicamento na data de abate: " + strings.Join(nomes, ", ")
}

func parseDia(campo, s string) (time.Time, error) {
	t, err := time.Parse("2006-01-02", s)
	if err != nil {
		return time.Time{}, invalida(campo, "use o formato AAAA-MM-DD")
	}
	return t, nil
}

func limpo(p *string) *string {
	if p == nil {
		return nil
	}
	s := strings.TrimSpace(*p)
	if s == "" {
		return nil
	}
	return &s
}

func maiusculo(p *string) *string {
	p = limpo(p)
	if p == nil {
		return nil
	}
	s := strings.ToUpper(*p)
	return &s
}

// avesVivasTx: alojadas menos mortalidade/eliminacao registradas. Os mortos
// na chegada (DOA) ja estao fora de lotes.quantidade (D104).
func avesVivasTx(tx *gorm.DB, lote *model.Lote) (int, error) {
	var mortas int
	err := tx.Raw(`SELECT (SELECT COALESCE(SUM(quantidade), 0) FROM mortalidades WHERE lote_id = ? AND deleted_at IS NULL)
		+ (SELECT COALESCE(SUM(quantidade), 0) FROM retiradas_aves WHERE lote_id = ? AND deleted_at IS NULL)`, lote.ID, lote.ID).Row().Scan(&mortas)
	return lote.Quantidade - mortas, err
}

// carenciaTx e LoteEmCarencia dentro de uma transacao.
func carenciaTx(tx *gorm.DB, loteID uuid.UUID, abate time.Time) (bool, []Medicamento, error) {
	var meds []model.Medicamento
	if err := tx.Where("lote_id = ? AND periodo_carencia_dias > 0", loteID).Order("data_inicio").Find(&meds).Error; err != nil {
		return false, nil, err
	}
	em, lista := CalcularCarencia(meds, abate)
	return em, lista, nil
}

// GravarGTA valida e grava (ou edita) o registro de GTA do lote. E usada pela
// rota REST e pelo sync, sempre dentro da transacao do chamador.
//
// Saida (abate): data de abate obrigatoria, quantidade ate as aves vivas e
// bloqueio por carencia na data de abate sem justificativa (D26).
// Entrada (pintos): sem data de abate e sem as regras de carencia e de aves
// vivas, porque a guia chega antes ou junto do alojamento (D107).
func GravarGTA(tx *gorm.DB, lote *model.Lote, userID uuid.UUID, in GTAInput, id uuid.UUID, opID *uuid.UUID, exists bool, hoje time.Time) (*GTA, bool, error) {
	g := &GTA{
		ID: id, LoteID: lote.ID, Direcao: in.Direcao, Numero: limpo(in.Numero), Status: limpo(in.Status),
		EmissorNome: limpo(in.EmissorNome), MunicipioEmissao: limpo(in.MunicipioEmissao),
		MeioTransporte: limpo(in.MeioTransporte), Placa: maiusculo(in.Placa), Lacre: limpo(in.Lacre),
		Finalidade: strings.TrimSpace(in.Finalidade), Especie: strings.TrimSpace(in.Especie), Categoria: limpo(in.Categoria),
		ProcedenciaDocumento: limpo(in.ProcedenciaDocumento), ProcedenciaNome: strings.TrimSpace(in.ProcedenciaNome),
		ProcedenciaEstabelecimento: limpo(in.ProcedenciaEstabelecimento), ProcedenciaPropriedade: limpo(in.ProcedenciaPropriedade),
		ProcedenciaCodigoEstabelecimento: limpo(in.ProcedenciaCodigoEstabelecimento), ProcedenciaNucleoMapa: limpo(in.ProcedenciaNucleoMapa),
		ProcedenciaUF: maiusculo(in.ProcedenciaUF), DestinoDocumento: limpo(in.DestinoDocumento),
		DestinoNome: strings.TrimSpace(in.DestinoNome), DestinoEstabelecimento: limpo(in.DestinoEstabelecimento),
		DestinoUF: maiusculo(in.DestinoUF), Machos: in.Machos, Femeas: in.Femeas, Quantidade: in.Quantidade,
		Observacoes: limpo(in.Observacoes), CodigoAutenticidade: limpo(in.CodigoAutenticidade), MidiaID: in.MidiaID,
		CertificadoSanitario: limpo(in.CertificadoSanitario), RegistradoPor: userID, OpID: opID,
	}
	// Data de emissao informada (a da guia); sem ela, hoje.
	g.DataEmissao = dia(hoje)
	if strings.TrimSpace(in.DataEmissao) != "" {
		d, err := parseDia("data_emissao", in.DataEmissao)
		if err != nil {
			return nil, false, err
		}
		g.DataEmissao = d
	}
	if in.Validade != nil && strings.TrimSpace(*in.Validade) != "" {
		v, err := parseDia("validade", *in.Validade)
		if err != nil {
			return nil, false, err
		}
		if v.Before(g.DataEmissao) {
			return nil, false, invalida("validade", "A validade não pode ser anterior à emissão.")
		}
		g.Validade = &v
	}
	// Quantidade = machos + femeas quando a guia separa por sexo.
	if g.Machos != nil || g.Femeas != nil {
		soma := 0
		if g.Machos != nil {
			soma += *g.Machos
		}
		if g.Femeas != nil {
			soma += *g.Femeas
		}
		if g.Quantidade != 0 && g.Quantidade != soma {
			return nil, false, invalida("quantidade", "A quantidade deve ser a soma de machos e fêmeas.")
		}
		g.Quantidade = soma
	}
	if g.Quantidade <= 0 {
		return nil, false, invalida("quantidade", "Informe a quantidade de aves da guia.")
	}
	for _, v := range in.Vacinacoes {
		if v.Data != "" {
			if _, err := parseDia("vacinacoes.data", v.Data); err != nil {
				return nil, false, err
			}
		}
	}
	vacs := in.Vacinacoes
	if vacs == nil {
		vacs = []GTAVacinacao{}
	}
	raw, err := json.Marshal(vacs)
	if err != nil {
		return nil, false, err
	}
	g.Vacinacoes = raw
	if g.Especie == "" {
		g.Especie = "Gallus gallus domesticus"
	}

	var granjaNome string
	if err := tx.Raw(`SELECT COALESCE(gr.nome, '') FROM galpaos ga LEFT JOIN granjas gr ON gr.id = ga.granja_id WHERE ga.id = ?`,
		lote.GalpaoID).Row().Scan(&granjaNome); err != nil && !errors.Is(err, sql.ErrNoRows) {
		return nil, false, err
	}

	carenciaJustificada := false
	switch g.Direcao {
	case GTAEntrada:
		if g.Finalidade == "" {
			g.Finalidade = "Engorda"
		}
		if g.ProcedenciaNome == "" {
			return nil, false, invalida("procedencia_nome", "Informe a procedência (incubatório).")
		}
		if g.DestinoNome == "" {
			g.DestinoNome = granjaNome
		}
		g.DataAbate = nil // entrada nunca tem data de abate (D107)
	default:
		if g.Finalidade == "" {
			g.Finalidade = "Abate"
		}
		if g.ProcedenciaNome == "" {
			g.ProcedenciaNome = granjaNome
		}
		if g.DestinoNome == "" {
			return nil, false, invalida("destino_nome", "Informe o destino (frigorífico).")
		}
		if in.DataAbate == nil || strings.TrimSpace(*in.DataAbate) == "" {
			return nil, false, invalida("data_abate", "Informe a data de abate.")
		}
		abate, err := parseDia("data_abate", *in.DataAbate)
		if err != nil {
			return nil, false, err
		}
		g.DataAbate = &abate
		vivas, err := avesVivasTx(tx, lote)
		if err != nil {
			return nil, false, err
		}
		if g.Quantidade > vivas {
			return nil, false, ErrQuantidadeExcede
		}
		em, meds, err := carenciaTx(tx, lote.ID, abate)
		if err != nil {
			return nil, false, err
		}
		just := ""
		if in.JustificativaCarencia != nil {
			just = strings.TrimSpace(*in.JustificativaCarencia)
		}
		if em && just == "" {
			return nil, false, &CarenciaError{Medicamentos: meds}
		}
		if em {
			g.JustificativaCarencia = &just
			carenciaJustificada = true
		}
	}
	if g.DestinoNome == "" || g.ProcedenciaNome == "" {
		return nil, false, invalida("destino_nome", "Informe procedência e destino.")
	}

	if exists {
		err = tx.Model(&GTA{}).Where("id = ?", id).Select("*").Omit("id", "lote_id", "created_at", "updated_at", "deleted_at").Updates(g).Error
	} else {
		err = tx.Create(g).Error
	}
	if err != nil {
		return nil, false, err
	}
	return g, carenciaJustificada, nil
}

// EventoGTA e o dado da trilha de auditoria de uma GTA registrada.
func EventoGTA(g *GTA, carenciaJustificada bool) map[string]interface{} {
	ev := map[string]interface{}{
		"gta_id": g.ID.String(), "direcao": g.Direcao, "destino": g.DestinoNome, "procedencia": g.ProcedenciaNome,
		"quantidade": g.Quantidade, "data_emissao": g.DataEmissao.Format("2006-01-02"), "carencia_justificada": carenciaJustificada,
	}
	if g.Numero != nil {
		ev["numero"] = *g.Numero
	}
	if g.DataAbate != nil {
		ev["data_abate"] = g.DataAbate.Format("2006-01-02")
	}
	return ev
}

// AvesVivas devolve alojadas menos mortalidade/eliminacao registradas.
func (s *Service) AvesVivas(ctx context.Context, lote *model.Lote) (int, error) {
	return avesVivasTx(s.db.WithContext(ctx), lote)
}

// RegistrarGTA grava o registro da GTA (REST) e o evento da trilha na mesma
// transacao, inclusive o fato de a carencia ter sido justificada.
func (s *Service) RegistrarGTA(ctx context.Context, userID uuid.UUID, lote *model.Lote, in GTAInput) (*GTA, error) {
	id := uuid.New()
	if in.ID != nil && *in.ID != uuid.Nil {
		id = *in.ID
	}
	var g *GTA
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var just bool
		var err error
		g, just, err = GravarGTA(tx, lote, userID, in, id, nil, false, s.now())
		if err != nil {
			return err
		}
		return s.audit.RegistrarEventoTx(tx, lote.ID, "gta", EventoGTA(g, just))
	})
	if err != nil {
		return nil, err
	}
	return g, nil
}

// ListarGTAs devolve as GTAs do lote, da mais recente para a mais antiga.
func (s *Service) ListarGTAs(ctx context.Context, loteID uuid.UUID) ([]GTA, error) {
	var out []GTA
	err := s.db.WithContext(ctx).Where("lote_id = ?", loteID).Order("data_emissao DESC, created_at DESC").Find(&out).Error
	return out, err
}

// BuscarGTA devolve a GTA, desde que seja do lote informado.
func (s *Service) BuscarGTA(ctx context.Context, loteID, gtaID uuid.UUID) (*GTA, error) {
	var g GTA
	err := s.db.WithContext(ctx).Where("id = ? AND lote_id = ?", gtaID, loteID).First(&g).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrNaoEncontrado
	}
	return &g, err
}

// EventoVacinacao e o dado da trilha de auditoria de uma vacinacao.
func EventoVacinacao(v *model.Vacinacao) map[string]interface{} {
	return map[string]interface{}{
		"vacinacao_id": v.ID.String(), "vacina": v.Vacina, "data": v.Data.Format("2006-01-02"),
		"local": v.Local, "tipo_produto": v.TipoProduto,
	}
}

// GravarVacinacao grava (ou edita) a vacinacao e da baixa na vacina programada
// pendente mais proxima com o mesmo nome. Usada pela REST e pelo sync.
func GravarVacinacao(tx *gorm.DB, v *model.Vacinacao, exists bool) error {
	if v.Local == "" {
		v.Local = model.VacinaLocalCampo
	}
	if v.TipoProduto == "" {
		v.TipoProduto = "vacina"
	}
	if v.LoteOrigemID != nil {
		var n int64
		if err := tx.Raw(`SELECT count(*) FROM lote_origens WHERE id = ? AND lote_id = ? AND deleted_at IS NULL`,
			*v.LoteOrigemID, v.LoteID).Row().Scan(&n); err != nil {
			return err
		}
		if n == 0 {
			return invalida("lote_origem_id", "A origem informada não é deste lote.")
		}
	}
	if exists {
		return tx.Exec(`UPDATE vacinacoes SET data = ?, vacina = ?, lote_produto = ?, via_administracao = ?, responsavel = ?,
		        observacao = ?, local = ?, lote_origem_id = ?, dose = ?, fabricante = ?, tipo_produto = ?, op_id = ? WHERE id = ?`,
			v.Data, v.Vacina, v.LoteProduto, v.ViaAdministracao, v.Responsavel, v.Observacao, v.Local, v.LoteOrigemID,
			v.Dose, v.Fabricante, v.TipoProduto, v.OpID, v.ID).Error
	}
	if err := tx.Create(v).Error; err != nil {
		return err
	}
	return tx.Exec(`UPDATE vacinas_programadas SET status = 'aplicada', vacinacao_id = ?
	    WHERE id = (SELECT id FROM vacinas_programadas
	                 WHERE lote_id = ? AND status = 'pendente' AND lower(vacina) = lower(?)
	                 ORDER BY abs(data_prevista - ?::date) LIMIT 1)`,
		v.ID, v.LoteID, v.Vacina, v.Data).Error
}
