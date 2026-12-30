package operacional

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/authz"
	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/FBSNSOUSA/egranja/backend/internal/service"
	"github.com/gin-gonic/gin"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Fechamento da ficha (D132, D133): o estado do dossie do lote (rascunho ->
// pronto -> entregue, "a ficha volta no 1o caminhao"), a ciencia digital do
// tecnico, do parceiro e do veterinario (nome + CRMV) com o hash do documento
// e a foto do papel assinado como comprovante. Ciencia nao e assinatura com
// valor juridico.

// Estados do dossie.
const (
	DossieRascunho = "rascunho"
	DossiePronto   = "pronto"
	DossieEntregue = "entregue"
)

// Papeis da ciencia do fechamento.
const (
	CienciaTecnico     = "tecnico"
	CienciaParceiro    = "parceiro"
	CienciaVeterinario = "veterinario"
)

// HashDocumento e o SHA-256 (hex) do conteudo do documento. Hoje recebe o JSON
// do dossie; na Onda C2 recebera os bytes do PDF da ficha.
func HashDocumento(conteudo []byte) string {
	s := sha256.Sum256(conteudo)
	return hex.EncodeToString(s[:])
}

// dossieDocumento e o conteudo da ficha que entra no hash (ordem fixa).
type dossieDocumento struct {
	LoteID            uuid.UUID          `json:"lote_id"`
	CodigoIntegradora *string            `json:"codigo_integradora"`
	DataAlojamento    string             `json:"data_alojamento"`
	DataFinalizacao   *string            `json:"data_finalizacao"`
	Quantidade        int                `json:"quantidade"`
	Fechamento        json.RawMessage    `json:"fechamento"`
	Visitas           []dossieVisita     `json:"visitas"`
	Orientacoes       []dossieOrientacao `json:"orientacoes"`
	Romaneios         *TotaisRomaneios   `json:"romaneios"`
}

type dossieVisita struct {
	ID          uuid.UUID         `json:"id"`
	RealizadaEm string            `json:"realizada_em"`
	IdadeDias   int               `json:"idade_dias"`
	Visto       bool              `json:"visto"`
	Avaliacoes  []VisitaAvaliacao `json:"avaliacoes"`
}

type dossieOrientacao struct {
	Data  string `json:"data"`
	Texto string `json:"texto"`
}

// ConteudoDossie monta o JSON canonico do dossie (o que a ciencia confirma).
func ConteudoDossie(db *gorm.DB, loteID uuid.UUID) ([]byte, error) {
	var l model.Lote
	if err := db.First(&l, "id = ?", loteID).Error; err != nil {
		return nil, err
	}
	doc := dossieDocumento{LoteID: l.ID, CodigoIntegradora: l.CodigoIntegradora, DataAlojamento: l.DataAlojamento.Format(layoutData),
		Quantidade: l.Quantidade, Visitas: []dossieVisita{}, Orientacoes: []dossieOrientacao{}}
	if l.DataFinalizacao != nil {
		f := l.DataFinalizacao.Format(layoutData)
		doc.DataFinalizacao = &f
	}
	var fech []byte
	if err := db.Raw(`SELECT to_jsonb(f) - 'created_at' - 'updated_at' FROM lote_fechamentos f WHERE f.lote_id = ?`, loteID).Row().Scan(&fech); err == nil {
		doc.Fechamento = fech
	}
	visitas, err := CarregarVisitas(db, loteID)
	if err != nil {
		return nil, err
	}
	for _, v := range visitas {
		doc.Visitas = append(doc.Visitas, dossieVisita{ID: v.ID, RealizadaEm: v.RealizadaEm.UTC().Format(time.RFC3339),
			IdadeDias: v.IdadeDias, Visto: v.VistoEm != nil, Avaliacoes: v.Avaliacoes})
	}
	var ors []OrientacaoTecnica
	if err := db.Where("lote_id = ?", loteID).Order("data, created_at, id").Find(&ors).Error; err != nil {
		return nil, err
	}
	for _, o := range ors {
		doc.Orientacoes = append(doc.Orientacoes, dossieOrientacao{Data: o.Data.Format(layoutData), Texto: o.Texto})
	}
	if doc.Romaneios, err = ResumoRomaneios(db, loteID); err != nil {
		return nil, err
	}
	return json.Marshal(doc)
}

// HashDossie e o hash do conteudo atual do dossie.
func HashDossie(db *gorm.DB, loteID uuid.UUID) (string, error) {
	c, err := ConteudoDossie(db, loteID)
	if err != nil {
		return "", err
	}
	return HashDocumento(c), nil
}

// LoteDossie e o estado da ficha do lote.
type LoteDossie struct {
	LoteID             uuid.UUID  `gorm:"primaryKey" json:"lote_id"`
	Estado             string     `json:"estado"`
	HashDocumento      *string    `json:"hash_documento,omitempty"`
	ProntoEm           *time.Time `json:"pronto_em,omitempty"`
	ProntoPor          *uuid.UUID `json:"pronto_por,omitempty"`
	EntregueEm         *time.Time `json:"entregue_em,omitempty"`
	EntreguePor        *uuid.UUID `json:"entregue_por,omitempty"`
	ComprovanteMidiaID *uuid.UUID `json:"comprovante_midia_id,omitempty"`
	ComprovanteEm      *time.Time `json:"comprovante_em,omitempty"`
	CreatedAt          time.Time  `json:"-"`
	UpdatedAt          time.Time  `json:"updated_at"`
}

// TableName da tabela.
func (LoteDossie) TableName() string { return "lote_dossies" }

// LoteCiencia e a ciencia digital de um papel no fechamento.
type LoteCiencia struct {
	ID            uuid.UUID  `gorm:"primaryKey;default:gen_random_uuid()" json:"id"`
	LoteID        uuid.UUID  `json:"lote_id"`
	Papel         string     `json:"papel"`
	UsuarioID     *uuid.UUID `json:"usuario_id,omitempty"`
	Nome          string     `json:"nome"`
	CRMV          *string    `gorm:"column:crmv" json:"crmv,omitempty"`
	CienteEm      time.Time  `json:"ciente_em"`
	HashDocumento string     `json:"hash_documento"`
	RegistradoPor *uuid.UUID `json:"registrado_por,omitempty"`
	// Vigente: o documento nao mudou depois da ciencia.
	Vigente   bool      `gorm:"-" json:"vigente"`
	CreatedAt time.Time `json:"-"`
}

// TableName da tabela.
func (LoteCiencia) TableName() string { return "lote_ciencias" }

// DossieResposta e o GET /lotes/:id/fechamento/dossie.
type DossieResposta struct {
	LoteDossie
	HashAtual         string        `json:"hash_atual"`
	DocumentoAlterado bool          `json:"documento_alterado"`
	DataFechamento    *string       `json:"data_fechamento,omitempty"`
	Ciencias          []LoteCiencia `json:"ciencias"`
	Pendentes         []string      `json:"pendentes"`
}

// carregarDossie le (ou devolve o rascunho padrao) do lote.
func carregarDossie(db *gorm.DB, loteID uuid.UUID) (LoteDossie, error) {
	d := LoteDossie{LoteID: loteID, Estado: DossieRascunho}
	res := db.Where("lote_id = ?", loteID).Limit(1).Find(&d)
	return d, res.Error
}

// EstadoDossie devolve o estado da ficha do lote (rascunho sem registro).
func EstadoDossie(db *gorm.DB, loteID uuid.UUID) (string, error) {
	d, err := carregarDossie(db, loteID)
	return d.Estado, err
}

// MontarDossie monta a resposta com o hash atual e as ciencias.
func MontarDossie(db *gorm.DB, l *model.Lote) (*DossieResposta, error) {
	d, err := carregarDossie(db, l.ID)
	if err != nil {
		return nil, err
	}
	hash, err := HashDossie(db, l.ID)
	if err != nil {
		return nil, err
	}
	r := &DossieResposta{LoteDossie: d, HashAtual: hash, Ciencias: []LoteCiencia{}, Pendentes: []string{}}
	r.DocumentoAlterado = d.HashDocumento != nil && *d.HashDocumento != hash
	if l.DataFinalizacao != nil {
		f := l.DataFinalizacao.Format(layoutData)
		r.DataFechamento = &f
	}
	if err := db.Where("lote_id = ?", l.ID).Order("ciente_em").Find(&r.Ciencias).Error; err != nil {
		return nil, err
	}
	tem := map[string]bool{}
	for i := range r.Ciencias {
		r.Ciencias[i].Vigente = r.Ciencias[i].HashDocumento == hash
		tem[r.Ciencias[i].Papel] = true
	}
	for _, p := range []string{CienciaTecnico, CienciaParceiro, CienciaVeterinario} {
		if !tem[p] {
			r.Pendentes = append(r.Pendentes, p)
		}
	}
	return r, nil
}

// CienciaInput e o corpo de POST /lotes/:id/fechamento/ciencias.
type CienciaInput struct {
	Papel string  `json:"papel" validate:"required,oneof=tecnico parceiro veterinario"`
	Nome  *string `json:"nome" validate:"omitempty,max=200"`
	CRMV  *string `json:"crmv" validate:"omitempty,max=30"`
}

// RegistrarCiencia grava (ou renova) a ciencia do papel com o hash atual.
// Tecnico: o tecnico vinculado da a propria ciencia. Parceiro: o dono (ou o
// editor por ele). Veterinario: quem participa do lote registra nome + CRMV.
func RegistrarCiencia(tx *gorm.DB, l *model.Lote, userID uuid.UUID, d authz.Decision, in CienciaInput, agora time.Time) (*LoteCiencia, error) {
	var nomeUsuario string
	if err := tx.Raw(`SELECT nome FROM usuarios WHERE id = ?`, userID).Row().Scan(&nomeUsuario); err != nil {
		return nil, err
	}
	c := LoteCiencia{LoteID: l.ID, Papel: in.Papel, CienteEm: agora, RegistradoPor: &userID}
	switch in.Papel {
	case CienciaTecnico:
		if !d.TecnicoAtivo {
			return nil, negocio(http.StatusForbidden, dto.CodeForbidden, "Só o técnico vinculado dá a ciência do técnico.")
		}
		c.UsuarioID, c.Nome = &userID, nomeUsuario
	case CienciaParceiro:
		if !PodeDarCiencia(d) {
			return nil, negocio(http.StatusForbidden, dto.CodeForbidden, "Só o parceiro (proprietário da granja) dá a ciência do parceiro.")
		}
		c.UsuarioID, c.Nome = &userID, nomeUsuario
	default:
		nome, crmv := limpar(in.Nome), limpar(in.CRMV)
		if nome == nil || crmv == nil {
			return nil, invalido("Informe o nome e o CRMV do médico veterinário.")
		}
		c.Nome, c.CRMV = *nome, crmv
		up := strings.ToUpper(*crmv)
		c.CRMV = &up
	}
	hash, err := HashDossie(tx, l.ID)
	if err != nil {
		return nil, err
	}
	c.HashDocumento = hash
	c.Vigente = true
	err = tx.Exec(`INSERT INTO lote_ciencias (lote_id, papel, usuario_id, nome, crmv, ciente_em, hash_documento, registrado_por)
	               VALUES (?, ?, ?, ?, ?, ?, ?, ?)
	               ON CONFLICT (lote_id, papel) DO UPDATE SET usuario_id = EXCLUDED.usuario_id, nome = EXCLUDED.nome,
	                 crmv = EXCLUDED.crmv, ciente_em = EXCLUDED.ciente_em, hash_documento = EXCLUDED.hash_documento,
	                 registrado_por = EXCLUDED.registrado_por`,
		c.LoteID, c.Papel, c.UsuarioID, c.Nome, c.CRMV, c.CienteEm, c.HashDocumento, c.RegistradoPor).Error
	return &c, err
}

// DossieInput e o corpo de PATCH /lotes/:id/fechamento/dossie.
type DossieInput struct {
	Estado             *string    `json:"estado" validate:"omitempty,oneof=rascunho pronto entregue"`
	ComprovanteMidiaID *uuid.UUID `json:"comprovante_midia_id"`
}

// AtualizarDossie muda o estado (rascunho -> pronto -> entregue; pronto pode
// voltar a rascunho) e anexa a foto do papel assinado.
func AtualizarDossie(tx *gorm.DB, l *model.Lote, userID uuid.UUID, in DossieInput, agora time.Time) (*LoteDossie, error) {
	d, err := carregarDossie(tx, l.ID)
	if err != nil {
		return nil, err
	}
	if in.Estado != nil && *in.Estado != d.Estado {
		switch {
		case d.Estado == DossieRascunho && *in.Estado == DossiePronto:
			hash, err := HashDossie(tx, l.ID)
			if err != nil {
				return nil, err
			}
			d.HashDocumento, d.ProntoEm, d.ProntoPor = &hash, &agora, &userID
		case d.Estado == DossiePronto && *in.Estado == DossieEntregue:
			d.EntregueEm, d.EntreguePor = &agora, &userID
		case d.Estado == DossiePronto && *in.Estado == DossieRascunho:
			d.HashDocumento, d.ProntoEm, d.ProntoPor = nil, nil, nil
		default:
			return nil, negocio(http.StatusConflict, "TRANSICAO_INVALIDA",
				"A ficha segue rascunho → pronta → entregue (pronta pode voltar a rascunho).")
		}
		d.Estado = *in.Estado
	}
	if in.ComprovanteMidiaID != nil {
		if err := service.ValidarMidias(context.Background(), tx, []uuid.UUID{*in.ComprovanteMidiaID},
			service.AlvoMidia{LoteID: &l.ID}, uuid.Nil, service.ContextoFechamento); err != nil {
			return nil, negocio(http.StatusUnprocessableEntity, "MIDIA_INVALIDA", "Foto inexistente, pendente ou de outro lote.")
		}
		d.ComprovanteMidiaID, d.ComprovanteEm = in.ComprovanteMidiaID, &agora
	}
	err = tx.Exec(`INSERT INTO lote_dossies (lote_id, estado, hash_documento, pronto_em, pronto_por, entregue_em, entregue_por,
	                 comprovante_midia_id, comprovante_em, updated_at)
	               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, now())
	               ON CONFLICT (lote_id) DO UPDATE SET estado = EXCLUDED.estado, hash_documento = EXCLUDED.hash_documento,
	                 pronto_em = EXCLUDED.pronto_em, pronto_por = EXCLUDED.pronto_por, entregue_em = EXCLUDED.entregue_em,
	                 entregue_por = EXCLUDED.entregue_por, comprovante_midia_id = EXCLUDED.comprovante_midia_id,
	                 comprovante_em = EXCLUDED.comprovante_em, updated_at = now()`,
		l.ID, d.Estado, d.HashDocumento, d.ProntoEm, d.ProntoPor, d.EntregueEm, d.EntreguePor, d.ComprovanteMidiaID, d.ComprovanteEm).Error
	return &d, err
}

// AvisoFichaPrimeiroRomaneio: no primeiro romaneio do lote, se a ficha ainda
// nao foi entregue, devolve o aviso "envie a ficha neste caminhao" (D132).
func AvisoFichaPrimeiroRomaneio(tx *gorm.DB, loteID, romaneioID uuid.UUID) (*string, error) {
	var outros int64
	if err := tx.Model(&Romaneio{}).Where("lote_id = ? AND id <> ?", loteID, romaneioID).Count(&outros).Error; err != nil {
		return nil, err
	}
	if outros > 0 {
		return nil, nil
	}
	estado, err := EstadoDossie(tx, loteID)
	if err != nil || estado == DossieEntregue {
		return nil, err
	}
	msg := "Primeiro caminhão do lote: envie a Ficha de Acompanhamento do Lote neste caminhão."
	return &msg, nil
}

// ── Handlers ────────────────────────────────────────────────────────────

// DossieHTTP: GET /lotes/:id/fechamento/dossie
func (a *API) DossieHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	r, err := MontarDossie(a.DB, l)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, r)
}

