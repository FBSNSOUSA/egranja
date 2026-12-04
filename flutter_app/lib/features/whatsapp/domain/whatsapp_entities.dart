// Entidades do WhatsApp (D43, §4.12). O deep link wa.me é o padrão; a
// Cloud API oficial só aparece quando o servidor a habilita.

/// Tipos de mensagem do relatório.
const List<String> kTiposEnvioWA = ['pesagem', 'mortalidade', 'resumo_diario', 'fechamento'];

String rotuloTipoEnvio(String t) => switch (t) {
      'pesagem' => 'Pesagem',
      'mortalidade' => 'Mortalidade',
      'resumo_diario' => 'Resumo do dia',
      'fechamento' => 'Fechamento do lote',
      'optin_convite' => 'Convite de opt-in',
      'confirmacao' => 'Confirmação',
      _ => t,
    };

/// Destinatário salvo do lote.
class DestinatarioWA {
  final String id;
  final String numero; // E.164 só dígitos
  final String numeroExibicao;
  final String? nome;
  final String situacao; // aguardando_consentimento | ativo | opt_out | nao_entregavel

  const DestinatarioWA({
    required this.id,
    required this.numero,
    required this.numeroExibicao,
    this.nome,
    this.situacao = 'aguardando_consentimento',
  });

  factory DestinatarioWA.fromJson(Map<String, dynamic> j) => DestinatarioWA(
        id: j['id'] as String,
        numero: j['numero'] as String? ?? '',
        numeroExibicao: j['numero_exibicao'] as String? ?? '+${j['numero'] ?? ''}',
        nome: j['nome'] as String?,
        situacao: j['situacao'] as String? ?? 'aguardando_consentimento',
      );

  String get titulo => (nome == null || nome!.isEmpty) ? numeroExibicao : nome!;

  String get situacaoRotulo => switch (situacao) {
        'ativo' => 'Aceitou receber pela API',
        'opt_out' => 'Pediu para não receber',
        'nao_entregavel' => 'Número sem WhatsApp',
        _ => 'Envio automático aguardando aceite',
      };

  bool get podeReceberCloud => situacao == 'ativo';

  /// Link wa.me com o texto (o envio manual não depende de opt-in: quem
  /// envia é a própria pessoa, pelo WhatsApp dela).
  Uri deepLink(String texto) =>
      Uri.https('wa.me', '/$numero', {'text': texto});
}

/// Prévia montada no backend (texto do deep link e parâmetros do template).
class MensagemWA {
  final String tipoEnvio;
  final String template;
  final String texto;
  final List<String> faltando;
  final String? refId;

  const MensagemWA({
    required this.tipoEnvio,
    required this.template,
    required this.texto,
    this.faltando = const [],
    this.refId,
  });

  factory MensagemWA.fromJson(Map<String, dynamic> j) => MensagemWA(
        tipoEnvio: j['tipo_envio'] as String? ?? '',
        template: j['template'] as String? ?? '',
        texto: j['texto'] as String? ?? '',
        faltando: (j['faltando'] as List? ?? const []).map((e) => e.toString()).toList(),
        refId: j['ref_id'] as String?,
      );
}

/// Linha do histórico (deep link ou Cloud API).
class HistoricoWA {
  final String id;
  final String canal; // deep_link | cloud_api
  final String? destinatario;
  final String? numero;
  final String tipoEnvio;
  final String status;
  final String? mensagem;
  final String? erroTitulo;
  final DateTime createdAt;

  const HistoricoWA({
    required this.id,
    required this.canal,
    this.destinatario,
    this.numero,
    required this.tipoEnvio,
    required this.status,
    this.mensagem,
    this.erroTitulo,
    required this.createdAt,
  });

  factory HistoricoWA.fromJson(Map<String, dynamic> j) => HistoricoWA(
        id: j['id'] as String,
        canal: j['canal'] as String? ?? 'deep_link',
        destinatario: j['destinatario'] as String?,
        numero: j['numero'] as String?,
        tipoEnvio: j['tipo_envio'] as String? ?? '',
        status: j['status'] as String? ?? '',
        mensagem: j['mensagem'] as String?,
        erroTitulo: j['erro_titulo'] as String?,
        createdAt: DateTime.parse(j['created_at'] as String),
      );

  String get statusRotulo => switch (status) {
        'compartilhado' => 'Aberto no WhatsApp',
        'queued' || 'retry' => 'Na fila',
        'sent_api' => 'Enviado',
        'delivered' => 'Entregue',
        'read' => 'Lido',
        'failed' => 'Falhou',
        'cancelled' => 'Cancelado',
        'enviado' => 'Enviado',
        _ => status,
      };
}
