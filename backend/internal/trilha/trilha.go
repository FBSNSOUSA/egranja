// Package trilha implementa a trilha de auditoria do lote (D17, SEC-019, GO-006).
//
// Cada evento relevante (alojamento, mortalidade, vacinacao, medicamento, GTA,
// finalizacao) vira um elo com o SHA-256 do elo anterior. O que isto garante:
// integridade interna. Alterar, remover ou reordenar um elo e detectado pela
// verificacao, que recalcula todos os hashes. O que NAO garante: nao ha ancora
// externa (assinatura de terceiro, carimbo de tempo RFC 3161), entao quem
// controla o banco por inteiro pode reescrever a cadeia inteira de forma
// consistente. O certificado diz isso com todas as letras.
//
// A insercao e serializada por lote com pg_advisory_xact_lock, na mesma
// transacao do evento de negocio quando o chamador usa RegistrarEventoTx.
package trilha

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"reflect"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Codigos dos problemas encontrados na verificacao.
const (
	ProblemaSequencia    = "SEQUENCIA_DESCONTINUA"
	ProblemaEncadeamento = "ENCADEAMENTO_QUEBRADO"
	ProblemaHash         = "HASH_DIVERGENTE"
	ProblemaDados        = "DADOS_ALTERADOS"
	ProblemaOutroLote    = "ELO_DE_OUTRO_LOTE"
	ProblemaPrimeiroAnt  = "PRIMEIRO_ELO_COM_ANTERIOR"
)

// Problema descreve uma falha de integridade em um elo.
type Problema struct {
	Seq      int64  `json:"seq"`
	Evento   string `json:"evento"`
	Codigo   string `json:"codigo"`
	Mensagem string `json:"mensagem"`
}

// Resultado e o resultado de uma verificacao.
type Resultado struct {
	Integra      bool       `json:"integra"`
	TotalElos    int        `json:"total_elos"`
	HashRaiz     string     `json:"hash_raiz,omitempty"`
	HashFinal    string     `json:"hash_final,omitempty"`
	Problemas    []Problema `json:"problemas"`
	VerificadoEm time.Time  `json:"verificado_em"`
}

// Service grava e verifica a trilha.
type Service struct {
	db     *gorm.DB
	logger *slog.Logger
	now    func() time.Time
}

// New cria o servico.
func New(db *gorm.DB, logger *slog.Logger) *Service {
	return &Service{db: db, logger: logger, now: time.Now}
}

// Canonicalizar devolve os bytes canonicos do payload: JSON com chaves
// ordenadas em todos os niveis e numeros preservados como estao.
func Canonicalizar(dados interface{}) (string, error) {
	raw, err := json.Marshal(dados)
	if err != nil {
		return "", fmt.Errorf("serializar dados: %w", err)
	}
	return canonicalizarBytes(raw)
}

func canonicalizarBytes(raw []byte) (string, error) {
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	var v interface{}
	if err := dec.Decode(&v); err != nil {
		return "", fmt.Errorf("json invalido: %w", err)
	}
	out, err := json.Marshal(v) // map[string]interface{} sai com chaves ordenadas
	if err != nil {
		return "", err
	}
	return string(out), nil
}

// RegistrarEvento grava o evento numa transacao propria.
func (s *Service) RegistrarEvento(loteID uuid.UUID, evento string, dados interface{}) error {
	return s.db.Transaction(func(tx *gorm.DB) error {
		return s.RegistrarEventoTx(tx, loteID, evento, dados)
	})
}

