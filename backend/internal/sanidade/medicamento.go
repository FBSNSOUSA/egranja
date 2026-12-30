package sanidade

import (
	"errors"
	"math"
	"strings"
	"time"

	"github.com/FBSNSOUSA/egranja/backend/internal/model"
	"github.com/google/uuid"
	"gorm.io/gorm"
)

// Medicamentos terapeuticos da ficha do lote (Onda B2, D121): os campos da
// ficha da integradora, gravados igual pela REST e pelo sync (entidade
// medicamento, acao Registro: o operador tambem registra).

// MedicamentoInput e o corpo de POST /lotes/:id/medicamentos e o payload do sync.
type MedicamentoInput struct {
	DataInicio          string     `json:"data_inicio" validate:"required"`
	DataFim             *string    `json:"data_fim"`
	Medicamento         string     `json:"medicamento" validate:"required,max=200"`
	Dosagem             *string    `json:"dosagem" validate:"omitempty,max=100"`
	Via                 *string    `json:"via" validate:"omitempty,max=50"`
	PeriodoCarenciaDias *int       `json:"periodo_carencia_dias" validate:"omitempty,gte=0,lte=365"`
	Responsavel         *string    `json:"responsavel" validate:"omitempty,max=200"`
	Observacao          *string    `json:"observacao" validate:"omitempty,max=2000"`
	Quantidade          *float64   `json:"quantidade" validate:"omitempty,gt=0,lte=1000000"`
	Unidade             *string    `json:"unidade" validate:"omitempty,oneof=kg g L mL un dose"`
	Partida             *string    `json:"partida" validate:"omitempty,max=60"`
	Validade            *string    `json:"validade"`
	VeterinarioID       *uuid.UUID `json:"veterinario_id"`
	VeterinarioNome     *string    `json:"veterinario_nome" validate:"omitempty,max=200"`
	VeterinarioCRMV     *string    `json:"veterinario_crmv" validate:"omitempty,max=30"`
	Prescricao          *string    `json:"prescricao" validate:"omitempty,max=200"`
}

func textoOuNil(p *string) *string {
	if p == nil {
		return nil
	}
	s := strings.TrimSpace(*p)
	if s == "" {
		return nil
	}
	return &s
}

func dataOpcional(campo string, p *string) (*time.Time, error) {
	if p == nil || strings.TrimSpace(*p) == "" {
		return nil, nil
	}
	s := strings.TrimSpace(*p)
	if len(s) > 10 {
		s = s[:10]
	}
	d, err := time.Parse("2006-01-02", s)
	if err != nil {
		return nil, invalida(campo, "Data inválida. Use AAAA-MM-DD.")
	}
	return &d, nil
}

// NormalizarMedicamento valida o input e monta o registro (sem gravar). O
// veterinario pode ser um usuario (nome e registro profissional vem do
// cadastro quando nao informados) ou so nome + CRMV.
func NormalizarMedicamento(tx *gorm.DB, loteID uuid.UUID, in MedicamentoInput) (*model.Medicamento, error) {
	inicio, err := dataOpcional("data_inicio", &in.DataInicio)
	if err != nil {
		return nil, err
	}
	if inicio == nil {
		return nil, invalida("data_inicio", "Informe a data de início da administração.")
	}
	fim, err := dataOpcional("data_fim", in.DataFim)
	if err != nil {
		return nil, err
	}
	if fim != nil && fim.Before(*inicio) {
		return nil, invalida("data_fim", "A data de término não pode ser anterior à de início.")
	}
	validade, err := dataOpcional("validade", in.Validade)
	if err != nil {
		return nil, err
	}
	nome := strings.TrimSpace(in.Medicamento)
	if nome == "" {
		return nil, invalida("medicamento", "Informe o produto.")
	}
	m := &model.Medicamento{
		LoteID: loteID, DataInicio: *inicio, DataFim: fim, Medicamento: nome, Dosagem: textoOuNil(in.Dosagem),
		Via: textoOuNil(in.Via), PeriodoCarenciaDias: in.PeriodoCarenciaDias, Responsavel: textoOuNil(in.Responsavel),
		Observacao: textoOuNil(in.Observacao), Unidade: textoOuNil(in.Unidade), Partida: textoOuNil(in.Partida),
		Validade: validade, VeterinarioID: in.VeterinarioID, VeterinarioNome: textoOuNil(in.VeterinarioNome),
		VeterinarioCRMV: textoOuNil(in.VeterinarioCRMV), Prescricao: textoOuNil(in.Prescricao),
	}
	if in.Quantidade != nil {
		q := math.Round(*in.Quantidade*1000) / 1000
		m.Quantidade = &q
	}
	if m.Quantidade != nil && m.Unidade == nil {
		return nil, invalida("unidade", "Informe a unidade da quantidade.")
	}
	if in.VeterinarioID != nil {
		var vet struct {
			Nome                 string
			RegistroProfissional *string
		}
		res := tx.Raw(`SELECT nome, registro_profissional FROM usuarios WHERE id = ?`, *in.VeterinarioID).Scan(&vet)
		if res.Error != nil {
			return nil, res.Error
		}
		if res.RowsAffected == 0 {
			return nil, invalida("veterinario_id", "O veterinário informado não existe.")
		}
		if m.VeterinarioNome == nil {
			m.VeterinarioNome = &vet.Nome
		}
		if m.VeterinarioCRMV == nil {
			m.VeterinarioCRMV = textoOuNil(vet.RegistroProfissional)
		}
	}
	return m, nil
}

// GravarMedicamento grava (ou edita) o medicamento normalizado com o id e o
// op_id informados. A trilha de auditoria fica com o chamador.
func GravarMedicamento(tx *gorm.DB, m *model.Medicamento, id uuid.UUID, opID, userID *uuid.UUID, exists bool) error {
	m.ID, m.OpID, m.ResponsavelID = id, opID, userID
	if !exists {
		return tx.Create(m).Error
	}
	res := tx.Model(&model.Medicamento{}).Where("id = ?", id).Updates(map[string]interface{}{
		"data_inicio": m.DataInicio, "data_fim": m.DataFim, "medicamento": m.Medicamento, "dosagem": m.Dosagem,
		"via": m.Via, "periodo_carencia_dias": m.PeriodoCarenciaDias, "responsavel": m.Responsavel,
		"observacao": m.Observacao, "quantidade": m.Quantidade, "unidade": m.Unidade, "partida": m.Partida,
		"validade": m.Validade, "veterinario_id": m.VeterinarioID, "veterinario_nome": m.VeterinarioNome,
		"veterinario_crmv": m.VeterinarioCRMV, "prescricao": m.Prescricao, "op_id": opID,
	})
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		return errors.New("medicamento nao encontrado")
	}
	return nil
}

// EventoMedicamento sao os dados do evento da trilha (REST e sync).
func EventoMedicamento(m *model.Medicamento) map[string]interface{} {
	carencia := 0
	if m.PeriodoCarenciaDias != nil {
		carencia = *m.PeriodoCarenciaDias
	}
	d := map[string]interface{}{
		"medicamento_id": m.ID.String(), "medicamento": m.Medicamento,
		"data_inicio": m.DataInicio.Format("2006-01-02"), "carencia_dias": carencia,
	}
	if m.Partida != nil {
		d["partida"] = *m.Partida
	}
	if m.VeterinarioNome != nil {
		d["veterinario"] = *m.VeterinarioNome
	}
	return d
}
