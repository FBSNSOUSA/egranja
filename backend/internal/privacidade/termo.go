package privacidade

// VersaoTermoUso e a versao vigente do termo de uso (D83). Ao mudar o texto,
// mude a versao: o aceite fica registrado em aceites_termos com data, IP e
// navegador.
const VersaoTermoUso = "2026-12-06"

// NovoTermoUso monta o termo de uso vigente do Granjex.
func NovoTermoUso(contato string) Aviso {
	return Aviso{
		Versao: VersaoTermoUso,
		Titulo: "Termo de Uso do Granjex",
		Secoes: []Secao{
			{"O serviço", "O Granjex é um software de gestão de granjas oferecido como serviço (SaaS). Ele registra criações, galpões, lotes, indicadores, sanidade e custos, e ajuda produtores, técnicos e organizações a acompanhar a produção."},
			{"Sua conta", "Você é responsável pelas informações cadastradas e pela guarda da sua senha. Contas de técnico e de organização só podem cadastrar dados de produtores que autorizaram esse cadastro."},
			{"Dono dos dados", "Os dados da granja pertencem ao produtor. Quando um técnico cadastra um cooperado, o produtor assume a propriedade dos dados ao aceitar o convite e pode, a qualquer momento, reduzir ou retirar o acesso do técnico."},
			{"Planos e pagamento", "O uso é cobrado por plano mensal conforme a faixa de galpões, com período de teste gratuito. O pagamento pode ser feito pelo produtor, pelo técnico ou por uma organização (patrocínio). Os preços vigentes ficam na tela Meu plano."},
			{"Atraso e bloqueio", "Com fatura vencida, depois da carência informada na tela Meu plano, os novos registros ficam pausados até a regularização. A consulta e a exportação dos seus dados continuam sempre disponíveis."},
			{"Cancelamento", "Você pode cancelar a assinatura quando quiser. Os registros ficam liberados até o fim do período já pago e os dados continuam disponíveis para consulta e exportação."},
			{"Nota fiscal", "A nota fiscal de serviço é emitida após a confirmação de cada pagamento, em nome de quem paga."},
			{"Privacidade", "O tratamento de dados pessoais segue o Aviso de Privacidade, aceito junto com este termo."},
			{"Contato", "Dúvidas sobre este termo podem ser enviadas ao e-mail de contato informado no Aviso de Privacidade."},
		},
		Encarregado: contato,
	}
}
