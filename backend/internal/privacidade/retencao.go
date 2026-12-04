package privacidade

import (
	"context"
	"fmt"
	"log/slog"
	"time"

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Politica define a retencao em dias de cada tipo de dado (D62, D63).
// Zero ou negativo cai no padrao.
type Politica struct {
	IoTDias               int // leituras brutas de sensores
	MidiaChatDias         int // fotos e audios do chat
	AudioIADias           int // audios da IA de campo (P3-B)
	VisitantesDias        int // registro de visitantes
	IAInteracoesDias      int // perguntas e respostas do assistente
	WhatsAppHistoricoDias int // texto dos envios por WhatsApp
	SyncDias              int // log de operacoes e conflitos do sync (P2-B)
}

// PoliticaPadrao: D63 (IoT 180 d, midia do chat 5 anos, audio IA 1 ano),
// D62 (visitantes 2 anos) e LGPD-005/003 (IA 12 meses, historico WhatsApp 90 d).
func PoliticaPadrao() Politica {
	return Politica{
		IoTDias:               180,
		MidiaChatDias:         1825,
		AudioIADias:           365,
		VisitantesDias:        730,
		IAInteracoesDias:      365,
		WhatsAppHistoricoDias: 90,
		SyncDias:              90,
	}
}

// ComPadroes completa os campos zerados com o padrao.
func (p Politica) ComPadroes() Politica {
	d := PoliticaPadrao()
	pick := func(v, def int) int {
		if v > 0 {
			return v
		}
		return def
	}
	return Politica{
		IoTDias:               pick(p.IoTDias, d.IoTDias),
		MidiaChatDias:         pick(p.MidiaChatDias, d.MidiaChatDias),
		AudioIADias:           pick(p.AudioIADias, d.AudioIADias),
		VisitantesDias:        pick(p.VisitantesDias, d.VisitantesDias),
		IAInteracoesDias:      pick(p.IAInteracoesDias, d.IAInteracoesDias),
		WhatsAppHistoricoDias: pick(p.WhatsAppHistoricoDias, d.WhatsAppHistoricoDias),
		SyncDias:              pick(p.SyncDias, d.SyncDias),
	}
}

// Corte devolve o instante antes do qual o dado expirou.
func Corte(agora time.Time, dias int) time.Time {
	return agora.UTC().AddDate(0, 0, -dias)
}

// Resultado de um passo do expurgo.
type Resultado struct {
	Alvo     string `json:"alvo"`
	Afetados int64  `json:"afetados"`
	Corte    string `json:"corte"`
	Erro     string `json:"erro,omitempty"`
	Ignorado bool   `json:"ignorado,omitempty"`
}

// MidiaRemover apaga os objetos de midia no storage. TODO(P2-C): ligar ao
// storage S3 real; ate la, so as referencias no banco sao removidas.
type MidiaRemover interface {
	Remover(ctx context.Context, urls []string) error
}

type midiaNula struct{}

func (midiaNula) Remover(context.Context, []string) error { return nil }

// Expurgador e um passo extra de retencao, registrado por outros pacotes
// (por exemplo, o P3-B para os audios da IA de campo).
type Expurgador struct {
	Nome string
	// Dias escolhe o prazo na politica.
	Dias func(Politica) int
	// Expurgar apaga ou anonimiza o que for anterior ao corte e devolve quantos.
	Expurgar func(ctx context.Context, db *gorm.DB, corte time.Time) (int64, error)
}

// Retencao executa o expurgo conforme a politica.
type Retencao struct {
	db     *gorm.DB
	pol    Politica
	logger *slog.Logger
	midia  MidiaRemover
	extras []Expurgador
}

// NewRetencao cria o executor de retencao.
func NewRetencao(db *gorm.DB, pol Politica, logger *slog.Logger) *Retencao {
	return &Retencao{db: db, pol: pol.ComPadroes(), logger: logger, midia: midiaNula{}}
}

// Politica devolve a politica efetiva.
func (r *Retencao) Politica() Politica { return r.pol }

// ComMidia define quem apaga os arquivos de midia.
func (r *Retencao) ComMidia(m MidiaRemover) *Retencao { r.midia = m; return r }

// Registrar adiciona um passo de expurgo.
func (r *Retencao) Registrar(e Expurgador) { r.extras = append(r.extras, e) }

func (r *Retencao) tabelaExiste(ctx context.Context, nome string) bool {
	var ok bool
	err := r.db.WithContext(ctx).Raw(`SELECT to_regclass(?) IS NOT NULL`, "public."+nome).Scan(&ok).Error
	return err == nil && ok
}

// Executar roda todos os passos. Um passo com erro nao impede os demais.
func (r *Retencao) Executar(ctx context.Context, agora time.Time) []Resultado {
	var out []Resultado
	add := func(alvo string, dias int, tabela string, fn func(corte time.Time) (int64, error)) {
		corte := Corte(agora, dias)
		res := Resultado{Alvo: alvo, Corte: corte.Format(time.RFC3339)}
		if tabela != "" && !r.tabelaExiste(ctx, tabela) {
			res.Ignorado = true
			out = append(out, res)
			return
		}
		n, err := fn(corte)
		res.Afetados = n
		if err != nil {
			res.Erro = err.Error()
			r.logger.Error("falha no expurgo", slog.String("alvo", alvo), slog.Any("error", err))
		} else if n > 0 {
			r.logger.Info("expurgo concluido", slog.String("alvo", alvo), slog.Int64("afetados", n))
		}
		out = append(out, res)
	}
	db := r.db.WithContext(ctx)

	add("iot_readings", r.pol.IoTDias, "iot_readings", func(corte time.Time) (int64, error) {
		res := db.Exec(`DELETE FROM iot_readings WHERE timestamp < ?`, corte)
		return res.RowsAffected, res.Error
	})
	add("midia_chat", r.pol.MidiaChatDias, "mensagens", r.expurgarMidiaChat(ctx))
	add("visitantes", r.pol.VisitantesDias, "visitantes", func(corte time.Time) (int64, error) {
		res := db.Exec(`DELETE FROM visitantes WHERE data_entrada < ?`, corte)
		return res.RowsAffected, res.Error
	})
	add("ia_interacoes", r.pol.IAInteracoesDias, "ia_interacoes", func(corte time.Time) (int64, error) {
		res := db.Exec(`DELETE FROM ia_interacoes WHERE created_at < ?`, corte)
		return res.RowsAffected, res.Error
	})
	add("whatsapp_historico", r.pol.WhatsAppHistoricoDias, "whatsapp_send_histories", func(corte time.Time) (int64, error) {
		res := db.Exec(`UPDATE whatsapp_send_histories SET mensagem = '[expurgado]'
		                 WHERE created_at < ? AND mensagem <> '[expurgado]'`, corte)
		return res.RowsAffected, res.Error
	})
	add("refresh_tokens_vencidos", 30, "refresh_tokens", func(corte time.Time) (int64, error) {
		res := db.Exec(`DELETE FROM refresh_tokens WHERE expires_at < ?`, corte)
		return res.RowsAffected, res.Error
	})
	for _, e := range r.extras {
		e := e
		add(e.Nome, e.Dias(r.pol), "", func(corte time.Time) (int64, error) {
			return e.Expurgar(ctx, r.db, corte)
		})
	}
	return out
}

// expurgarMidiaChat pede ao storage que apague os arquivos anteriores ao corte
// e so entao remove as referencias no banco (lote de ate 5000 por execucao).
// Se o storage falhar, as referencias ficam e a proxima execucao tenta de novo.
func (r *Retencao) expurgarMidiaChat(ctx context.Context) func(time.Time) (int64, error) {
	return func(corte time.Time) (int64, error) {
		var linhas []struct {
			ID                uuid.UUID
			MidiaURL          *string
			MidiaThumbnailURL *string
		}
		err := r.db.WithContext(ctx).Raw(`SELECT id, midia_url, midia_thumbnail_url FROM mensagens
		        WHERE midia_url IS NOT NULL AND created_at < ? ORDER BY created_at LIMIT 5000`, corte).Scan(&linhas).Error
		if err != nil || len(linhas) == 0 {
			return 0, err
		}
		ids := make([]uuid.UUID, 0, len(linhas))
		var urls []string
		for _, l := range linhas {
			ids = append(ids, l.ID)
			if l.MidiaURL != nil {
				urls = append(urls, *l.MidiaURL)
			}
			if l.MidiaThumbnailURL != nil {
				urls = append(urls, *l.MidiaThumbnailURL)
			}
		}
		if err := r.midia.Remover(ctx, urls); err != nil {
			return 0, fmt.Errorf("remover midia do storage: %w", err)
		}
		res := r.db.WithContext(ctx).Exec(`UPDATE mensagens SET midia_url = NULL, midia_thumbnail_url = NULL WHERE id IN ?`, ids)
		return res.RowsAffected, res.Error
	}
}

// String resume um resultado para logs.
func (r Resultado) String() string {
	return fmt.Sprintf("%s: %d (corte %s)", r.Alvo, r.Afetados, r.Corte)
}
