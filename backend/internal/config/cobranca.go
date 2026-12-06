package config

// CobrancaConfig configura o gateway de pagamento (D85) e a NFS-e (D98).
// ASAAS_API_KEY vazio = gateway fake (desenvolvimento e testes). Fora de
// APP_ENV=production, o backend recusa a URL de producao do Asaas: so o
// sandbox e aceito. Variaveis documentadas em backend/.env.example.
type CobrancaConfig struct {
	AsaasURL      string
	AsaasAPIKey   string
	WebhookToken  string
	NFSeAtiva     bool
	NFSeServico   string
	NFSeDescricao string
	CicloCron     string
}

func loadCobranca() CobrancaConfig {
	return CobrancaConfig{
		AsaasURL:      getEnv("ASAAS_API_URL", "https://api-sandbox.asaas.com/v3"),
		AsaasAPIKey:   getEnv("ASAAS_API_KEY", ""),
		WebhookToken:  getEnv("ASAAS_WEBHOOK_TOKEN", ""),
		NFSeAtiva:     getEnvBool("COBRANCA_NFSE_ATIVA", false),
		NFSeServico:   getEnv("COBRANCA_NFSE_SERVICO", "Licenciamento ou cessão de direito de uso de programas de computação"),
		NFSeDescricao: getEnv("COBRANCA_NFSE_DESCRICAO", "Assinatura do software de gestão de granjas Granjex"),
		CicloCron:     getEnv("COBRANCA_CICLO_CRON", "20 6 * * *"),
	}
}
