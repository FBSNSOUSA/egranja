package operacional

import (
	"context"
	"fmt"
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

// Assistencia tecnica (Onda C1): a visita do tecnico com a avaliacao dos
// itens da ficha (D126, D127), o card no chat (D128), a permissao propria
// (D129) e as orientacoes tecnicas com tarefa e ciencia (D130).

// Entidades da Onda C1 no protocolo de sync (docs/sync.md).
const (
	SyncVisitaTecnica = "visita_tecnica"
	SyncOrientacao    = "orientacao_tecnica"
)

// PublicadorChat leva ao vivo (WebSocket) e notifica uma mensagem do chat ja
// gravada. Implementado pelo handler do chat; nil = sem tempo real.
type PublicadorChat interface {
	PublicarMensagem(ctx context.Context, userID, loteID, mensagemID uuid.UUID)
}

// VisitaTecnica e a visita do tecnico ao lote (uma coluna da pagina 4).
type VisitaTecnica struct {
	ID              uuid.UUID         `gorm:"primaryKey" json:"id"`
	LoteID          uuid.UUID         `json:"lote_id"`
	TecnicoID       *uuid.UUID        `json:"tecnico_id,omitempty"`
	TecnicoNome     string            `gorm:"-" json:"tecnico_nome,omitempty"`
	Modelo          string            `json:"modelo"`
	RealizadaEm     time.Time         `json:"realizada_em"`
	IdadeDias       int               `json:"idade_dias"`
	Observacoes     *string           `json:"observacoes,omitempty"`
	RetiradaRacaoEm *time.Time        `json:"retirada_racao_em,omitempty"`
	VistoEm         *time.Time        `json:"visto_em,omitempty"`
	VistoPor        *uuid.UUID        `json:"visto_por,omitempty"`
	Avaliacoes      []VisitaAvaliacao `gorm:"-" json:"avaliacoes"`
	MidiaIDs        []uuid.UUID       `gorm:"-" json:"midia_ids"`
	CreatedAt       time.Time         `json:"created_at"`
	UpdatedAt       time.Time         `json:"updated_at"`
	DeletedAt       gorm.DeletedAt    `json:"-"`
	OpID            *uuid.UUID        `json:"-"`
}

// TableName da tabela.
func (VisitaTecnica) TableName() string { return "visitas_tecnicas" }

// VisitaAvaliacao e o resultado de um item do catalogo na visita.
type VisitaAvaliacao struct {
	ItemCodigo string      `json:"item_codigo"`
	Resultado  string      `json:"resultado"`
	Observacao *string     `json:"observacao,omitempty"`
	MidiaIDs   []uuid.UUID `json:"midia_ids"`
}

// AvaliacaoInput e um item avaliado no corpo da visita.
type AvaliacaoInput struct {
	ItemCodigo string      `json:"item_codigo" validate:"required,max=40"`
	Resultado  string      `json:"resultado" validate:"required,oneof=ok atencao nao_conforme na"`
	Observacao *string     `json:"observacao" validate:"omitempty,max=2000"`
	MidiaIDs   []uuid.UUID `json:"midia_ids" validate:"max=10"`
}

// VisitaInput e o corpo de POST /lotes/:id/visitas e o payload do sync.
type VisitaInput struct {
	ID              *uuid.UUID       `json:"id"`
	Modelo          string           `json:"modelo" validate:"max=40"`
	RealizadaEm     *time.Time       `json:"realizada_em" validate:"required"`
	Observacoes     *string          `json:"observacoes" validate:"omitempty,max=4000"`
	RetiradaRacaoEm *time.Time       `json:"retirada_racao_em"`
	Visto           bool             `json:"visto"`
	VistoEm         *time.Time       `json:"visto_em"`
	Avaliacoes      []AvaliacaoInput `json:"avaliacoes" validate:"max=60,dive"`
	MidiaIDs        []uuid.UUID      `json:"midia_ids" validate:"max=20"`
}

// fusoDoLote devolve o fuso da granja do lote.
func fusoDoLote(tx *gorm.DB, lote *model.Lote) (*time.Location, error) {
	var tz string
	if err := tx.Raw(`SELECT gr.timezone FROM galpaos ga JOIN granjas gr ON gr.id = ga.granja_id WHERE ga.id = ?`,
		lote.GalpaoID).Row().Scan(&tz); err != nil {
		return nil, err
	}
	return model.LocationOrDefault(tz), nil
}

// IdadeNaData e a idade do lote (dias) no dia local de t.
func IdadeNaData(alojamento, t time.Time, loc *time.Location) int {
	y, m, d := t.In(loc).Date()
	dia := time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
	return int(dia.Sub(diaUTC(alojamento)).Hours() / 24)
}

// resumoVisita conta os resultados ("17 OK, 1 atenção, 1 não conforme").
func resumoVisita(av []AvaliacaoInput) string {
	cont := map[string]int{}
	for _, a := range av {
		cont[a.Resultado]++
	}
	var partes []string
	if n := cont[ResultadoOK]; n > 0 {
		partes = append(partes, fmt.Sprintf("%d OK", n))
	}
	if n := cont[ResultadoAtencao]; n > 0 {
		partes = append(partes, fmt.Sprintf("%d atenção", n))
	}
	if n := cont[ResultadoNaoConforme]; n > 0 {
		partes = append(partes, fmt.Sprintf("%d não conforme", n))
	}
	if n := cont[ResultadoNA]; n > 0 {
		partes = append(partes, fmt.Sprintf("%d N.A.", n))
	}
	return strings.Join(partes, ", ")
}

// validarMidiasVisita confere que as fotos sao midias ativas do lote (fotos
// da visita ou do chat; D127).
func validarMidiasVisita(tx *gorm.DB, loteID uuid.UUID, ids []uuid.UUID) error {
	if len(ids) == 0 {
		return nil
	}
	uniq := map[uuid.UUID]bool{}
	for _, id := range ids {
		uniq[id] = true
	}
	var n int64
	if err := tx.Model(&model.Midia{}).Where("id IN ? AND lote_id = ? AND status = 'ativo' AND contexto IN ?",
		ids, loteID, []string{service.ContextoVisita, service.ContextoChat}).Count(&n).Error; err != nil {
		return err
	}
	if int(n) != len(uniq) {
		return negocio(http.StatusUnprocessableEntity, "MIDIA_INVALIDA", "Foto inexistente, pendente ou de outro lote.")
	}
	return nil
}

// GravarVisita valida e grava (ou edita) a visita com a avaliacao dos itens.
// Na criacao, grava tambem o card no chat e devolve o id da mensagem (para o
// chamador levar ao vivo depois do commit).
func GravarVisita(tx *gorm.DB, lote *model.Lote, userID uuid.UUID, in VisitaInput, id uuid.UUID, opID *uuid.UUID, exists bool, agora time.Time) (*VisitaTecnica, *uuid.UUID, error) {
	if !lote.IsAtivo() {
		return nil, nil, negocio(http.StatusConflict, "LOTE_FINALIZADO", "Lote finalizado: os registros são somente leitura.")
	}
	if in.RealizadaEm == nil {
		return nil, nil, invalido("Informe a data e a hora da visita.")
	}
	modelo, ok := ModeloVisitaDe(in.Modelo)
	if !ok {
		return nil, nil, invalido("Modelo de avaliação desconhecido: " + in.Modelo + ".")
	}
	loc, err := fusoDoLote(tx, lote)
	if err != nil {
		return nil, nil, err
	}
	realizada := in.RealizadaEm.UTC()
	idade := IdadeNaData(lote.DataAlojamento, realizada, loc)
	if idade < 0 {
		return nil, nil, invalido("A visita não pode ser anterior ao alojamento do lote.")
	}
	if realizada.After(agora.Add(24 * time.Hour)) {
		return nil, nil, invalido("A visita não pode estar no futuro.")
	}
	if in.RetiradaRacaoEm != nil && in.RetiradaRacaoEm.Before(diaUTC(lote.DataAlojamento)) {
		return nil, nil, invalido("A retirada de ração não pode ser anterior ao alojamento.")
	}
	vistos := map[string]bool{}
	var fotos []uuid.UUID
	for _, a := range in.Avaliacoes {
		if !modelo.Possui(a.ItemCodigo) {
			return nil, nil, invalido("Item fora do modelo de avaliação: " + a.ItemCodigo + ".")
		}
		if vistos[a.ItemCodigo] {
			return nil, nil, invalido("Item avaliado duas vezes: " + modelo.Rotulo(a.ItemCodigo) + ".")
		}
		vistos[a.ItemCodigo] = true
		fotos = append(fotos, a.MidiaIDs...)
	}
	fotos = append(fotos, in.MidiaIDs...)
	if err := validarMidiasVisita(tx, lote.ID, fotos); err != nil {
		return nil, nil, err
	}

	v := VisitaTecnica{ID: id, LoteID: lote.ID, Modelo: modelo.Codigo, RealizadaEm: realizada, IdadeDias: idade,
		Observacoes: limpar(in.Observacoes), RetiradaRacaoEm: in.RetiradaRacaoEm, OpID: opID}
	var atual VisitaTecnica
	if exists {
		if err := tx.First(&atual, "id = ?", id).Error; err != nil {
			return nil, nil, err
		}
		if atual.VistoEm != nil {
			return nil, nil, negocio(http.StatusConflict, "VISITA_COM_VISTO",
				"A visita já tem o visto do técnico e não pode ser alterada. Registre uma nova visita ou uma orientação.")
		}
		v.TecnicoID = atual.TecnicoID
	} else {
		uid := userID
		v.TecnicoID = &uid
	}
	if in.Visto {
		// Visto digital do tecnico (D126): a hora em que foi dado no aparelho,
		// limitada a agora (sem valor juridico de assinatura).
		visto := agora
		if in.VistoEm != nil && !in.VistoEm.After(agora.Add(5*time.Minute)) && !in.VistoEm.Before(realizada.Add(-24*time.Hour)) {
			visto = in.VistoEm.UTC()
		}
		uid := userID
		v.VistoEm, v.VistoPor = &visto, &uid
	}

	if exists {
		err = tx.Exec(`UPDATE visitas_tecnicas SET modelo = ?, realizada_em = ?, idade_dias = ?, observacoes = ?,
		               retirada_racao_em = ?, visto_em = ?, visto_por = ?, op_id = ? WHERE id = ?`,
			v.Modelo, v.RealizadaEm, v.IdadeDias, v.Observacoes, v.RetiradaRacaoEm, v.VistoEm, v.VistoPor, opID, id).Error
	} else {
		err = tx.Omit("TecnicoNome", "Avaliacoes", "MidiaIDs").Create(&v).Error
	}
	if err != nil {
		return nil, nil, err
	}
	// Avaliacoes e fotos: a visita manda a lista inteira (substitui).
	if err := tx.Exec(`DELETE FROM visita_avaliacoes WHERE visita_id = ?`, id).Error; err != nil {
		return nil, nil, err
	}
	if err := tx.Exec(`DELETE FROM visita_midias WHERE visita_id = ?`, id).Error; err != nil {
		return nil, nil, err
	}
	for _, a := range in.Avaliacoes {
		if err := tx.Exec(`INSERT INTO visita_avaliacoes (visita_id, item_codigo, resultado, observacao) VALUES (?, ?, ?, ?)`,
			id, a.ItemCodigo, a.Resultado, limpar(a.Observacao)).Error; err != nil {
			return nil, nil, err
		}
		for _, m := range a.MidiaIDs {
			if err := tx.Exec(`INSERT INTO visita_midias (visita_id, item_codigo, midia_id) VALUES (?, ?, ?) ON CONFLICT DO NOTHING`,
				id, a.ItemCodigo, m).Error; err != nil {
				return nil, nil, err
			}
		}
	}
	for _, m := range in.MidiaIDs {
		if err := tx.Exec(`INSERT INTO visita_midias (visita_id, midia_id) VALUES (?, ?) ON CONFLICT DO NOTHING`, id, m).Error; err != nil {
			return nil, nil, err
		}
	}
	for _, a := range in.Avaliacoes {
		ids := a.MidiaIDs
		if ids == nil {
			ids = []uuid.UUID{}
		}
		v.Avaliacoes = append(v.Avaliacoes, VisitaAvaliacao{ItemCodigo: a.ItemCodigo, Resultado: a.Resultado, Observacao: limpar(a.Observacao), MidiaIDs: ids})
	}
	v.MidiaIDs = in.MidiaIDs

	if exists {
		return &v, nil, nil
	}
	// Card no chat (D128): referencia a visita, com o resumo dos itens.
	texto := fmt.Sprintf("Visita técnica aos %d %s", idade, pluralDias(idade))
	if r := resumoVisita(in.Avaliacoes); r != "" {
		texto += ": " + r
	}
	if v.Observacoes != nil {
		texto += "\n" + *v.Observacoes
	}
	msg := model.Mensagem{ID: uuid.New(), LoteID: lote.ID, RemetenteID: userID, Tipo: "visita", Conteudo: &texto, VisitaID: &id}
	if err := tx.Omit("Lote", "Remetente").Create(&msg).Error; err != nil {
		return nil, nil, err
	}
	return &v, &msg.ID, nil
}

func pluralDias(n int) string {
	if n == 1 {
		return "dia"
	}
	return "dias"
}

// CarregarVisitas le as visitas do lote com avaliacoes, fotos e o nome do tecnico.
func CarregarVisitas(db *gorm.DB, loteID uuid.UUID) ([]VisitaTecnica, error) {
	visitas := []VisitaTecnica{}
	if err := db.Where("lote_id = ?", loteID).Order("realizada_em, created_at").Find(&visitas).Error; err != nil {
		return nil, err
	}
	if len(visitas) == 0 {
		return visitas, nil
	}
	ids := make([]uuid.UUID, len(visitas))
	idx := map[uuid.UUID]int{}
	for i := range visitas {
		ids[i] = visitas[i].ID
		idx[visitas[i].ID] = i
		visitas[i].Avaliacoes = []VisitaAvaliacao{}
		visitas[i].MidiaIDs = []uuid.UUID{}
	}
	var avs []struct {
		VisitaID   uuid.UUID
		ItemCodigo string
		Resultado  string
		Observacao *string
	}
	if err := db.Raw(`SELECT visita_id, item_codigo, resultado, observacao FROM visita_avaliacoes WHERE visita_id IN ? ORDER BY item_codigo`, ids).Scan(&avs).Error; err != nil {
		return nil, err
	}
	var mids []struct {
		VisitaID   uuid.UUID
		ItemCodigo *string
		MidiaID    uuid.UUID
	}
	if err := db.Raw(`SELECT visita_id, item_codigo, midia_id FROM visita_midias WHERE visita_id IN ? ORDER BY created_at`, ids).Scan(&mids).Error; err != nil {
		return nil, err
	}
	fotosItem := map[string][]uuid.UUID{}
	for _, m := range mids {
		if m.ItemCodigo == nil {
			i := idx[m.VisitaID]
			visitas[i].MidiaIDs = append(visitas[i].MidiaIDs, m.MidiaID)
			continue
		}
		k := m.VisitaID.String() + "/" + *m.ItemCodigo
		fotosItem[k] = append(fotosItem[k], m.MidiaID)
	}
	for _, a := range avs {
		i := idx[a.VisitaID]
		f := fotosItem[a.VisitaID.String()+"/"+a.ItemCodigo]
		if f == nil {
			f = []uuid.UUID{}
		}
		visitas[i].Avaliacoes = append(visitas[i].Avaliacoes, VisitaAvaliacao{ItemCodigo: a.ItemCodigo, Resultado: a.Resultado, Observacao: a.Observacao, MidiaIDs: f})
	}
	var nomes []struct {
		ID   uuid.UUID
		Nome string
	}
	if err := db.Raw(`SELECT DISTINCT u.id, u.nome FROM usuarios u JOIN visitas_tecnicas v ON v.tecnico_id = u.id WHERE v.id IN ?`, ids).Scan(&nomes).Error; err != nil {
		return nil, err
	}
	nome := map[uuid.UUID]string{}
	for _, n := range nomes {
		nome[n.ID] = n.Nome
	}
	for i := range visitas {
		if visitas[i].TecnicoID != nil {
			visitas[i].TecnicoNome = nome[*visitas[i].TecnicoID]
		}
	}
	return visitas, nil
}

// visitaRecordSQL e o registro da visita no sync: a linha com as avaliacoes,
// as fotos e o nome do tecnico (o aparelho monta a matriz sem rede).
const visitaRecordSQL = `to_jsonb(x) || jsonb_build_object(
  'avaliacoes', COALESCE((SELECT jsonb_agg(jsonb_build_object('item_codigo', va.item_codigo, 'resultado', va.resultado,
        'observacao', va.observacao,
        'midia_ids', COALESCE((SELECT jsonb_agg(vm.midia_id ORDER BY vm.created_at) FROM visita_midias vm
                               WHERE vm.visita_id = x.id AND vm.item_codigo = va.item_codigo), '[]'::jsonb))
        ORDER BY va.item_codigo) FROM visita_avaliacoes va WHERE va.visita_id = x.id), '[]'::jsonb),
  'midia_ids', COALESCE((SELECT jsonb_agg(vm.midia_id ORDER BY vm.created_at) FROM visita_midias vm
                         WHERE vm.visita_id = x.id AND vm.item_codigo IS NULL), '[]'::jsonb),
  'tecnico_nome', (SELECT u.nome FROM usuarios u WHERE u.id = x.tecnico_id))`

// ── Orientacoes tecnicas (D130) ─────────────────────────────────────────

// OrientacaoTecnica e uma orientacao por data, ligada (ou nao) a uma visita.
type OrientacaoTecnica struct {
	ID          uuid.UUID      `gorm:"primaryKey" json:"id"`
	LoteID      uuid.UUID      `json:"lote_id"`
	VisitaID    *uuid.UUID     `json:"visita_id,omitempty"`
	Data        time.Time      `gorm:"type:date" json:"data"`
	Texto       string         `json:"texto"`
	AutorID     *uuid.UUID     `json:"autor_id,omitempty"`
	TarefaID    *uuid.UUID     `json:"tarefa_id,omitempty"`
	PrazoTarefa *time.Time     `gorm:"type:date" json:"prazo_tarefa,omitempty"`
	CienteEm    *time.Time     `json:"ciente_em,omitempty"`
	CientePor   *uuid.UUID     `json:"ciente_por,omitempty"`
	CreatedAt   time.Time      `json:"created_at"`
	UpdatedAt   time.Time      `json:"updated_at"`
	DeletedAt   gorm.DeletedAt `json:"-"`
	OpID        *uuid.UUID     `json:"-"`
}

// TableName da tabela.
func (OrientacaoTecnica) TableName() string { return "orientacoes_tecnicas" }

// OrientacaoInput e o corpo de POST /lotes/:id/orientacoes e o payload do sync.
type OrientacaoInput struct {
	ID          *uuid.UUID `json:"id"`
	VisitaID    *uuid.UUID `json:"visita_id"`
	Data        string     `json:"data" validate:"required"`
	Texto       string     `json:"texto" validate:"required,max=4000"`
	GerarTarefa bool       `json:"gerar_tarefa"`
	PrazoTarefa *string    `json:"prazo_tarefa"`
	// Ciente: o produtor confirma que leu (so dono e editor).
	Ciente bool `json:"ciente"`
}

// PodeDarCiencia: o parceiro (dono) e quem escreve por ele na granja (editor).
func PodeDarCiencia(d authz.Decision) bool {
	return d.Owner || d.Colaborador == authz.PermEditor
}

// GravarOrientacao grava a orientacao. Quem registra visita (tecnico, dono)
// cria e edita; o produtor (dono, editor) so confirma a ciencia. "Gerar
// tarefa" cria uma tarefa do lote para o dono da granja, uma unica vez.
func GravarOrientacao(tx *gorm.DB, lote *model.Lote, userID uuid.UUID, d authz.Decision, in OrientacaoInput, id uuid.UUID, opID *uuid.UUID, exists bool, agora time.Time) (*OrientacaoTecnica, error) {
	var o OrientacaoTecnica
	if exists {
		if err := tx.First(&o, "id = ?", id).Error; err != nil {
			return nil, err
		}
	}
	ciencia := in.Ciente && PodeDarCiencia(d) && o.CienteEm == nil
	if !d.Can(authz.Visita) {
		// Produtor: so a ciencia de uma orientacao que ja existe.
		if !exists || !PodeDarCiencia(d) {
			return nil, negocio(http.StatusForbidden, dto.CodeForbidden, "Só o técnico registra orientações; o produtor confirma a ciência.")
		}
		if ciencia {
			if err := tx.Exec(`UPDATE orientacoes_tecnicas SET ciente_em = ?, ciente_por = ?, op_id = ? WHERE id = ?`,
				agora, userID, opID, id).Error; err != nil {
				return nil, err
			}
			o.CienteEm, o.CientePor = &agora, &userID
		}
		return &o, nil
	}
	if !lote.IsAtivo() {
		return nil, negocio(http.StatusConflict, "LOTE_FINALIZADO", "Lote finalizado: os registros são somente leitura.")
	}
	data, err := parseData("data", in.Data)
	if err != nil {
		return nil, err
	}
	if data.Before(diaUTC(lote.DataAlojamento)) || data.After(diaUTC(agora).AddDate(0, 0, 1)) {
		return nil, invalido("A data da orientação deve estar entre o alojamento e hoje.")
	}
	texto := strings.TrimSpace(in.Texto)
	if texto == "" {
		return nil, invalido("Escreva a orientação.")
	}
	if in.VisitaID != nil {
		var n int64
		if err := tx.Model(&VisitaTecnica{}).Where("id = ? AND lote_id = ?", *in.VisitaID, lote.ID).Count(&n).Error; err != nil {
			return nil, err
		}
		if n == 0 {
			return nil, invalido("A visita informada não é deste lote.")
		}
	}
	var prazo *time.Time
	if p := limpar(in.PrazoTarefa); p != nil {
		pd, err := parseData("prazo_tarefa", *p)
		if err != nil {
			return nil, err
		}
		prazo = &pd
	}
	o.ID, o.LoteID, o.VisitaID, o.Data, o.Texto, o.PrazoTarefa, o.OpID = id, lote.ID, in.VisitaID, data, texto, prazo, opID
	if !exists {
		uid := userID
		o.AutorID = &uid
	}
	if ciencia {
		o.CienteEm, o.CientePor = &agora, &userID
	}
	if in.GerarTarefa && o.TarefaID == nil {
		tid, err := gerarTarefaDaOrientacao(tx, lote, userID, texto, prazo)
		if err != nil {
			return nil, err
		}
		o.TarefaID = &tid
	}
	if exists {
		err = tx.Exec(`UPDATE orientacoes_tecnicas SET visita_id = ?, data = ?, texto = ?, prazo_tarefa = ?, tarefa_id = ?,
		               ciente_em = ?, ciente_por = ?, op_id = ? WHERE id = ?`,
			o.VisitaID, o.Data, o.Texto, o.PrazoTarefa, o.TarefaID, o.CienteEm, o.CientePor, opID, id).Error
	} else {
		err = tx.Create(&o).Error
	}
	return &o, err
}

// gerarTarefaDaOrientacao cria a tarefa do lote para o dono da granja, com
// prazo as 23:59 do dia informado (fuso da granja).
func gerarTarefaDaOrientacao(tx *gorm.DB, lote *model.Lote, autor uuid.UUID, texto string, prazo *time.Time) (uuid.UUID, error) {
	var ctx struct {
		GranjaID uuid.UUID
		DonoID   uuid.UUID
		Timezone string
	}
	if err := tx.Raw(`SELECT ga.granja_id, gr.usuario_id AS dono_id, gr.timezone FROM galpaos ga
	                  JOIN granjas gr ON gr.id = ga.granja_id WHERE ga.id = ?`, lote.GalpaoID).Scan(&ctx).Error; err != nil {
		return uuid.Nil, err
	}
	titulo := "Orientação técnica: " + texto
	if r := []rune(titulo); len(r) > 160 {
		titulo = string(r[:159]) + "…"
	}
	t := Tarefa{ID: uuid.New(), GranjaID: ctx.GranjaID, GalpaoID: &lote.GalpaoID, LoteID: &lote.ID, Titulo: titulo,
		Descricao: &texto, ResponsavelID: &ctx.DonoID, Status: TarefaPendente, CriadaPor: &autor}
	if prazo != nil {
		loc := model.LocationOrDefault(ctx.Timezone)
		p := time.Date(prazo.Year(), prazo.Month(), prazo.Day(), 23, 59, 0, 0, loc)
		t.Prazo = &p
	}
	return t.ID, tx.Create(&t).Error
}

// ── Handlers ────────────────────────────────────────────────────────────

// ModelosVisitaHTTP: GET /visitas/modelos (catalogo, D127)
func (a *API) ModelosVisitaHTTP(c *gin.Context) {
	dto.RespondSuccess(c, http.StatusOK, ModelosVisita())
}

// ListarVisitas: GET /lotes/:id/visitas
func (a *API) ListarVisitas(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	v, err := CarregarVisitas(a.DB, l.ID)
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, v)
}

