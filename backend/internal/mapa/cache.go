// Package mapa implementa o backend do mapa de tempo (D50, P3-A): proxy com
// cache dos tiles do mapa base (OSM ou tileserver-gl) e das nuvens da NASA
// GIBS, manifest de camadas e frames, grade Open-Meteo (vento U/V, chuva,
// temperatura e umidade) e o alerta de aproximacao por granja.
//
// Nenhum dado e inventado: se o upstream falha, o proxy serve o ultimo tile
// guardado (marcado STALE) ou responde erro; a grade e marcada stale quando
// vem de cache antigo.
package mapa

import (
	"container/list"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// Entrada e um objeto guardado no cache (tile PNG/JPEG).
type Entrada struct {
	Corpo       []byte
	ContentType string
	Expira      time.Time
}

// Fresca indica se a entrada ainda esta dentro do TTL.
func (e Entrada) Fresca(now time.Time) bool { return now.Before(e.Expira) }

// Cache guarda tiles em memoria (LRU limitado por bytes) e, opcionalmente,
// em disco. Entradas vencidas continuam disponiveis para servir como STALE
// quando o upstream cai; o LRU as descarta primeiro por idade de uso.
type Cache struct {
	mu       sync.Mutex
	maxBytes int64
	bytes    int64
	ll       *list.List
	itens    map[string]*list.Element
	dir      string
}

type itemCache struct {
	chave string
	e     Entrada
}

// NovoCache cria o cache. maxBytes <= 0 usa 64 MB; dir vazio desliga o disco.
func NovoCache(maxBytes int64, dir string) (*Cache, error) {
	if maxBytes <= 0 {
		maxBytes = 64 << 20
	}
	if dir != "" {
		if err := os.MkdirAll(dir, 0o750); err != nil {
			return nil, err
		}
	}
	return &Cache{maxBytes: maxBytes, ll: list.New(), itens: map[string]*list.Element{}, dir: dir}, nil
}

// Get devolve a entrada (fresca ou vencida). ok=false se nao existe.
func (c *Cache) Get(chave string) (Entrada, bool) {
	c.mu.Lock()
	if el, ok := c.itens[chave]; ok {
		c.ll.MoveToFront(el)
		e := el.Value.(*itemCache).e
		c.mu.Unlock()
		return e, true
	}
	c.mu.Unlock()
	if c.dir == "" {
		return Entrada{}, false
	}
	e, err := c.lerDisco(chave)
	if err != nil {
		return Entrada{}, false
	}
	c.putMem(chave, e)
	return e, true
}

// Put guarda a entrada na memoria e no disco.
func (c *Cache) Put(chave string, e Entrada) {
	c.putMem(chave, e)
	if c.dir != "" {
		_ = c.gravarDisco(chave, e)
	}
}

// Bytes devolve o total em memoria (testes e metricas).
func (c *Cache) Bytes() int64 {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.bytes
}

func (c *Cache) putMem(chave string, e Entrada) {
	tam := int64(len(e.Corpo))
	if tam > c.maxBytes {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if el, ok := c.itens[chave]; ok {
		c.bytes -= int64(len(el.Value.(*itemCache).e.Corpo))
		el.Value.(*itemCache).e = e
		c.ll.MoveToFront(el)
	} else {
		c.itens[chave] = c.ll.PushFront(&itemCache{chave: chave, e: e})
	}
	c.bytes += tam
	for c.bytes > c.maxBytes {
		el := c.ll.Back()
		if el == nil {
			break
		}
		it := el.Value.(*itemCache)
		c.ll.Remove(el)
		delete(c.itens, it.chave)
		c.bytes -= int64(len(it.e.Corpo))
	}
}

// Formato no disco: 8 bytes de expiracao (unix nano, big endian), 1 byte com o
// tamanho do content-type, o content-type e o corpo.
func (c *Cache) caminho(chave string) string {
	h := sha256.Sum256([]byte(chave))
	s := hex.EncodeToString(h[:])
	return filepath.Join(c.dir, s[:2], s)
}

func (c *Cache) gravarDisco(chave string, e Entrada) error {
	p := c.caminho(chave)
	if err := os.MkdirAll(filepath.Dir(p), 0o750); err != nil {
		return err
	}
	ct := e.ContentType
	if len(ct) > 255 {
		ct = ct[:255]
	}
	buf := make([]byte, 9+len(ct)+len(e.Corpo))
	binary.BigEndian.PutUint64(buf, uint64(e.Expira.UnixNano()))
	buf[8] = byte(len(ct))
	copy(buf[9:], ct)
	copy(buf[9+len(ct):], e.Corpo)
	tmp := p + ".tmp"
	if err := os.WriteFile(tmp, buf, 0o640); err != nil {
		return err
	}
	return os.Rename(tmp, p)
}

func (c *Cache) lerDisco(chave string) (Entrada, error) {
	b, err := os.ReadFile(c.caminho(chave))
	if err != nil {
		return Entrada{}, err
	}
	if len(b) < 9 || len(b) < 9+int(b[8]) {
		return Entrada{}, errors.New("cache: arquivo corrompido")
	}
	n := int(b[8])
	return Entrada{
		Expira:      time.Unix(0, int64(binary.BigEndian.Uint64(b))),
		ContentType: string(b[9 : 9+n]),
		Corpo:       b[9+n:],
	}, nil
}
