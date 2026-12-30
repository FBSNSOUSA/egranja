package service

import (
	"errors"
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

// ValidarRetirada aplica a retirada de aves (D113) as regras do registro e
// "retiradas nao passam das aves vivas", com a linha do lote travada.
func (a *ApplyCtx) ValidarRetirada(data time.Time, quantidade int) error {
	if a.dominio == nil || a.Lote == nil {
		return nil
	}
	if err := a.Tx.Exec(`SELECT 1 FROM lotes WHERE id = ? FOR UPDATE`, a.Lote.ID).Error; err != nil {
		return err
	}
	return dominioParaRejeicao(a.dominio.ValidarRetiradaEm(a.Tx, a.Lote, data, quantidade, a.ID))
}