// publicarCard leva o card da visita ao chat depois do commit.
func (a *API) publicarCard(ctx context.Context, userID, loteID uuid.UUID, msgID *uuid.UUID) {
	if a.Chat != nil && msgID != nil {
		a.Chat.PublicarMensagem(context.WithoutCancel(ctx), userID, loteID, *msgID)
	}
}

func (a *API) gravarVisitaHTTP(c *gin.Context, id uuid.UUID, exists bool) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var in VisitaInput
	if !bind(c, &in) {
		return
	}
	if !exists {
		id = idOuNovo(in.ID)
	}
	uid := usuario(c)
	var (
		v     *VisitaTecnica
		msgID *uuid.UUID
	)
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		v, msgID, err = GravarVisita(tx, l, uid, in, id, nil, exists, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	a.publicarCard(c.Request.Context(), uid, l.ID, msgID)
	status := http.StatusOK
	if !exists {
		status = http.StatusCreated
	}
	dto.RespondSuccess(c, status, v)
}

// CriarVisita: POST /lotes/:id/visitas (acao Visita, D129)
func (a *API) CriarVisita(c *gin.Context) { a.gravarVisitaHTTP(c, uuid.Nil, false) }

// AtualizarVisita: PATCH /visitas/:id (corpo completo, como o POST)
func (a *API) AtualizarVisita(c *gin.Context) {
	id, _ := uuid.Parse(c.Param("id"))
	a.gravarVisitaHTTP(c, id, true)
}