// AtualizarDossieHTTP: PATCH /lotes/:id/fechamento/dossie (acao Chat: tecnico, dono, editor)
func (a *API) AtualizarDossieHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in DossieInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	err := a.DB.Transaction(func(tx *gorm.DB) error {
		_, err := AtualizarDossie(tx, l, uid, in, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	a.DossieHTTP(c)
}

// RegistrarCienciaHTTP: POST /lotes/:id/fechamento/ciencias (acao Chat; o papel confere)
func (a *API) RegistrarCienciaHTTP(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	d, _ := authz.DecisionFrom(c)
	var in CienciaInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var ci *LoteCiencia
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		ci, err = RegistrarCiencia(tx, l, uid, d, in, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, ci)
}

// notificarFicha avisa a granja (dono, equipe e tecnicos) de que a ficha deve
// seguir no caminhao.
func (a *API) notificarFicha(ctx context.Context, loteID uuid.UUID, msg string) {
	if a.Notif == nil {
		return
	}
	var granjaID uuid.UUID
	if err := a.DB.Raw(`SELECT ga.granja_id FROM lotes l JOIN galpaos ga ON ga.id = l.galpao_id WHERE l.id = ?`, loteID).Row().Scan(&granjaID); err != nil {
		return
	}
	a.Notif.NotificarGranja(context.WithoutCancel(ctx), granjaID, "Envie a ficha do lote", msg, "/lotes/"+loteID.String())
}

// avisoRomaneioSync e ligado por RegistrarSyncAssistencia: o romaneio que
// chega pelo sync tambem gera o aviso da ficha.
var avisoRomaneioSync func(ctx context.Context, loteID uuid.UUID, msg string)
