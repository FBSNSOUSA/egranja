package storage

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// Teste de integracao com um S3 real (MinIO em container). Pulado sem
// STORAGE_TEST_ENDPOINT. Variaveis: STORAGE_TEST_ENDPOINT (host:porta),
// STORAGE_TEST_ACCESS_KEY, STORAGE_TEST_SECRET_KEY.
func newTestS3(t *testing.T) *S3 {
	t.Helper()
	ep := os.Getenv("STORAGE_TEST_ENDPOINT")
	if ep == "" {
		t.Skip("STORAGE_TEST_ENDPOINT nao definido: integracao com S3 pulada")
	}
	s, err := NewS3(Config{
		Endpoint:  ep,
		AccessKey: os.Getenv("STORAGE_TEST_ACCESS_KEY"),
		SecretKey: os.Getenv("STORAGE_TEST_SECRET_KEY"),
		Bucket:    "egr-test-" + strings.ReplaceAll(uuid.NewString()[:8], "-", ""),
	})
	require.NoError(t, err)
	ctx := context.Background()
	require.NoError(t, s.EnsureBucket(ctx))
	return s
}

func TestS3_PutHeadPresignDelete(t *testing.T) {
	s := newTestS3(t)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	require.NoError(t, s.Ready(ctx))

	key := "lotes/x/" + uuid.NewString() + ".png"
	data := append([]byte("\x89PNG\r\n\x1a\n"), bytes.Repeat([]byte{1}, 100)...)
	require.NoError(t, s.Put(ctx, key, bytes.NewReader(data), int64(len(data)), "image/png"))

	info, err := s.Head(ctx, key)
	require.NoError(t, err)
	require.Equal(t, int64(len(data)), info.Size)
	require.Equal(t, "image/png", info.ContentType)

	prefix, err := s.ReadPrefix(ctx, key, 8)
	require.NoError(t, err)
	require.Equal(t, data[:8], prefix)

	// URL pre-assinada GET funciona sem credencial; sem assinatura, nao (bucket privado).
	u, err := s.PresignGet(ctx, key, time.Minute)
	require.NoError(t, err)
	resp, err := http.Get(u)
	require.NoError(t, err)
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	require.Equal(t, http.StatusOK, resp.StatusCode)
	require.Equal(t, data, body)

	plain := strings.SplitN(u, "?", 2)[0]
	resp, err = http.Get(plain)
	require.NoError(t, err)
	resp.Body.Close()
	require.Equal(t, http.StatusForbidden, resp.StatusCode)

	// PUT direto pela URL pre-assinada (fluxo do app).
	key2 := "lotes/x/" + uuid.NewString() + ".jpg"
	pu, err := s.PresignPut(ctx, key2, time.Minute)
	require.NoError(t, err)
	req, _ := http.NewRequest(http.MethodPut, pu, bytes.NewReader([]byte("\xff\xd8\xff\xe0jpeg")))
	resp, err = http.DefaultClient.Do(req)
	require.NoError(t, err)
	resp.Body.Close()
	require.Equal(t, http.StatusOK, resp.StatusCode)
	_, err = s.Head(ctx, key2)
	require.NoError(t, err)

	require.NoError(t, s.Delete(ctx, key))
	_, err = s.Head(ctx, key)
	require.ErrorIs(t, err, ErrNotFound)
}

func TestNewS3_SemConfiguracao(t *testing.T) {
	_, err := NewS3(Config{})
	require.ErrorIs(t, err, ErrDisabled)
	_, err = NewS3(Config{Endpoint: "x:9000", AccessKey: "a", SecretKey: "b", Bucket: "c", PublicURL: "::"})
	require.Error(t, err)
}