// ExcluirVisita: DELETE /visitas/:id (so sem visto)
func (a *API) ExcluirVisita(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	var visto *time.Time
	if err := a.DB.Raw(`SELECT visto_em FROM visitas_tecnicas WHERE id = ? AND lote_id = ?`, c.Param("id"), l.ID).Row().Scan(&visto); err == nil && visto != nil {
		a.responderErro(c, negocio(http.StatusConflict, "VISITA_COM_VISTO", "A visita já tem o visto do técnico e não pode ser excluída."))
		return
	}
	a.excluirDoLote(c, "visitas_tecnicas", "Visita")
}

// ListarOrientacoes: GET /lotes/:id/orientacoes
func (a *API) ListarOrientacoes(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	itens := []OrientacaoTecnica{}
	if err := a.DB.Where("lote_id = ?", l.ID).Order("data, created_at").Find(&itens).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, itens)
}

// CriarOrientacao: POST /lotes/:id/orientacoes (acao Visita)
func (a *API) CriarOrientacao(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	d, _ := authz.DecisionFrom(c)
	var in OrientacaoInput
	if !bind(c, &in) {
		return
	}
	uid := usuario(c)
	var o *OrientacaoTecnica
	err := a.DB.Transaction(func(tx *gorm.DB) (err error) {
		o, err = GravarOrientacao(tx, l, uid, d, in, idOuNovo(in.ID), nil, false, a.Now())
		return err
	})
	if err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusCreated, o)
}

