// Package periodic roda uma funcao em intervalo fixo, com parada limpa.
// Usado pelos jobs de retencao (LGPD) e de lembretes de vacina. TODO(P2-C):
// quando o scheduler real existir, estes jobs podem migrar para ele.
package periodic

import (
	"context"
	"log/slog"
	"sync"
	"time"
)

// Job e uma tarefa periodica em execucao.
type Job struct {
	cancel context.CancelFunc
	wg     sync.WaitGroup
}

// Start executa fn depois de firstDelay e, em seguida, a cada interval, ate
// Stop. Um panic em fn e registrado e nao derruba o processo.
func Start(nome string, firstDelay, interval time.Duration, logger *slog.Logger, fn func(ctx context.Context)) *Job {
	ctx, cancel := context.WithCancel(context.Background())
	j := &Job{cancel: cancel}
	j.wg.Add(1)
	go func() {
		defer j.wg.Done()
		timer := time.NewTimer(firstDelay)
		defer timer.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-timer.C:
				func() {
					defer func() {
						if r := recover(); r != nil {
							logger.Error("job periodico falhou", slog.String("job", nome), slog.Any("panic", r))
						}
					}()
					fn(ctx)
				}()
				timer.Reset(interval)
			}
		}
	}()
	return j
}

// Stop cancela o job e espera a execucao em andamento terminar.
func (j *Job) Stop() {
	if j == nil {
		return
	}
	j.cancel()
	j.wg.Wait()
}
