package privacidade

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/consentimento"
	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Erros do ciclo de vida da conta.
var (
	ErrSenhaIncorreta      = errors.New("senha incorreta")
	ErrUsuarioNaoExiste    = errors.New("usuario nao encontrado")
	ErrAdminNaoRemovivel   = errors.New("a conta de administrador nao pode ser excluida por este caminho")
	ErrVersaoDesatualizada = errors.New("versao do aviso de privacidade desatualizada")
)

// Status e a situacao de privacidade do usuario.
type Status struct {
	VersaoAtual    string               `json:"versao_atual"`
	VersaoAceita   string               `json:"versao_aceita,omitempty"`
	AceiteVigente  bool                 `json:"aceite_vigente"`
	AceitoEm       *time.Time           `json:"aceito_em,omitempty"`
	Consentimentos []consentimento.Item `json:"consentimentos"`
}

// Service implementa aceite, exportacao e exclusao de conta.
type Service struct {
	db            *gorm.DB
	consentimento *consentimento.Service
	logger        *slog.Logger
	now           func() time.Time
	midia         MidiaDoTitular
}

// NewService cria o servico.
func NewService(db *gorm.DB, cons *consentimento.Service, logger *slog.Logger) *Service {
	return &Service{db: db, consentimento: cons, logger: logger, now: time.Now}
}

// MidiaDoTitular apaga do storage as midias ligadas ao titular (P2-C).
type MidiaDoTitular interface {
	ExpurgarDoTitular(ctx context.Context, usuarioID uuid.UUID) (int64, error)
}

// ComMidia liga a exclusao de conta ao storage de midias (P2-C).
func (s *Service) ComMidia(m MidiaDoTitular) *Service { s.midia = m; return s }

// RegistrarAceite grava o aceite da versao vigente do aviso (D60). Versao
// diferente da vigente e recusada: o usuario precisa ter lido o texto atual.
func (s *Service) RegistrarAceite(ctx context.Context, usuarioID uuid.UUID, versao string) error {
	if versao != VersaoAviso {
		return ErrVersaoDesatualizada
	}
	res := s.db.WithContext(ctx).Exec(
		`UPDATE usuarios SET termos_versao = ?, termos_aceitos_em = ? WHERE id = ? AND anonimizado_em IS NULL`,
		versao, s.now().UTC(), usuarioID)
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		return ErrUsuarioNaoExiste
	}
	return nil
}

// Status devolve a versao aceita e os consentimentos do usuario.
func (s *Service) Status(ctx context.Context, usuarioID uuid.UUID) (*Status, error) {
	var u struct {
		TermosVersao    *string
		TermosAceitosEm *time.Time
	}
	res := s.db.WithContext(ctx).Raw(
		`SELECT termos_versao, termos_aceitos_em FROM usuarios WHERE id = ? AND anonimizado_em IS NULL`, usuarioID).Scan(&u)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, ErrUsuarioNaoExiste
	}
	itens, err := s.consentimento.Listar(ctx, usuarioID)
	if err != nil {
		return nil, err
	}
	st := &Status{VersaoAtual: VersaoAviso, AceitoEm: u.TermosAceitosEm, Consentimentos: itens}
	if u.TermosVersao != nil {
		st.VersaoAceita = *u.TermosVersao
		st.AceiteVigente = *u.TermosVersao == VersaoAviso
	}
	return st, nil
}

