// Package auth emite e valida os tokens de sessao (D12).
//
//   - Access token: JWT HS256 de curta duracao (30 min por padrao), com
//     typ=access, iss, aud, jti. E o unico token aceito como Bearer.
//   - Refresh token: valor opaco aleatorio (nao e JWT). So o hash SHA-256 e
//     guardado em refresh_tokens; rotacao e revogacao ficam no AuthService.
package auth

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
)

// TypeAccess e o valor da claim typ nos access tokens.
const TypeAccess = "access"

var (
	// ErrTokenExpired indica access token expirado (cliente deve renovar).
	ErrTokenExpired = errors.New("token expirado")
	// ErrTokenInvalid indica token malformado, com assinatura, emissor,
	// audiencia ou tipo incorretos.
	ErrTokenInvalid = errors.New("token invalido")
)

// Claims sao as claims do access token.
type Claims struct {
	UserID uuid.UUID `json:"user_id"`
	Tipo   string    `json:"tipo"`
	Typ    string    `json:"typ"`
	// Terminal (L7): so presentes no token do modo terminal.
	GalpaoID *uuid.UUID `json:"galpao_id,omitempty"`
	DeviceID *uuid.UUID `json:"device_id,omitempty"`
	jwt.RegisteredClaims
}

// TokenManager emite e valida access tokens.
type TokenManager struct {
	secret    []byte
	issuer    string
	audience  string
	accessTTL time.Duration
	now       func() time.Time
}

// NewTokenManager cria um TokenManager.
func NewTokenManager(secret, issuer, audience string, accessTTL time.Duration) *TokenManager {
	return &TokenManager{secret: []byte(secret), issuer: issuer, audience: audience, accessTTL: accessTTL, now: time.Now}
}

// AccessTTL devolve a validade do access token.
func (m *TokenManager) AccessTTL() time.Duration { return m.accessTTL }

// IssueAccess emite um access token para o usuario.
func (m *TokenManager) IssueAccess(userID uuid.UUID, tipo string) (string, error) {
	now := m.now()
	claims := Claims{
		UserID: userID,
		Tipo:   tipo,
		Typ:    TypeAccess,
		RegisteredClaims: jwt.RegisteredClaims{
			ID:        uuid.NewString(),
			Subject:   userID.String(),
			Issuer:    m.issuer,
			Audience:  jwt.ClaimStrings{m.audience},
			IssuedAt:  jwt.NewNumericDate(now),
			NotBefore: jwt.NewNumericDate(now),
			ExpiresAt: jwt.NewNumericDate(now.Add(m.accessTTL)),
		},
	}
	return jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString(m.secret)
}

// ParseAccess valida assinatura (so HS256), exp/nbf, iss, aud e typ=access.
func (m *TokenManager) ParseAccess(token string) (*Claims, error) {
	claims := &Claims{}
	parsed, err := jwt.ParseWithClaims(token, claims,
		func(*jwt.Token) (interface{}, error) { return m.secret, nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithIssuer(m.issuer),
		jwt.WithAudience(m.audience),
		jwt.WithExpirationRequired(),
		jwt.WithTimeFunc(m.now),
	)
	if err != nil {
		// SEC-028: na v5 o erro vem embrulhado; errors.Is e obrigatorio.
		if errors.Is(err, jwt.ErrTokenExpired) {
			return nil, ErrTokenExpired
		}
		return nil, fmt.Errorf("%w: %v", ErrTokenInvalid, err)
	}
	if !parsed.Valid || claims.Typ != TypeAccess || claims.UserID == uuid.Nil {
		return nil, ErrTokenInvalid
	}
	return claims, nil
}

// TypeTerminal e o valor da claim typ nos tokens curtos do modo terminal
// (tablet no galpao, L7). Carregam o galpao e o dispositivo e so valem nas
// rotas da whitelist do terminal; nunca servem como access token comum.
const TypeTerminal = "terminal"

// IssueTerminal emite o token curto do terminal, preso a um galpao e a um dispositivo.
func (m *TokenManager) IssueTerminal(userID uuid.UUID, tipo string, galpaoID, deviceID uuid.UUID, ttl time.Duration) (string, error) {
	now := m.now()
	claims := Claims{
		UserID:   userID,
		Tipo:     tipo,
		Typ:      TypeTerminal,
		GalpaoID: &galpaoID,
		DeviceID: &deviceID,
		RegisteredClaims: jwt.RegisteredClaims{
			ID:        uuid.NewString(),
			Subject:   userID.String(),
			Issuer:    m.issuer,
			Audience:  jwt.ClaimStrings{m.audience},
			IssuedAt:  jwt.NewNumericDate(now),
			NotBefore: jwt.NewNumericDate(now),
			ExpiresAt: jwt.NewNumericDate(now.Add(ttl)),
		},
	}
	return jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString(m.secret)
}

// ParseSession valida um access token OU um token de terminal (typ=terminal,
// com galpao e dispositivo). Usado so pelo middleware de autenticacao.
func (m *TokenManager) ParseSession(token string) (*Claims, error) {
	claims := &Claims{}
	parsed, err := jwt.ParseWithClaims(token, claims,
		func(*jwt.Token) (interface{}, error) { return m.secret, nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithIssuer(m.issuer),
		jwt.WithAudience(m.audience),
		jwt.WithExpirationRequired(),
		jwt.WithTimeFunc(m.now),
	)
	if err != nil {
		if errors.Is(err, jwt.ErrTokenExpired) {
			return nil, ErrTokenExpired
		}
		return nil, fmt.Errorf("%w: %v", ErrTokenInvalid, err)
	}
	if !parsed.Valid || claims.UserID == uuid.Nil {
		return nil, ErrTokenInvalid
	}
	switch claims.Typ {
	case TypeAccess:
		return claims, nil
	case TypeTerminal:
		if claims.GalpaoID == nil || claims.DeviceID == nil {
			return nil, ErrTokenInvalid
		}
		return claims, nil
	}
	return nil, ErrTokenInvalid
}

// NewOpaqueToken gera um token opaco aleatorio (256 bits) e o seu hash.
func NewOpaqueToken() (raw string, hash string, err error) {
	b := make([]byte, 32)
	if _, err = rand.Read(b); err != nil {
		return "", "", err
	}
	raw = base64.RawURLEncoding.EncodeToString(b)
	return raw, HashToken(raw), nil
}

// HashToken devolve o SHA-256 hexadecimal de um token opaco.
func HashToken(raw string) string {
	sum := sha256.Sum256([]byte(raw))
	return hex.EncodeToString(sum[:])
}