// CienciaOrientacao: POST /orientacoes/:id/ciencia (dono e editor, D130)
func (a *API) CienciaOrientacao(c *gin.Context) {
	l, ok := authz.LoteFrom(c)
	if !ok {
		authz.Missing(c)
		return
	}
	d, _ := authz.DecisionFrom(c)
	if !PodeDarCiencia(d) {
		a.responderErro(c, negocio(http.StatusForbidden, dto.CodeForbidden, "Só o produtor confirma a ciência da orientação."))
		return
	}
	uid := usuario(c)
	agora := a.Now()
	res := a.DB.Exec(`UPDATE orientacoes_tecnicas SET ciente_em = COALESCE(ciente_em, ?), ciente_por = COALESCE(ciente_por, ?)
	                  WHERE id = ? AND lote_id = ? AND deleted_at IS NULL`, agora, uid, c.Param("id"), l.ID)
	if res.Error != nil {
		a.responderErro(c, res.Error)
		return
	}
	if res.RowsAffected == 0 {
		a.responderErro(c, negocio(http.StatusNotFound, dto.CodeNotFound, "Orientação não encontrada."))
		return
	}
	var o OrientacaoTecnica
	if err := a.DB.First(&o, "id = ?", c.Param("id")).Error; err != nil {
		a.responderErro(c, err)
		return
	}
	dto.RespondSuccess(c, http.StatusOK, o)
}

