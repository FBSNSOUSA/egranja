// Package privacidade reune o que a LGPD exige do eGranja: aviso de privacidade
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
		Titulo: "Aviso de Privacidade do eGranja",
		Secoes: []Secao{
			{"Quem somos", "O eGranja e um sistema de gestao de granjas avicolas de corte. Somos os controladores dos dados pessoais tratados para a sua conta."},
			{"Quais dados tratamos", "Nome, e-mail, telefone e foto do perfil; endereco e localizacao da granja; registros de lotes, pesagens, mortalidade, racao, agua, ambiencia, sanidade e financeiro; mensagens do chat; e, de terceiros, nome, documento (guardado mascarado), origem, motivo e placa de visitantes e nome e numero de destinatarios de WhatsApp."},
			{"Para que usamos", "Prestar o servico de gestao do lote, gerar indicadores e alertas, permitir o acompanhamento do seu tecnico, cumprir obrigacoes sanitarias de biosseguridade e rastreabilidade e proteger a conta."},
			{"Com quem compartilhamos", "Com os colaboradores e o tecnico que voce autorizar. Servicos de previsao do tempo recebem apenas coordenadas aproximadas. Provedores de inteligencia artificial externos so recebem dados se voce der o consentimento especifico, e podem processar fora do Brasil. O WhatsApp so e usado com o seu consentimento."},
			{"Consentimentos", "Envio a provedores de IA externos, gravacao e analise de audio e imagem e uso do WhatsApp dependem de consentimento proprio, que voce pode conceder e revogar a qualquer momento em Privacidade."},
			{"Por quanto tempo guardamos", "Leituras brutas de sensores por 180 dias; midia do chat por 5 anos; audios da IA de campo por 1 ano; registros de visitantes por 2 anos. Os prazos podem ser ajustados pelo operador do sistema. Depois do prazo, os dados sao apagados ou anonimizados automaticamente."},
			{"Seus direitos", "Voce pode confirmar o tratamento, acessar e exportar seus dados em JSON, corrigi-los, revogar consentimentos e excluir a conta. Na exclusao, seus dados pessoais sao anonimizados e os dados zootecnicos dos lotes permanecem apenas de forma anonima."},
			{"Seguranca", "Usamos conexao cifrada, senhas com hash, controle de acesso por recurso, logs sem dados pessoais e uma trilha de auditoria dos eventos do lote."},
			{"Encarregado", "Duvidas e solicitacoes sobre seus dados podem ser enviadas ao encarregado pelo e-mail informado neste aviso."},
		},
		Encarregado: contato,
	}
}
