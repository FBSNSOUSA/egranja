/// Nomes de rotas usados pelo GoRouter.
///
/// Definidos como constantes para evitar strings soltas e facilitar
/// refatoracoes. Cada constante corresponde a um `name:` no GoRoute.
class RouteNames {
  RouteNames._();

  // ── Auth ──────────────────────────────────────────────────────────────
  static const String splash = 'splash';
  static const String login = 'login';
  static const String register = 'register';
  static const String forgotPassword = 'forgot-password';
  static const String redefinirSenha = 'redefinir-senha';

  // ── Home ──────────────────────────────────────────────────────────────
  static const String home = 'home';

  // ── Lote ──────────────────────────────────────────────────────────────
  static const String novoLote = 'novo-lote';
  static const String loteDetail = 'lote-detail';
  static const String novaPesagem = 'nova-pesagem';
  static const String novaMortalidade = 'nova-mortalidade';
  static const String novoRecebimento = 'novo-recebimento';
  static const String novoConsumo = 'novo-consumo';
  static const String novoConsumoAgua = 'novo-consumo-agua';
  static const String finalizarLote = 'finalizar-lote';
  static const String fotoAnotacao = 'foto-anotacao'; // D101
  static const String visitaTecnica = 'visita-tecnica'; // D126

  // ── Chat ──────────────────────────────────────────────────────────────
  static const String chatList = 'chat-list';
  static const String chat = 'chat';

  // ── Checklist ─────────────────────────────────────────────────────────
  static const String checklist = 'checklist';

  // ── Sanidade ──────────────────────────────────────────────────────────
  static const String vacinacoes = 'vacinacoes';
  static const String novaVacinacao = 'nova-vacinacao';
  static const String medicamentos = 'medicamentos';
  static const String novoMedicamento = 'novo-medicamento';
  static const String visitantes = 'visitantes';
  static const String novoVisitante = 'novo-visitante';
  static const String gta = 'gta';
  static const String vacinasProgramadas = 'vacinas-programadas';
  static const String biosseguridade = 'biosseguridade';
  static const String trilhaAuditoria = 'trilha-auditoria';

  // ── Financeiro ────────────────────────────────────────────────────────
  static const String financeiroResumo = 'financeiro-resumo';
  static const String custos = 'custos';
  static const String novoCusto = 'novo-custo';
  static const String remuneracao = 'remuneracao';

  // ── Relatorios ────────────────────────────────────────────────────────
  static const String relatorios = 'relatorios';
  static const String comparativoLotes = 'comparativo-lotes';
  static const String relatorioPesagens = 'relatorio-pesagens';
  static const String relatorioMortalidade = 'relatorio-mortalidade';
  static const String relatorioConversao = 'relatorio-conversao';
  static const String relatorioConsumo = 'relatorio-consumo';

  // ── IA ────────────────────────────────────────────────────────────────
  static const String iaAssistente = 'ia-assistente';
  static const String iaAnalise = 'ia-analise';
  static const String adminIA = 'admin-ia';

  // ── WhatsApp ──────────────────────────────────────────────────────────
  static const String whatsapp = 'whatsapp';

  // ── IA de campo (P3-B) ──────────────────────────────────────────────
  static const String iaCampo = 'ia-campo';
  static const String iaCampoFoto = 'ia-campo-foto';
  static const String iaCampoAudio = 'ia-campo-audio';
  static const String iaCampoRotulagem = 'ia-campo-rotulagem';
  static const String iaCampoConfig = 'ia-campo-config';

  // ── IoT ───────────────────────────────────────────────────────────────
  static const String iotDashboard = 'iot-dashboard';
  static const String iotHistorico = 'iot-historico';
  static const String iotConfig = 'iot-config';

  // ── Clima ─────────────────────────────────────────────────────────────
  static const String clima = 'clima';
  static const String climaMapa = 'clima-mapa'; // P3-A

  // ── Galpao ────────────────────────────────────────────────────────────
  static const String mapaGalpoes = 'mapa-galpoes';
  static const String painel = 'painel';
  static const String galpaoDetalhe = 'galpao-detalhe';
  static const String galpaoForm = 'galpao-form';

  // ── Granja ──────────────────────────────────────────────────────────
  static const String granjaList = 'granja-list';
  static const String granjaDetail = 'granja-detail';
  static const String granjaForm = 'granja-form';
  static const String granjaFormEdit = 'granja-form-edit';

  // ── Configuracoes ─────────────────────────────────────────────────────
  static const String configuracoes = 'configuracoes';
  static const String editarPerfil = 'editar-perfil';
  static const String privacidade = 'privacidade';
  static const String meusDados = 'meus-dados';

  // ── Notificacoes ────────────────────────────────────────────────────
  static const String notificacoes = 'notificacoes';
  static const String preferenciasNotificacao = 'preferenciasNotificacao';

  // ── Produtores (visao tecnico) ──────────────────────────────────────
  static const String produtores = 'produtores';

  // ── Operacional (P3-D) ────────────────────────────────────────────────
  static const String agua = 'agua';
  static const String pragas = 'pragas';
  static const String tarefas = 'tarefas';
  static const String simulador = 'simulador';
  static const String linhaDoTempo = 'linha-do-tempo';
  static const String caixa = 'caixa';
  static const String notasFiscais = 'notas-fiscais';
  static const String romaneio = 'romaneio';
  static const String equipe = 'equipe';
  static const String cicloGalpao = 'ciclo-galpao';
  static const String terminal = 'terminal';
  static const String registroVoz = 'registro-voz';
  static const String auditoriaSanitaria = 'auditoria-sanitaria';
  static const String terminaisAdmin = 'terminais-admin';

  // ── Conta e cobrança ─────────────────────────────────────────────────
  static const String aceitarConvite = 'aceitar-convite';
  static const String meuPlano = 'meu-plano';
  static const String faturaDetalhe = 'fatura-detalhe';
  static const String cooperados = 'cooperados';
  static const String novoCooperado = 'novo-cooperado';
  static const String patrocinios = 'patrocinios';
  static const String organizacao = 'organizacao';
  static const String adminPlanos = 'admin-planos';
  static const String adminAssinaturas = 'admin-assinaturas';
  static const String adminOrganizacoes = 'admin-organizacoes';
  static const String adminCobranca = 'admin-cobranca';

  // ── Ajuda e primeiro uso (D143) ─────────────────────────────────────
  static const String ajuda = 'ajuda';
  static const String manual = 'manual';
  static const String primeirosPassos = 'primeiros-passos';
}
