package model

import (
	"time"
	_ "time/tzdata" // D27: fusos IANA embutidos

	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Granja representa uma propriedade/granja (multi-granja).
type Granja struct {
	ID        uuid.UUID `gorm:"type:uuid;primaryKey;default:gen_random_uuid()" json:"id"`
	UsuarioID uuid.UUID `gorm:"type:uuid;not null;index:idx_granjas_usuario" json:"usuario_id" validate:"required"`
	Nome      string    `gorm:"type:varchar(200);not null" json:"nome" validate:"required,max=200"`
	Endereco  string    `gorm:"type:text" json:"endereco,omitempty"`
	Cidade    string    `gorm:"type:varchar(100)" json:"cidade,omitempty" validate:"max=100"`
	Estado    string    `gorm:"type:varchar(2)" json:"estado,omitempty" validate:"max=2"`
	Latitude  *float64  `gorm:"type:numeric(10,7)" json:"latitude,omitempty"`
	Longitude *float64  `gorm:"type:numeric(10,7)" json:"longitude,omitempty"`
	// Timezone e o fuso IANA da granja (D27): idades e datas civis usam este fuso.
	Timezone  string    `gorm:"type:varchar(64);not null;default:America/Sao_Paulo" json:"timezone"`
	// FotoMidiaID e a foto da granja (midia contexto granja, PUT /granjas/:id/foto).
	FotoMidiaID *uuid.UUID `gorm:"type:uuid" json:"foto_midia_id,omitempty"`
	// Contato e identificacao na integradora (D102).
	Telefone                  *string `gorm:"type:varchar(30)" json:"telefone,omitempty"`
	IntegradoraNome           *string `gorm:"type:varchar(120)" json:"integradora_nome,omitempty"`
	CodigoParceiro            *string `gorm:"type:varchar(40)" json:"codigo_parceiro,omitempty"`
	CodigoEstabelecimentoOesa *string `gorm:"column:codigo_estabelecimento_oesa;type:varchar(40)" json:"codigo_estabelecimento_oesa,omitempty"`
	CreatedAt time.Time `gorm:"not null;default:now()" json:"created_at"`
	UpdatedAt time.Time `gorm:"not null;default:now()" json:"updated_at"`

	// Relacionamentos
	Usuario    Usuario     `gorm:"foreignKey:UsuarioID" json:"-"`
	Galpaos    []Galpao    `gorm:"foreignKey:GranjaID" json:"galpaos,omitempty"`
	Visitantes []Visitante `gorm:"foreignKey:GranjaID" json:"visitantes,omitempty"`
}

func (Granja) TableName() string {
	return "granjas"
}

func (g *Granja) BeforeCreate(tx *gorm.DB) error {
	if g.ID == uuid.Nil {
		g.ID = uuid.New()
	}
	if g.Timezone == "" {
		g.Timezone = FusoPadrao
	}
	return nil
}

// FusoPadrao e o fuso usado quando a granja nao informa outro (D27).
const FusoPadrao = "America/Sao_Paulo"

// Location devolve o fuso da granja (padrao America/Sao_Paulo se invalido).
func (g *Granja) Location() *time.Location {
	return LocationOrDefault(g.Timezone)
}

// LocationOrDefault carrega o fuso IANA, caindo no padrao se vazio ou invalido.
// O banco de fusos vai embutido no binario (time/tzdata), pois a imagem
// alpine/distroless pode nao ter /usr/share/zoneinfo.
func LocationOrDefault(tz string) *time.Location {
	if tz != "" {
		if loc, err := time.LoadLocation(tz); err == nil {
			return loc
		}
	}
	if loc, err := time.LoadLocation(FusoPadrao); err == nil {
		return loc
	}
	return time.FixedZone("BRT", -3*3600)
}

// DataCivil devolve a meia-noite UTC do dia civil de t no fuso loc. As colunas
// DATE do banco sao lidas como meia-noite UTC, entao datas civis comparam-se
// sempre nesse formato.
func DataCivil(t time.Time, loc *time.Location) time.Time {
	l := t.In(loc)
	return time.Date(l.Year(), l.Month(), l.Day(), 0, 0, 0, 0, time.UTC)
}

// DiasEntre conta os dias civis entre duas datas (b - a), ignorando horario.
func DiasEntre(a, b time.Time) int {
	da := time.Date(a.Year(), a.Month(), a.Day(), 0, 0, 0, 0, time.UTC)
	db := time.Date(b.Year(), b.Month(), b.Day(), 0, 0, 0, 0, time.UTC)
	return int(db.Sub(da).Hours() / 24)
}
