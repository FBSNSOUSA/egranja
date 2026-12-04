package ai

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
)

// KeyVersion e a versao da chave mestra gravada em ai_providers.key_version
// (permite rotacao futura recifrando tudo numa transacao).
const KeyVersion = 1

// devMasterSeed so e usado com APP_ENV=development sem AI_MASTER_KEY. Fora
// de dev a chave e obrigatoria (D13, config.Validate).
const devMasterSeed = "egranja-dev-only-ai-master-key-nao-usar-em-producao"

// SecretBox cifra as chaves de API com AES-256-GCM. O nonce aleatorio de 12
// bytes vai na frente do ciphertext e o AAD e o ID do provedor, o que impede
// trocar o ciphertext entre linhas.
type SecretBox struct {
	aead cipher.AEAD
}

// NewSecretBox cria a caixa a partir de AI_MASTER_KEY (base64 de 32 bytes).
func NewSecretBox(masterKeyB64 string) (*SecretBox, error) {
	raw, err := base64.StdEncoding.DecodeString(masterKeyB64)
	if err != nil || len(raw) != 32 {
		return nil, errors.New("AI_MASTER_KEY deve ser base64 de 32 bytes")
	}
	return newBox(raw)
}

// NewDevSecretBox cria a caixa de desenvolvimento (chave derivada fixa).
func NewDevSecretBox() *SecretBox {
	sum := sha256.Sum256([]byte(devMasterSeed))
	b, _ := newBox(sum[:])
	return b
}

func newBox(key []byte) (*SecretBox, error) {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, err
	}
	return &SecretBox{aead: aead}, nil
}

// Seal cifra o texto com o AAD informado.
func (b *SecretBox) Seal(plaintext, aad []byte) ([]byte, error) {
	nonce := make([]byte, b.aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	return b.aead.Seal(nonce, nonce, plaintext, aad), nil
}

// Open decifra o que Seal produziu.
func (b *SecretBox) Open(ciphertext, aad []byte) ([]byte, error) {
	ns := b.aead.NonceSize()
	if len(ciphertext) < ns+b.aead.Overhead() {
		return nil, errors.New("ciphertext curto demais")
	}
	pt, err := b.aead.Open(nil, ciphertext[:ns], ciphertext[ns:], aad)
	if err != nil {
		return nil, fmt.Errorf("falha ao decifrar a chave do provedor: %w", err)
	}
	return pt, nil
}

// Last4 devolve os 4 ultimos caracteres para exibicao.
func Last4(key string) string {
	if len(key) <= 4 {
		return key
	}
	return key[len(key)-4:]
}
