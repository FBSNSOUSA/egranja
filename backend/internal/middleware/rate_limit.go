package middleware

import (
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/dto"
	"github.com/gin-gonic/gin"
	"golang.org/x/time/rate"
)

// visitor armazena o limiter e o ultimo acesso de um cliente.
type visitor struct {
	limiter  *rate.Limiter
	lastSeen time.Time
}

// RateLimiter limita requisicoes por IP (token bucket em memoria; D46: 1 replica).
//
// O IP vem de c.ClientIP(), que so considera X-Forwarded-For quando a conexao
// chega de um proxy listado em TRUSTED_PROXIES (SetTrustedProxies no router).
// Sem proxy confiavel, o cabecalho e ignorado (D15, SEC-006, GO-021).
type RateLimiter struct {
	visitors map[string]*visitor
	mu       sync.Mutex
	rate     rate.Limit
	burst    int
	ttl      time.Duration
	stop     chan struct{}
	once     sync.Once
}

// NewRateLimiter cria um RateLimiter (r: req/s; burst: rajada maxima).
func NewRateLimiter(r rate.Limit, burst int) *RateLimiter {
	rl := &RateLimiter{
		visitors: make(map[string]*visitor),
		rate:     r,
		burst:    burst,
		ttl:      10 * time.Minute,
		stop:     make(chan struct{}),
	}
	go rl.cleanupLoop()
	return rl
}

// PerMinute cria um limiter de n requisicoes por minuto, com rajada n.
func PerMinute(n int) *RateLimiter {
	if n <= 0 {
		n = 1
	}
	return NewRateLimiter(rate.Every(time.Minute/time.Duration(n)), n)
}

// Stop encerra a goroutine de limpeza (graceful shutdown, GO-010).
func (rl *RateLimiter) Stop() {
	rl.once.Do(func() { close(rl.stop) })
}

func (rl *RateLimiter) getVisitor(key string) *rate.Limiter {
	rl.mu.Lock()
	defer rl.mu.Unlock()
	v, ok := rl.visitors[key]
	if !ok {
		v = &visitor{limiter: rate.NewLimiter(rl.rate, rl.burst)}
		rl.visitors[key] = v
	}
	v.lastSeen = time.Now()
	return v.limiter
}

func (rl *RateLimiter) cleanupLoop() {
	t := time.NewTicker(time.Minute)
	defer t.Stop()
	for {
		select {
		case <-rl.stop:
			return
		case <-t.C:
			rl.mu.Lock()
			for k, v := range rl.visitors {
				if time.Since(v.lastSeen) > rl.ttl {
					delete(rl.visitors, k)
				}
			}
			rl.mu.Unlock()
		}
	}
}

// Middleware retorna o middleware Gin de rate limiting.
func (rl *RateLimiter) Middleware() gin.HandlerFunc {
	return func(c *gin.Context) {
		lim := rl.getVisitor(c.ClientIP())
		if !lim.Allow() {
			retry := time.Duration(float64(time.Second) / float64(rl.rate))
			if retry < time.Second {
				retry = time.Second
			}
			c.Header("Retry-After", strconv.Itoa(int(retry.Seconds())))
			dto.AbortError(c, http.StatusTooManyRequests, dto.CodeRateLimited,
				"Muitas requisicoes. Tente novamente em alguns instantes.")
			return
		}
		c.Next()
	}
}
