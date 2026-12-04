// Package storage abstrai o armazenamento de objetos pela API S3 generica
// (D41, INT-001, IA-001). A implementacao usa minio-go (Apache-2.0), que fala
// com qualquer servidor S3: MinIO no dev, SeaweedFS, Garage ou AWS S3.
//
// O bucket e privado. O backend grava pela chave do objeto e entrega a midia
// so por URL pre-assinada de curta duracao, gerada depois da autorizacao.
package storage

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/url"
	"strings"
	"time"

	"github.com/minio/minio-go/v7"
	"github.com/minio/minio-go/v7/pkg/credentials"
)

// ErrNotFound indica objeto inexistente.
var ErrNotFound = errors.New("objeto nao encontrado")

// ErrDisabled indica storage nao configurado.
var ErrDisabled = errors.New("storage nao configurado")

// ObjectInfo descreve um objeto gravado.
type ObjectInfo struct {
	Key         string
	Size        int64
	ContentType string
}

// ObjectStorage e a interface consumida pelos servicos (INT-014).
type ObjectStorage interface {
	Put(ctx context.Context, key string, r io.Reader, size int64, contentType string) error
	// Head devolve os metadados; ErrNotFound se nao existir.
	Head(ctx context.Context, key string) (ObjectInfo, error)
	// ReadPrefix le ate n bytes do inicio do objeto (deteccao de tipo).
	ReadPrefix(ctx context.Context, key string, n int64) ([]byte, error)
	Delete(ctx context.Context, key string) error
	PresignGet(ctx context.Context, key string, ttl time.Duration) (string, error)
	PresignPut(ctx context.Context, key string, ttl time.Duration) (string, error)
	// Ready verifica se o bucket existe e e acessivel.
	Ready(ctx context.Context) error
}

// Config e a configuracao do cliente S3.
type Config struct {
	Endpoint  string // host:porta, sem esquema
	AccessKey string
	SecretKey string
	Bucket    string
	UseSSL    bool
	// PublicURL e a base usada nas URLs pre-assinadas, quando o endereco que o
	// app enxerga difere do endpoint interno (ex.: http://localhost:19000).
	PublicURL string
	Region    string
}

// S3 implementa ObjectStorage.
type S3 struct {
	internal *minio.Client // operacoes do backend
	public   *minio.Client // so assina URLs (nao faz chamadas de rede)
	bucket   string
}

// NewS3 cria o cliente. Nao faz chamada de rede.
func NewS3(cfg Config) (*S3, error) {
	if cfg.Endpoint == "" || cfg.AccessKey == "" || cfg.SecretKey == "" || cfg.Bucket == "" {
		return nil, ErrDisabled
	}
	region := cfg.Region
	if region == "" {
		region = "us-east-1"
	}
	creds := credentials.NewStaticV4(cfg.AccessKey, cfg.SecretKey, "")
	in, err := minio.New(cfg.Endpoint, &minio.Options{Creds: creds, Secure: cfg.UseSSL, Region: region})
	if err != nil {
		return nil, fmt.Errorf("cliente S3: %w", err)
	}
	pub := in
	if cfg.PublicURL != "" {
		u, err := url.Parse(cfg.PublicURL)
		if err != nil || u.Host == "" {
			return nil, fmt.Errorf("STORAGE_PUBLIC_URL invalida: %q", cfg.PublicURL)
		}
		// Region fixa: assinar nao pode depender de GetBucketLocation no host publico.
		pub, err = minio.New(u.Host, &minio.Options{Creds: creds, Secure: u.Scheme == "https", Region: region})
		if err != nil {
			return nil, fmt.Errorf("cliente S3 publico: %w", err)
		}
	}
	return &S3{internal: in, public: pub, bucket: cfg.Bucket}, nil
}

// Put grava o objeto.
func (s *S3) Put(ctx context.Context, key string, r io.Reader, size int64, contentType string) error {
	_, err := s.internal.PutObject(ctx, s.bucket, key, r, size, minio.PutObjectOptions{ContentType: contentType})
	return err
}

// Head devolve os metadados do objeto.
func (s *S3) Head(ctx context.Context, key string) (ObjectInfo, error) {
	st, err := s.internal.StatObject(ctx, s.bucket, key, minio.StatObjectOptions{})
	if err != nil {
		if isNotFound(err) {
			return ObjectInfo{}, ErrNotFound
		}
		return ObjectInfo{}, err
	}
	return ObjectInfo{Key: key, Size: st.Size, ContentType: st.ContentType}, nil
}

// ReadPrefix le os primeiros n bytes.
func (s *S3) ReadPrefix(ctx context.Context, key string, n int64) ([]byte, error) {
	opts := minio.GetObjectOptions{}
	if err := opts.SetRange(0, n-1); err != nil {
		return nil, err
	}
	obj, err := s.internal.GetObject(ctx, s.bucket, key, opts)
	if err != nil {
		return nil, err
	}
	defer obj.Close()
	b, err := io.ReadAll(io.LimitReader(obj, n))
	if err != nil {
		if isNotFound(err) {
			return nil, ErrNotFound
		}
		return nil, err
	}
	return b, nil
}

// Delete remove o objeto (sem erro se nao existir).
func (s *S3) Delete(ctx context.Context, key string) error {
	return s.internal.RemoveObject(ctx, s.bucket, key, minio.RemoveObjectOptions{})
}

// PresignGet gera URL GET de curta duracao.
func (s *S3) PresignGet(ctx context.Context, key string, ttl time.Duration) (string, error) {
	u, err := s.public.PresignedGetObject(ctx, s.bucket, key, ttl, nil)
	if err != nil {
		return "", err
	}
	return u.String(), nil
}

// PresignPut gera URL PUT de curta duracao (upload direto do app ao storage).
func (s *S3) PresignPut(ctx context.Context, key string, ttl time.Duration) (string, error) {
	u, err := s.public.PresignedPutObject(ctx, s.bucket, key, ttl)
	if err != nil {
		return "", err
	}
	return u.String(), nil
}

// Ready verifica o bucket.
func (s *S3) Ready(ctx context.Context) error {
	ok, err := s.internal.BucketExists(ctx, s.bucket)
	if err != nil {
		return err
	}
	if !ok {
		return fmt.Errorf("bucket %q nao existe", s.bucket)
	}
	return nil
}

// EnsureBucket cria o bucket se nao existir (usado em testes e no dev sem minio-setup).
func (s *S3) EnsureBucket(ctx context.Context) error {
	ok, err := s.internal.BucketExists(ctx, s.bucket)
	if err != nil {
		return err
	}
	if ok {
		return nil
	}
	return s.internal.MakeBucket(ctx, s.bucket, minio.MakeBucketOptions{})
}

func isNotFound(err error) bool {
	var resp minio.ErrorResponse
	if errors.As(err, &resp) {
		return resp.StatusCode == 404 || resp.Code == "NoSuchKey"
	}
	return strings.Contains(err.Error(), "does not exist")
}
