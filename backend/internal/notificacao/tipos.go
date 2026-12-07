// Package notificacao e o ponto unico de envio de notificacoes (D42).
//
// Toda notificacao:
//  1. e gravada na central in-app (tabela notificacoes), sempre;
//  2. e empurrada pelo WebSocket da sala usuario:<id>, se o usuario estiver online;
//  3. vai por push (ntfy) e/ou e-mail (SMTP) conforme as preferencias do usuario
//     para aquele tipo. Push e e-mail sao assincronos e o resultado fica em
//     push_status / email_status.
//
// Uso pelos outros pacotes (ver docs/notificacoes.md):
//
//	notif.Enviar(ctx, usuarioID, notificacao.TipoAlertaZootecnico, "Titulo", "Corpo", map[string]any{"lote_id": id})
//	notif.EnviarParaGranja(ctx, granjaID, notificacao.Mensagem{...})
package notificacao

// Tipo identifica a categoria da notificacao (e a chave das preferencias).
type Tipo string

// Tipos conhecidos. Novos tipos devem ser acrescentados aqui com o padrao
// de canais em Padroes; um tipo desconhecido usa o padrao de TipoSistema.
const (
	TipoChatMensagem     Tipo = "chat_mensagem"
	TipoChatSolicitacao  Tipo = "chat_solicitacao"
	TipoAlertaZootecnico Tipo = "alerta_zootecnico"
	TipoAlertaIoT        Tipo = "alerta_iot"
	TipoSensorOffline    Tipo = "sensor_offline"
	TipoAlertaClima      Tipo = "alerta_clima"
	TipoSanidade         Tipo = "sanidade"
	TipoIA               Tipo = "ia"
	TipoWhatsApp         Tipo = "whatsapp"
	TipoConta            Tipo = "conta"
	TipoSistema          Tipo = "sistema"
)

// Prioridades.
const (
	PrioridadeBaixa   = "baixa"
	PrioridadeNormal  = "normal"
	PrioridadeAlta    = "alta"
	PrioridadeCritica = "critica"
)

// Padrao descreve os canais e a prioridade de um tipo quando o usuario nao
// escolheu nada.
type Padrao struct {
	Rotulo     string
	Push       bool
	Email      bool
	Prioridade string
}

// Padroes por tipo. Alertas vao por push; e-mail so para o que nao e urgente
// e precisa de registro (conta) ou e critico.
var Padroes = map[Tipo]Padrao{
	TipoChatMensagem:     {"Mensagens do chat", true, false, PrioridadeNormal},
	TipoChatSolicitacao:  {"Solicitações do técnico", true, true, PrioridadeAlta},
	TipoAlertaZootecnico: {"Alertas zootécnicos", true, false, PrioridadeAlta},
	TipoAlertaIoT:        {"Alertas de sensores", true, false, PrioridadeCritica},
	TipoSensorOffline:    {"Sensor sem comunicação", true, false, PrioridadeAlta},
	TipoAlertaClima:      {"Alertas de clima", true, false, PrioridadeAlta},
	TipoSanidade:         {"Sanidade e vacinas", true, true, PrioridadeAlta},
	TipoIA:               {"Análises da IA", false, false, PrioridadeBaixa},
	TipoWhatsApp:         {"Envios de WhatsApp", false, false, PrioridadeBaixa},
	TipoConta:            {"Conta e segurança", false, true, PrioridadeNormal},
	TipoSistema:          {"Avisos do sistema", false, false, PrioridadeNormal},
}

// TiposOrdenados e a ordem de exibicao na tela de preferencias.
var TiposOrdenados = []Tipo{
	TipoAlertaIoT, TipoAlertaZootecnico, TipoAlertaClima, TipoSensorOffline,
	TipoSanidade, TipoChatSolicitacao, TipoChatMensagem, TipoIA, TipoWhatsApp,
	TipoConta, TipoSistema,
}

// PadraoDe devolve o padrao do tipo (TipoSistema se desconhecido).
func PadraoDe(t Tipo) Padrao {
	if p, ok := Padroes[t]; ok {
		return p
	}
	return Padroes[TipoSistema]
}

func prioridadeValida(p string) bool {
	switch p {
	case PrioridadeBaixa, PrioridadeNormal, PrioridadeAlta, PrioridadeCritica:
		return true
	}
	return false
}