// RegistrarEventoTx grava o evento dentro da transacao do chamador. O lock
// consultivo por lote vale ate o fim dessa transacao: duas gravacoes
// concorrentes nunca leem o mesmo "ultimo elo".
func (s *Service) RegistrarEventoTx(tx *gorm.DB, loteID uuid.UUID, evento string, dados interface{}) error {
	canon, err := Canonicalizar(dados)
	if err != nil {
		return err
	}
	if err := tx.Exec(`SELECT pg_advisory_xact_lock(hashtextextended(?, 0))`, "trilha:"+loteID.String()).Error; err != nil {
		return fmt.Errorf("lock da trilha: %w", err)
	}
	var ultimo struct {
		Seq       int64
		HashAtual string
	}
	res := tx.Raw(`SELECT seq, hash_atual FROM rastreabilidade_chain WHERE lote_id = ? ORDER BY seq DESC LIMIT 1`, loteID).Scan(&ultimo)
	if res.Error != nil {
		return fmt.Errorf("ler ultimo elo: %w", res.Error)
	}
	elo := &model.RastreabilidadeChain{
		LoteID:         loteID,
		Seq:            ultimo.Seq + 1,
		Evento:         evento,
		Dados:          json.RawMessage(canon),
		DadosCanonicos: canon,
		CreatedAt:      s.now().UTC().Truncate(time.Microsecond),
	}
	if res.RowsAffected > 0 {
		h := ultimo.HashAtual
		elo.HashAnterior = &h
	}
	elo.HashAtual = elo.CalculaHash()
	if err := tx.Create(elo).Error; err != nil {
		return fmt.Errorf("gravar elo: %w", err)
	}
	return nil
}

// Cadeia devolve os elos do lote em ordem de seq.
func (s *Service) Cadeia(ctx context.Context, loteID uuid.UUID) ([]model.RastreabilidadeChain, error) {
	var chains []model.RastreabilidadeChain
	err := s.db.WithContext(ctx).Where("lote_id = ?", loteID).Order("seq ASC").Find(&chains).Error
	return chains, err
}

// Verificar le a cadeia e recalcula tudo.
func (s *Service) Verificar(ctx context.Context, loteID uuid.UUID) (*Resultado, []model.RastreabilidadeChain, error) {
	chains, err := s.Cadeia(ctx, loteID)
	if err != nil {
		return nil, nil, err
	}
	r := Verificar(loteID, chains)
	r.VerificadoEm = s.now().UTC()
	return &r, chains, nil
}

// Verificar confere uma cadeia ja lida: sequencia 1..N sem buracos, hash
// anterior igual ao hash do elo anterior, SHA-256 recalculado a partir dos
// bytes canonicos e copia jsonb igual aos bytes canonicos.
func Verificar(loteID uuid.UUID, chains []model.RastreabilidadeChain) Resultado {
	r := Resultado{Integra: true, TotalElos: len(chains), Problemas: []Problema{}}
	falha := func(c model.RastreabilidadeChain, codigo, msg string) {
		r.Integra = false
		r.Problemas = append(r.Problemas, Problema{Seq: c.Seq, Evento: c.Evento, Codigo: codigo, Mensagem: msg})
	}
	for i, c := range chains {
		if c.LoteID != loteID {
			falha(c, ProblemaOutroLote, "O elo pertence a outro lote.")
		}
		if want := int64(i + 1); c.Seq != want {
			falha(c, ProblemaSequencia, fmt.Sprintf("Sequencia esperada %d, encontrada %d: algum elo foi removido ou duplicado.", want, c.Seq))
		}
		switch {
		case i == 0 && c.HashAnterior != nil && *c.HashAnterior != "":
			falha(c, ProblemaPrimeiroAnt, "O primeiro elo nao deveria ter hash anterior.")
		case i > 0:
			if c.HashAnterior == nil || *c.HashAnterior != chains[i-1].HashAtual {
				falha(c, ProblemaEncadeamento, fmt.Sprintf("O hash anterior nao corresponde ao do elo %d.", chains[i-1].Seq))
			}
		}
		if c.CalculaHash() != c.HashAtual {
			falha(c, ProblemaHash, "O SHA-256 recalculado difere do gravado: o elo foi alterado.")
		}
		if !jsonIgual(c.Dados, c.DadosCanonicos) {
			falha(c, ProblemaDados, "Os dados consultaveis diferem dos dados que geraram o hash.")
		}
	}
	if n := len(chains); n > 0 {
		r.HashRaiz = chains[0].HashAtual
		r.HashFinal = chains[n-1].HashAtual
	}
	return r
}

func jsonIgual(a json.RawMessage, canonico string) bool {
	ca, err := canonicalizarBytes(a)
	if err != nil {
		return false
	}
	cb, err := canonicalizarBytes([]byte(canonico))
	if err != nil {
		return false
	}
	return reflect.DeepEqual(ca, cb)
}

// ErrSemEventos e devolvido quando se pede um certificado de lote sem trilha.
var ErrSemEventos = errors.New("nenhum evento registrado na trilha do lote")
