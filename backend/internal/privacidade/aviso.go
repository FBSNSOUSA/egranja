// Package privacidade reune o que a LGPD exige do Granjex: aviso de privacidade
// versionado (D60), exportacao e exclusao de conta com anonimizacao (D61) e
// retencao com expurgo (D63).
package privacidade

// VersaoAviso e a versao vigente do aviso de privacidade. Ao mudar o texto,
// mude a versao: quem aceitou uma versao anterior precisa aceitar de novo.
const VersaoAviso = "2026-12-03"

// Secao e um bloco do aviso.
type Secao struct {
	Titulo string `json:"titulo"`
	Texto  string `json:"texto"`
}

// Aviso e o aviso de privacidade servido pela API.
type Aviso struct {
	Versao      string  `json:"versao"`
	Titulo      string  `json:"titulo"`
	Secoes      []Secao `json:"secoes"`
	Encarregado string  `json:"encarregado_email"`
}

// NovoAviso monta o aviso vigente. contato e o e-mail do encarregado (DPO).
func NovoAviso(contato string) Aviso {
	return Aviso{
		Versao: VersaoAviso,
		Titulo: "Aviso de Privacidade do Granjex",
		Secoes: []Secao{
			{"Quem somos", "O Granjex é um sistema de gestão de granjas avícolas de corte. Somos os controladores dos dados pessoais tratados para a sua conta."},
			{"Quais dados tratamos", "Nome, e-mail, telefone e foto do perfil; endereço e localização da granja; registros de lotes, pesagens, mortalidade, ração, água, ambiência, sanidade e financeiro; mensagens do chat; e, de terceiros, nome, documento (guardado mascarado), origem, motivo e placa de visitantes e nome e número de destinatarios de WhatsApp."},
			{"Para que usamos", "Prestar o serviço de gestão do lote, gerar indicadores e alertas, permitir o acompanhamento do seu técnico, cumprir obrigações sanitárias de biosseguridade e rastreabilidade e proteger a conta."},
			{"Com quem compartilhamos", "Com os colaboradores e o técnico que você autorizar. Serviços de previsão do tempo recebem apenas coordenadas aproximadas. Provedores de inteligência artificial externos só recebem dados se você der o consentimento específico, e podem processar fora do Brasil. O WhatsApp só é usado com o seu consentimento."},
			{"Consentimentos", "Envio a provedores de IA externos, gravação e análise de áudio e imagem e uso do WhatsApp dependem de consentimento próprio, que você pode conceder e revogar a qualquer momento em Privacidade."},
			{"Por quanto tempo guardamos", "Leituras brutas de sensores por 180 dias; mídia do chat por 5 anos; áudios da IA de campo por 1 ano; registros de visitantes por 2 anos. Os prazos podem ser ajustados pelo operador do sistema. Depois do prazo, os dados são apagados ou anonimizados automaticamente."},
			{"Seus direitos", "Você pode confirmar o tratamento, acessar e exportar seus dados em JSON, corrigi-los, revogar consentimentos e excluir a conta. Na exclusão, seus dados pessoais são anonimizados e os dados zootécnicos dos lotes permanecem apenas de forma anonima."},
			{"Segurança", "Usamos conexão cifrada, senhas com hash, controle de acesso por recurso, logs sem dados pessoais e uma trilha de auditoria dos eventos do lote."},
			{"Encarregado", "Dúvidas e solicitações sobre seus dados podem ser enviadas ao encarregado pelo e-mail informado neste aviso."},
		},
		Encarregado: contato,
	}
}