// consultasExport lista, por chave, a consulta que devolve os dados do titular.
// :u e o id do usuario. As colunas de segredo (senha, tokens) nunca entram.
var consultasExport = []struct{ chave, sql string }{
	{"consentimentos", `SELECT tipo, concedido, texto_versao, atualizado_em FROM consentimentos WHERE usuario_id = @u`},
	{"consentimento_eventos", `SELECT tipo, concedido, texto_versao, created_at FROM consentimento_eventos WHERE usuario_id = @u ORDER BY created_at`},
	{"solicitacoes_lgpd", `SELECT tipo, created_at FROM lgpd_solicitacoes WHERE usuario_id = @u ORDER BY created_at`},
	{"granjas", `SELECT * FROM granjas WHERE usuario_id = @u ORDER BY created_at`},
	{"colaboracoes", `SELECT granja_id, permissao, created_at FROM granja_colaboradores WHERE usuario_id = @u`},
	{"galpoes", `SELECT * FROM galpaos WHERE usuario_id = @u ORDER BY created_at`},
	{"lotes", `SELECT * FROM lotes WHERE usuario_id = @u ORDER BY data_alojamento`},
	{"pesagens", `SELECT * FROM pesagens WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"pesagem_itens", `SELECT * FROM pesagem_items WHERE pesagem_id IN (SELECT p.id FROM pesagens p JOIN lotes l ON l.id = p.lote_id WHERE l.usuario_id = @u)`},
	{"mortalidades", `SELECT * FROM mortalidades WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"recebimentos_racao", `SELECT * FROM feed_receipts WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data_recebimento`},
	{"consumos_racao", `SELECT * FROM feed_consumptions WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"consumos_agua", `SELECT * FROM water_consumptions WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"ambiencia", `SELECT * FROM registros_ambientais WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"checklists", `SELECT * FROM checklists WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"vacinacoes", `SELECT * FROM vacinacoes WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"medicamentos", `SELECT * FROM medicamentos WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data_inicio`},
	{"vacinas_programadas", `SELECT * FROM vacinas_programadas WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data_prevista`},
	{"gtas", `SELECT * FROM gtas WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data_emissao`},
	{"lote_origens", `SELECT * FROM lote_origens WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY created_at`},
	{"lote_recebimentos", `SELECT * FROM lote_recebimentos WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY created_at`},
	{"biosseguranca", `SELECT * FROM biosseguranca_checklists WHERE granja_id IN (SELECT id FROM granjas WHERE usuario_id = @u) ORDER BY data`},
	{"visitantes", `SELECT * FROM visitantes WHERE granja_id IN (SELECT id FROM granjas WHERE usuario_id = @u) ORDER BY data_entrada`},
	{"custos", `SELECT * FROM custos_lote WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY data`},
	{"remuneracoes", `SELECT * FROM remuneracoes WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u)`},
	{"destinatarios_whatsapp", `SELECT * FROM whatsapp_recipients WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u)`},
	{"mensagens_enviadas", `SELECT id, lote_id, tipo, conteudo, midia_url, created_at FROM mensagens WHERE remetente_id = @u ORDER BY created_at`},
	{"interacoes_ia", `SELECT id, lote_id, tipo, prompt_resumo, resposta, modelo, created_at FROM ia_interacoes WHERE usuario_id = @u ORDER BY created_at`},
	{"trilha_auditoria", `SELECT id, lote_id, seq, evento, dados, hash_atual, hash_anterior, created_at FROM rastreabilidade_chain WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u) ORDER BY lote_id, seq`},
}

// Exportar devolve os dados do titular em JSON (art. 18, II e V; D61).
func (s *Service) Exportar(ctx context.Context, usuarioID uuid.UUID) (map[string]interface{}, error) {
	db := s.db.WithContext(ctx)
	out := map[string]interface{}{}

	perfil, err := jsonLinhas(db, `SELECT id, login, nome, email, telefone, foto_url, tipo, ativo, termos_versao, termos_aceitos_em, created_at FROM usuarios WHERE id = @u AND anonimizado_em IS NULL`, usuarioID)
	if err != nil {
		return nil, err
	}
	var linhas []json.RawMessage
	if err := json.Unmarshal(perfil, &linhas); err != nil || len(linhas) == 0 {
		return nil, ErrUsuarioNaoExiste
	}
	out["perfil"] = linhas[0]
	for _, c := range consultasExport {
		raw, err := jsonLinhas(db, c.sql, usuarioID)
		if err != nil {
			return nil, fmt.Errorf("exportar %s: %w", c.chave, err)
		}
		out[c.chave] = raw
	}
	out["exportado_em"] = s.now().UTC()
	out["formato"] = "egranja-export-v1"
	if err := db.Exec(`INSERT INTO lgpd_solicitacoes (usuario_id, tipo) VALUES (?, 'exportacao')`, usuarioID).Error; err != nil {
		s.logger.Warn("falha ao registrar a exportacao", slog.Any("error", err))
	}
	return out, nil
}

func jsonLinhas(db *gorm.DB, query string, usuarioID uuid.UUID) (json.RawMessage, error) {
	var raw string
	err := db.Raw(`SELECT COALESCE(jsonb_agg(to_jsonb(t)), '[]'::jsonb)::text FROM (`+query+`) t`,
		map[string]interface{}{"u": usuarioID}).Scan(&raw).Error
	return json.RawMessage(raw), err
}

// Excluir anonimiza a conta (D61), depois de reautenticar com a senha.
//
// Dados pessoais do titular e de terceiros ligados a ele (visitantes,
// destinatarios de WhatsApp, chat, perguntas a IA, nomes de responsaveis)
// sao removidos ou anonimizados. Os dados zootecnicos dos lotes (pesagens,
// mortalidade, racao, agua, ambiencia) e a trilha de auditoria permanecem,
// sem vinculo com pessoa identificavel. Tudo na mesma transacao.
func (s *Service) Excluir(ctx context.Context, usuarioID uuid.UUID, senha string) error {
	var u model.Usuario
	if err := s.db.WithContext(ctx).Where("id = ? AND anonimizado_em IS NULL", usuarioID).First(&u).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return ErrUsuarioNaoExiste
		}
		return err
	}
	if u.Tipo == model.TipoAdmin {
		return ErrAdminNaoRemovivel
	}
	if !u.CheckPassword(senha) {
		return ErrSenhaIncorreta
	}

	agora := s.now().UTC()
	passos := []string{
		// Terceiros
		`UPDATE visitantes SET nome = 'Visitante anonimizado', documento = NULL, origem = NULL, motivo = NULL,
		        placa_veiculo = NULL, observacao = NULL
		  WHERE granja_id IN (SELECT id FROM granjas WHERE usuario_id = @u)`,
		`DELETE FROM whatsapp_recipients WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u)`,
		// Conversas e IA
		`DELETE FROM mensagens WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u)`,
		`UPDATE mensagens SET conteudo = NULL, midia_url = NULL, midia_thumbnail_url = NULL WHERE remetente_id = @u`,
		`DELETE FROM ia_interacoes WHERE usuario_id = @u`,
		// Nomes de responsaveis em registros do lote
		`UPDATE vacinacoes SET responsavel = NULL WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u)`,
		`UPDATE medicamentos SET responsavel = NULL WHERE lote_id IN (SELECT id FROM lotes WHERE usuario_id = @u)`,
		// Propriedade
		`UPDATE granjas SET nome = 'Granja anonimizada', endereco = NULL, cidade = NULL, latitude = NULL, longitude = NULL
		  WHERE usuario_id = @u`,
		`UPDATE galpaos SET latitude = NULL, longitude = NULL WHERE usuario_id = @u`,
		// Acessos
		`DELETE FROM granja_colaboradores WHERE usuario_id = @u OR granja_id IN (SELECT id FROM granjas WHERE usuario_id = @u)`,
		`DELETE FROM tecnico_produtores WHERE tecnico_id = @u OR produtor_id = @u`,
		`DELETE FROM refresh_tokens WHERE usuario_id = @u`,
		`DELETE FROM consentimentos WHERE usuario_id = @u`,
	}
	// P2-C: os arquivos saem do storage antes das linhas (se falhar, nada muda
	// e o titular pode tentar de novo).
	if s.midia != nil {
		if _, err := s.midia.ExpurgarDoTitular(ctx, usuarioID); err != nil {
			return fmt.Errorf("remover midias do storage: %w", err)
		}
	}
	return s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		for _, q := range passos {
			if err := tx.Exec(q, map[string]interface{}{"u": usuarioID}).Error; err != nil {
				return fmt.Errorf("anonimizar: %w", err)
			}
		}
		err := tx.Exec(`UPDATE usuarios
		    SET login = 'removido-' || id::text, nome = 'Usuário removido', email = NULL, telefone = NULL,
		        foto_url = NULL, password_digest = 'ANONIMIZADO', ativo = false,
		        reset_token_hash = NULL, reset_token_exp = NULL, anonimizado_em = ?
		  WHERE id = ?`, agora, usuarioID).Error
		if err != nil {
			return err
		}
		return tx.Exec(`INSERT INTO lgpd_solicitacoes (usuario_id, tipo) VALUES (?, 'exclusao')`, usuarioID).Error
	})
}
