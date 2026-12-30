package operacional

// Catalogo da avaliacao tecnica (D127). A visita guarda o codigo do modelo e
// o codigo de cada item; os rotulos ficam no codigo, versionados por modelo,
// para que uma revisao da ficha da integradora vire um modelo novo sem
// reescrever as visitas antigas. O app tem uma copia (avaliacao_tecnica.dart)
// para funcionar sem sinal.

// ModeloVisitaPadrao e a pagina 4 da Ficha de Acompanhamento do Lote
// (PLAN_AGR_9014, revisao 12).
const ModeloVisitaPadrao = "PLAN_AGR_9014_r12"

// Resultados de um item avaliado.
const (
	ResultadoOK          = "ok"
	ResultadoAtencao     = "atencao"
	ResultadoNaoConforme = "nao_conforme"
	ResultadoNA          = "na"
)

// ItemVisita e uma linha da avaliacao tecnica.
type ItemVisita struct {
	Codigo string `json:"codigo"`
	Rotulo string `json:"rotulo"`
}

// ModeloVisita e uma versao da ficha de avaliacao.
type ModeloVisita struct {
	Codigo string       `json:"codigo"`
	Nome   string       `json:"nome"`
	Itens  []ItemVisita `json:"itens"`
}

// Possui informa se o item pertence ao modelo.
func (m ModeloVisita) Possui(codigo string) bool {
	for _, it := range m.Itens {
		if it.Codigo == codigo {
			return true
		}
	}
	return false
}

// Rotulo do item (o proprio codigo se nao pertencer ao modelo).
func (m ModeloVisita) Rotulo(codigo string) string {
	for _, it := range m.Itens {
		if it.Codigo == codigo {
			return it.Rotulo
		}
	}
	return codigo
}

// modelosVisita: os 19 itens da ficha, na ordem e com os rotulos do papel.
var modelosVisita = []ModeloVisita{{
	Codigo: ModeloVisitaPadrao,
	Nome:   "Ficha de Acompanhamento do Lote (PLAN_AGR_9014 rev. 12)",
	Itens: []ItemVisita{
		{"pinteira_alojamento", "Condição na pinteira no alojamento"},
		{"papel_recebimento", "Uso de papel no recebimento"},
		{"conforto_termico", "Conforto térmico"},
		{"sistema_aquecimento", "Sistema de aquecimento"},
		{"cloracao_agua", "Cloração da água"},
		{"qualidade_cama", "Qualidade da cama"},
		{"organizacao", "Organização interna e externa"},
		{"ventilacao_minima", "Ventilação mínima"},
		{"iluminacao", "Iluminação"},
		{"comedouros", "Comedouros"},
		{"bebedouros", "Bebedouros"},
		{"ventiladores_exaustores", "Ventiladores/exaustores"},
		{"nebulizacao", "Nebulização"},
		{"limpeza_caixa_agua", "Limpeza da caixa d'água"},
		{"silo", "Limpeza e condições do silo"},
		{"controle_cascudinho", "Controle de cascudinho"},
		{"controle_roedores", "Controle de roedores"},
		{"gas_amonia", "Gás amônia"},
		{"compostagem", "Compostagem"},
	},
}}

// ModelosVisita lista os modelos conhecidos (o padrao primeiro).
func ModelosVisita() []ModeloVisita { return modelosVisita }

// ModeloVisitaDe devolve o modelo pelo codigo (vazio = padrao).
func ModeloVisitaDe(codigo string) (ModeloVisita, bool) {
	if codigo == "" {
		codigo = ModeloVisitaPadrao
	}
	for _, m := range modelosVisita {
		if m.Codigo == codigo {
			return m, true
		}
	}
	return ModeloVisita{}, false
}