// ExcluirOrientacao: DELETE /orientacoes/:id (acao Visita)
func (a *API) ExcluirOrientacao(c *gin.Context) {
	a.excluirDoLote(c, "orientacoes_tecnicas", "Orientação")
}

// ── Sync ────────────────────────────────────────────────────────────────

// RegistrarSyncAssistencia registra a visita e a orientacao no sync. A visita
// pede a acao Visita no lote (o tecnico com acesso "leitura" grava, D129); a
// orientacao autoriza a leitura e confere o papel no Upsert (o produtor so
// confirma a ciencia, D130).
func (a *API) RegistrarSyncAssistencia(reg func(service.SyncEntity)) {
	avisoRomaneioSync = a.notificarFicha
	reg(service.SyncEntity{
		Name: SyncVisitaTecnica, Table: "visitas_tecnicas", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		RecordSQL: visitaRecordSQL, Deletable: true,
		Upsert: func(ac *service.ApplyCtx) error {
			var in VisitaInput
			if err := ac.Decode(&in); err != nil {
				return err
			}
			_, msgID, err := GravarVisita(ac.Tx, ac.Lote, ac.UserID, in, ac.ID, &ac.OpID, ac.Exists, time.Now())
			if err != nil {
				return paraRejeicao(ac, err)
			}
			if msgID != nil {
				uid, lote := ac.UserID, ac.ParentID
				ac.DepoisDoCommit(func(ctx context.Context) { a.publicarCard(ctx, uid, lote, msgID) })
			}
			return nil
		},
		AfterDelete: func(ac *service.ApplyCtx) error {
			var visto *time.Time
			if err := ac.Tx.Raw(`SELECT visto_em FROM visitas_tecnicas WHERE id = ?`, ac.ID).Row().Scan(&visto); err != nil {
				return err
			}
			if visto != nil {
				return ac.Reject("VISITA_COM_VISTO", "A visita já tem o visto do técnico e não pode ser excluída.")
			}
			return nil
		},
	}.ComAcaoLote(authz.Visita))
	reg(service.SyncEntity{
		Name: SyncOrientacao, Table: "orientacoes_tecnicas", Parent: service.SyncParentLote, ParentColumn: "lote_id",
		Deletable: true,
		Upsert: func(ac *service.ApplyCtx) error {
			var in OrientacaoInput
			if err := ac.Decode(&in); err != nil {
				return err
			}
			_, err := GravarOrientacao(ac.Tx, ac.Lote, ac.UserID, ac.Decision, in, ac.ID, &ac.OpID, ac.Exists, time.Now())
			return paraRejeicao(ac, err)
		},
		AfterDelete: func(ac *service.ApplyCtx) error {
			if !ac.Decision.Can(authz.Visita) {
				return ac.Reject("FORBIDDEN", "Voce nao tem permissao para alterar este registro.")
			}
			return nil
		},
	}.ComAcaoLote(authz.Read))
}
