package storage

import (
	"bytes"
	"context"
	"io"
	"sync"
	"time"
)

// Memory e um ObjectStorage em memoria para testes de unidade e de rotas.
// As URLs pre-assinadas sao falsas (memory://...), nunca acessiveis.
type Memory struct {
	mu      sync.Mutex
	objects map[string]memObj
}

type memObj struct {
	data        []byte
	contentType string
}

// NewMemory cria o storage em memoria.
func NewMemory() *Memory { return &Memory{objects: map[string]memObj{}} }

// Put grava o objeto.
func (m *Memory) Put(_ context.Context, key string, r io.Reader, _ int64, contentType string) error {
	b, err := io.ReadAll(r)
	if err != nil {
		return err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.objects[key] = memObj{data: b, contentType: contentType}
	return nil
}

// Head devolve os metadados.
func (m *Memory) Head(_ context.Context, key string) (ObjectInfo, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	o, ok := m.objects[key]
	if !ok {
		return ObjectInfo{}, ErrNotFound
	}
	return ObjectInfo{Key: key, Size: int64(len(o.data)), ContentType: o.contentType}, nil
}

// ReadPrefix le os primeiros n bytes.
func (m *Memory) ReadPrefix(_ context.Context, key string, n int64) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	o, ok := m.objects[key]
	if !ok {
		return nil, ErrNotFound
	}
	if int64(len(o.data)) < n {
		n = int64(len(o.data))
	}
	return bytes.Clone(o.data[:n]), nil
}

// Delete remove o objeto.
func (m *Memory) Delete(_ context.Context, key string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	delete(m.objects, key)
	return nil
}

// PresignGet devolve uma URL falsa.
func (m *Memory) PresignGet(_ context.Context, key string, _ time.Duration) (string, error) {
	return "memory://get/" + key, nil
}

// PresignPut devolve uma URL falsa.
func (m *Memory) PresignPut(_ context.Context, key string, _ time.Duration) (string, error) {
	return "memory://put/" + key, nil
}

// Ready sempre responde pronto.
func (m *Memory) Ready(context.Context) error { return nil }

// Has informa se a chave existe (para os testes).
func (m *Memory) Has(key string) bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	_, ok := m.objects[key]
	return ok
}

// PutRaw grava sem passar pelo servico (simula PUT direto do app).
func (m *Memory) PutRaw(key string, data []byte) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.objects[key] = memObj{data: data}
}
