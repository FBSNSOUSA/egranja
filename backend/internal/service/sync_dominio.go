package service

import (
	"errors"
	"strings"
	"time"
)

// Regras de dominio do P2-A aplicadas tambem no /sync/push: lote ativo, data
// entre o alojamento e hoje no fuso da granja (DOM-016, D27) e baixas que nao
// passam das aves vivas. O REST e o sync usam o mesmo IndicadoresService.

// WithDominio liga as regras de dominio ao push. Sem ele (testes de protocolo)
// o push so valida o formato.
func (s *SyncService) WithDominio(d *IndicadoresService) *SyncService {
	s.dominio = d
	return s
}

// dominioParaRejeicao converte ErroDominio numa recusa permanente da operacao,
// com o mesmo codigo e os mesmos detalhes da rota REST.
func dominioParaRejeicao(err error) error {
	var ed *ErroDominio
	if errors.As(err, &ed) {
		return &opRejected{code: ed.Code, message: ed.Message, details: ed.Details}
	}
	return err
}

// ValidarRegistro aplica lote ativo e data valida ao lote pai da operacao.
func (a *ApplyCtx) ValidarRegistro(data time.Time) error {
	if a.dominio == nil || a.Lote == nil {
		return nil
	}
	return dominioParaRejeicao(a.dominio.ValidarRegistro(a.Lote, data))
}

// ValidarMortalidade acrescenta "baixas <= aves vivas". Trava a linha do lote
// para que dois aparelhos nao passem juntos da quantidade alojada.
func (a *ApplyCtx) ValidarMortalidade(data time.Time, quantidade int) error {
	if a.dominio == nil || a.Lote == nil {
		return nil
	}
	if err := a.Tx.Exec(`SELECT 1 FROM lotes WHERE id = ? FOR UPDATE`, a.Lote.ID).Error; err != nil {
		return err
	}
	ignorar := a.ID // na edicao, a quantidade antiga sai da soma
	return dominioParaRejeicao(a.dominio.ValidarMortalidadeEm(a.Tx, a.Lote, data, quantidade, ignorar))
}

// validarCausa confere a causa na lista unica (D25, tabela do P2-E).
func (a *ApplyCtx) validarCausa(causa string) error {
	var ok bool
	if err := a.Tx.Raw(`SELECT EXISTS (SELECT 1 FROM causas_mortalidade WHERE codigo = ?)`, strings.TrimSpace(causa)).Row().Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return &opRejected{code: CodeCausaInvalida, message: "Causa de mortalidade fora da lista. Consulte GET /causas-mortalidade.",
			details: map[string]interface{}{"causa": causa}}
	}
	return nil
}
