package sanidade

import (
	"fmt"
	"math"

	"github.com/google/uuid"
)

// ItemBiosseguranca e um item do checklist de biosseguridade da granja.
type ItemBiosseguranca struct {
	Codigo    string `json:"codigo"`
	Descricao string `json:"descricao"`
}

// ItensBiosseguranca e o catalogo fixo do checklist (base: PNSA/MAPA, IN 56/2007
// e Portaria SDA 798/2023). A lista e a mesma para todas as granjas, para que
// o score seja comparavel. Itens a validar com o veterinario responsavel.
var ItensBiosseguranca = []ItemBiosseguranca{
	{"cerca_perimetral", "Cerca perimetral íntegra e portão fechado"},
	{"portaria_controlada", "Acesso por portaria com controle de entrada"},
	{"registro_visitantes", "Livro de registro de visitantes em dia"},
	{"controle_veiculos", "Veículos higienizados antes de entrar (rodolúvio ou arco de desinfecção)"},
	{"pediluvio", "Pedilúvio com solução desinfetante renovada"},
	{"troca_roupa_calcado", "Troca de roupa e calçado na entrada dos galpões"},
	{"controle_pragas", "Controle de roedores, insetos e aves silvestres"},
	{"agua_tratada", "Água tratada e caixa higienizada"},
	{"destino_mortalidade", "Destino adequado da mortalidade (composteira ou incinerador)"},
	{"limpeza_desinfeccao", "Limpeza e desinfecção de galpões e equipamentos"},
	{"vazio_sanitario", "Vazio sanitário cumprido entre lotes"},
	{"sem_outras_aves", "Sem outras aves ou animais domésticos na área"},
}

// RespostaBiosseguranca e a resposta a um item.
type RespostaBiosseguranca struct {
	Codigo     string  `json:"codigo"`
	Conforme   bool    `json:"conforme"`
	Observacao *string `json:"observacao,omitempty"`
	// MidiaIDs sao as fotos do item (midias contexto biosseguranca da granja,
	// 000301). Guarda-se o id; GET /midias/:id da a URL.
	MidiaIDs []uuid.UUID `json:"midia_ids,omitempty"`
}

// ErroBiosseguranca descreve resposta invalida.
type ErroBiosseguranca struct{ Msg string }

func (e *ErroBiosseguranca) Error() string { return e.Msg }

// CalcularScore valida as respostas (todos os itens do catalogo, sem repeticao
// nem codigo desconhecido) e devolve conformes, total e score em porcentagem
// com duas casas: conformes / total x 100.
func CalcularScore(respostas []RespostaBiosseguranca) (conformes, total int, score float64, err error) {
	conhecidos := map[string]bool{}
	for _, it := range ItensBiosseguranca {
		conhecidos[it.Codigo] = false
	}
	for _, r := range respostas {
		visto, ok := conhecidos[r.Codigo]
		if !ok {
			return 0, 0, 0, &ErroBiosseguranca{fmt.Sprintf("Item desconhecido: %q.", r.Codigo)}
		}
		if visto {
			return 0, 0, 0, &ErroBiosseguranca{fmt.Sprintf("Item repetido: %q.", r.Codigo)}
		}
		conhecidos[r.Codigo] = true
		if r.Conforme {
			conformes++
		}
	}
	for _, it := range ItensBiosseguranca {
		if !conhecidos[it.Codigo] {
			return 0, 0, 0, &ErroBiosseguranca{fmt.Sprintf("Falta responder o item %q.", it.Codigo)}
		}
	}
	total = len(ItensBiosseguranca)
	score = math.Round(float64(conformes)/float64(total)*10000) / 100
	return conformes, total, score, nil
}
