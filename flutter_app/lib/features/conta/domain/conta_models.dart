// Modelos de contas, cooperados, organizações e cobrança (Granjex).
//
// Espelham o contrato da API (/conta, /faturas, /tecnico/cooperados,
// /organizacoes, /admin/planos...). Campos ausentes viram valores neutros
// para a tela nunca quebrar com uma resposta parcial.

import '../presentation/widgets/cobranca_ui.dart' show lerData;

Map<String, dynamic> _m(Object? v) => v is Map ? v.cast<String, dynamic>() : <String, dynamic>{};
List<Map<String, dynamic>> _lista(Object? v) =>
    v is List ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList() : const [];
String _s(Object? v) => v is String ? v : (v == null ? '' : '$v');
String? _sn(Object? v) => v is String && v.isNotEmpty ? v : null;
int _i(Object? v) => v is num ? v.toInt() : 0;
int? _in(Object? v) => v is num ? v.toInt() : null;
bool _b(Object? v) => v == true;

// ── Plano ────────────────────────────────────────────────────────────────

class Plano {
  final String id;
  final String codigo;
  final String nome;
  final String descricao;

  /// `null` = ilimitado.
  final int? maxGalpoes;
  final int precoCentavos;
  final int trialDias;
  final bool ativo;
  final int ordem;

  const Plano({
    required this.id,
    this.codigo = '',
    required this.nome,
    this.descricao = '',
    this.maxGalpoes,
    required this.precoCentavos,
    this.trialDias = 0,
    this.ativo = true,
    this.ordem = 0,
  });

  factory Plano.fromJson(Map<String, dynamic> j) => Plano(
        id: _s(j['id']),
        codigo: _s(j['codigo']),
        nome: _s(j['nome']),
        descricao: _s(j['descricao']),
        maxGalpoes: _in(j['max_galpoes']),
        precoCentavos: _i(j['preco_centavos']),
        trialDias: _i(j['trial_dias']),
        ativo: j['ativo'] is bool ? j['ativo'] as bool : true,
        ordem: _i(j['ordem']),
      );

  Map<String, dynamic> toJson() => {
        'codigo': codigo,
        'nome': nome,
        'descricao': descricao,
        'max_galpoes': maxGalpoes,
        'preco_centavos': precoCentavos,
        'trial_dias': trialDias,
        'ativo': ativo,
        'ordem': ordem,
      };

  /// `true` se a faixa comporta [galpoes].
  bool comporta(int galpoes) => maxGalpoes == null || galpoes <= maxGalpoes!;

  static Plano? tryParse(Object? v) => v is Map ? Plano.fromJson(_m(v)) : null;
}

// ── Fatura ───────────────────────────────────────────────────────────────

class FaturaItem {
  final String descricao;
  final String? produtorNome;
  final int? galpoes;
  final int? valorCentavos;

  const FaturaItem({required this.descricao, this.produtorNome, this.galpoes, this.valorCentavos});

  factory FaturaItem.fromJson(Map<String, dynamic> j) => FaturaItem(
        descricao: _s(j['descricao']),
        produtorNome: _sn(j['produtor_nome']),
        galpoes: _in(j['galpoes']),
        valorCentavos: _in(j['valor_centavos']),
      );
}

class Fatura {
  final String id;
  final DateTime? competencia;
  final DateTime? periodoInicio;
  final DateTime? periodoFim;
  final int valorCentavos;
  final DateTime? vencimento;

  /// pendente | paga | cancelada | estornada
  final String status;
  final bool vencida;

  /// pix | boleto | cartao | indefinida
  final String formaPagamento;
  final String descricao;
  final List<FaturaItem> itens;
  final String? linkPagamento;
  final String? boletoUrl;
  final String? linhaDigitavel;
  final String? pixCopiaCola;
  final String? pixQrcodeBase64;
  final DateTime? pagaEm;

  /// nao_emitida | agendada | emitida | erro
  final String nfseStatus;
  final String? nfseUrl;
  final String pagadorNome;

  /// Só em desenvolvimento com o gateway fake: mostra "Simular pagamento".
  final bool simulavel;

  /// Gateway sem cobrança real (simulado ou sandbox): mostra o aviso de teste.
  final bool ambienteTeste;

  const Fatura({
    required this.id,
    this.competencia,
    this.periodoInicio,
    this.periodoFim,
    required this.valorCentavos,
    this.vencimento,
    required this.status,
    this.vencida = false,
    this.formaPagamento = 'indefinida',
    this.descricao = '',
    this.itens = const [],
    this.linkPagamento,
    this.boletoUrl,
    this.linhaDigitavel,
    this.pixCopiaCola,
    this.pixQrcodeBase64,
    this.pagaEm,
    this.nfseStatus = 'nao_emitida',
    this.nfseUrl,
    this.pagadorNome = '',
    this.simulavel = false,
    this.ambienteTeste = false,
  });

  factory Fatura.fromJson(Map<String, dynamic> j) => Fatura(
        id: _s(j['id']),
        competencia: lerData(j['competencia']),
        periodoInicio: lerData(j['periodo_inicio']),
        periodoFim: lerData(j['periodo_fim']),
        valorCentavos: _i(j['valor_centavos']),
        vencimento: lerData(j['vencimento']),
        status: _s(j['status']).isEmpty ? 'pendente' : _s(j['status']),
        vencida: _b(j['vencida']),
        formaPagamento: _s(j['forma_pagamento']).isEmpty ? 'indefinida' : _s(j['forma_pagamento']),
        descricao: _s(j['descricao']),
        itens: _lista(j['itens']).map(FaturaItem.fromJson).toList(),
        linkPagamento: _sn(j['link_pagamento']),
        boletoUrl: _sn(j['boleto_url']),
        linhaDigitavel: _sn(j['linha_digitavel']),
        pixCopiaCola: _sn(j['pix_copia_cola']),
        pixQrcodeBase64: _sn(j['pix_qrcode_base64']),
        pagaEm: lerData(j['paga_em']),
        nfseStatus: _s(j['nfse_status']).isEmpty ? 'nao_emitida' : _s(j['nfse_status']),
        nfseUrl: _sn(j['nfse_url']),
        pagadorNome: _s(j['pagador_nome']),
        simulavel: _b(j['simulavel']),
        ambienteTeste: _b(j['ambiente_teste']),
      );

  static Fatura? tryParse(Object? v) => v is Map ? Fatura.fromJson(_m(v)) : null;

  bool get emAberto => status == 'pendente';
}

// ── Estado da conta (GET /conta/plano) ───────────────────────────────────

class AssinaturaResumo {
  final String id;

  /// trial | ativa | patrocinada | carencia | cancelada
  final String status;
  final String formaPagamento;
  final DateTime? trialAte;
  final DateTime? periodoFim;
  final DateTime? carenciaAte;
  final DateTime? canceladaEm;

  const AssinaturaResumo({
    required this.id,
    required this.status,
    this.formaPagamento = 'indefinida',
    this.trialAte,
    this.periodoFim,
    this.carenciaAte,
    this.canceladaEm,
  });

  factory AssinaturaResumo.fromJson(Map<String, dynamic> j) => AssinaturaResumo(
        id: _s(j['id']),
        status: _s(j['status']),
        formaPagamento: _s(j['forma_pagamento']).isEmpty ? 'indefinida' : _s(j['forma_pagamento']),
        trialAte: lerData(j['trial_ate']),
        periodoFim: lerData(j['periodo_fim']),
        carenciaAte: lerData(j['carencia_ate']),
        canceladaEm: lerData(j['cancelada_em']),
      );
}

class PatrocinioInfo {
  /// tecnico | organizacao
  final String patrocinadorTipo;
  final String patrocinadorNome;
  final DateTime? desde;
  final bool meu;

  const PatrocinioInfo({
    required this.patrocinadorTipo,
    required this.patrocinadorNome,
    this.desde,
    this.meu = false,
  });

  factory PatrocinioInfo.fromJson(Map<String, dynamic> j) => PatrocinioInfo(
        patrocinadorTipo: _s(j['patrocinador_tipo']),
        patrocinadorNome: _s(j['patrocinador_nome']),
        desde: lerData(j['desde']),
        meu: _b(j['meu']),
      );

  static PatrocinioInfo? tryParse(Object? v) => v is Map ? PatrocinioInfo.fromJson(_m(v)) : null;
}

class EstadoConta {
  /// livre | trial | ativa | patrocinada | aviso_pagamento | carencia | bloqueada
  final String situacao;
  final bool escritaLiberada;
  final String? aviso;
  final Plano? plano;
  final int? limiteGalpoes;
  final int galpoesEmUso;
  final AssinaturaResumo? assinatura;
  final PatrocinioInfo? patrocinio;
  final Fatura? faturaEmAberto;
  final List<Plano> planosDisponiveis;

  const EstadoConta({
    required this.situacao,
    this.escritaLiberada = true,
    this.aviso,
    this.plano,
    this.limiteGalpoes,
    this.galpoesEmUso = 0,
    this.assinatura,
    this.patrocinio,
    this.faturaEmAberto,
    this.planosDisponiveis = const [],
  });

  factory EstadoConta.fromJson(Map<String, dynamic> j) => EstadoConta(
        situacao: _s(j['situacao']).isEmpty ? 'livre' : _s(j['situacao']),
        escritaLiberada: j['escrita_liberada'] is bool ? j['escrita_liberada'] as bool : true,
        aviso: _sn(j['aviso']),
        plano: Plano.tryParse(j['plano']),
        limiteGalpoes: _in(j['limite_galpoes']),
        galpoesEmUso: _i(j['galpoes_em_uso']),
        assinatura: j['assinatura'] is Map ? AssinaturaResumo.fromJson(_m(j['assinatura'])) : null,
        patrocinio: PatrocinioInfo.tryParse(j['patrocinio']),
        faturaEmAberto: Fatura.tryParse(j['fatura_em_aberto']),
        planosDisponiveis: _lista(j['planos_disponiveis']).map(Plano.fromJson).toList()
          ..sort((a, b) => a.ordem.compareTo(b.ordem)),
      );

  /// Dias de trial restantes (0 no último dia), ou null fora do trial.
  int? diasTrialRestantes(DateTime hoje) {
    final ate = assinatura?.trialAte;
    if (ate == null) return null;
    final h = DateTime(hoje.year, hoje.month, hoje.day);
    return DateTime(ate.year, ate.month, ate.day).difference(h).inDays;
  }

  /// Pode escolher/trocar plano por conta própria (não patrocinado).
  bool get assinaPorContaPropria => situacao != 'patrocinada' && situacao != 'livre';

  /// Tem assinatura paga ativa (troca de plano em vez de assinar).
  bool get assinaturaAtiva => assinatura?.status == 'ativa';
}

class TecnicoAcesso {
  final String tecnicoId;
  final String nome;
  final String email;
  final String telefone;

  /// leitura | gestao
  final String acesso;

  /// admin | cooperado | organizacao
  final String origem;
  final DateTime? desde;

  const TecnicoAcesso({
    required this.tecnicoId,
    required this.nome,
    this.email = '',
    this.telefone = '',
    required this.acesso,
    this.origem = 'admin',
    this.desde,
  });

  factory TecnicoAcesso.fromJson(Map<String, dynamic> j) => TecnicoAcesso(
        tecnicoId: _s(j['tecnico_id']),
        nome: _s(j['nome']),
        email: _s(j['email']),
        telefone: _s(j['telefone']),
        acesso: _s(j['acesso']).isEmpty ? 'leitura' : _s(j['acesso']),
        origem: _s(j['origem']).isEmpty ? 'admin' : _s(j['origem']),
        desde: lerData(j['desde']),
      );
}

// ── Patrocínios (técnico e organização) ──────────────────────────────────

class Patrocinado {
  final String produtorId;
  final String nome;
  final int galpoes;
  final DateTime? desde;

  const Patrocinado({required this.produtorId, required this.nome, this.galpoes = 0, this.desde});

  factory Patrocinado.fromJson(Map<String, dynamic> j) => Patrocinado(
        produtorId: _s(j['produtor_id']),
        nome: _s(j['nome']),
        galpoes: _i(j['galpoes']),
        desde: lerData(j['desde']),
      );
}

class Elegivel {
  final String produtorId;
  final String nome;
  final int galpoes;
  final bool patrocinadoPorOutro;

  const Elegivel({required this.produtorId, required this.nome, this.galpoes = 0, this.patrocinadoPorOutro = false});

  factory Elegivel.fromJson(Map<String, dynamic> j) => Elegivel(
        produtorId: _s(j['produtor_id']),
        nome: _s(j['nome']),
        galpoes: _i(j['galpoes']),
        patrocinadoPorOutro: _b(j['patrocinado_por_outro']),
      );
}

class ResumoPatrocinio {
  final AssinaturaResumo? assinatura;
  final Plano? plano;
  final int galpoesPatrocinados;
  final int valorMensalCentavos;
  final List<Patrocinado> patrocinados;
  final List<Elegivel> elegiveis;
  final Fatura? faturaEmAberto;

  const ResumoPatrocinio({
    this.assinatura,
    this.plano,
    this.galpoesPatrocinados = 0,
    this.valorMensalCentavos = 0,
    this.patrocinados = const [],
    this.elegiveis = const [],
    this.faturaEmAberto,
  });

  factory ResumoPatrocinio.fromJson(Map<String, dynamic> j) => ResumoPatrocinio(
        assinatura: j['assinatura'] is Map ? AssinaturaResumo.fromJson(_m(j['assinatura'])) : null,
        plano: Plano.tryParse(j['plano']),
        galpoesPatrocinados: _i(j['galpoes_patrocinados']),
        valorMensalCentavos: _i(j['valor_mensal_centavos']),
        patrocinados: _lista(j['patrocinados']).map(Patrocinado.fromJson).toList(),
        elegiveis: _lista(j['elegiveis']).map(Elegivel.fromJson).toList(),
        faturaEmAberto: Fatura.tryParse(j['fatura_em_aberto']),
      );
}

// ── Termo de uso e convite (públicos) ────────────────────────────────────

class SecaoTexto {
  final String titulo;
  final String texto;
  const SecaoTexto({required this.titulo, required this.texto});
}

class TermoUso {
  final String versao;
  final String titulo;
  final List<SecaoTexto> secoes;

  const TermoUso({required this.versao, required this.titulo, this.secoes = const []});

  factory TermoUso.fromJson(Map<String, dynamic> j) => TermoUso(
        versao: _s(j['versao']),
        titulo: _s(j['titulo']),
        secoes: _lista(j['secoes']).map((e) => SecaoTexto(titulo: _s(e['titulo']), texto: _s(e['texto']))).toList(),
      );
}

class GranjaResumo {
  final String id;
  final String nome;
  final String cidade;
  final String estado;
  final int galpoes;

  const GranjaResumo({this.id = '', required this.nome, this.cidade = '', this.estado = '', this.galpoes = 0});

  factory GranjaResumo.fromJson(Map<String, dynamic> j) => GranjaResumo(
        id: _s(j['id']),
        nome: _s(j['nome']),
        cidade: _s(j['cidade']),
        estado: _s(j['estado']),
        galpoes: _i(j['galpoes']),
      );

  String get local => [cidade, estado].where((e) => e.isNotEmpty).join(' - ');
}

class ConviteInfo {
  final String produtorNome;
  final String email;
  final String tecnicoNome;
  final List<GranjaResumo> granjas;
  final DateTime? expiraEm;

  const ConviteInfo({
    required this.produtorNome,
    this.email = '',
    required this.tecnicoNome,
    this.granjas = const [],
    this.expiraEm,
  });

  factory ConviteInfo.fromJson(Map<String, dynamic> j) => ConviteInfo(
        produtorNome: _s(j['produtor_nome']),
        email: _s(j['email']),
        tecnicoNome: _s(j['tecnico_nome']),
        granjas: _lista(j['granjas']).map(GranjaResumo.fromJson).toList(),
        expiraEm: lerData(j['expira_em']),
      );
}

// ── Cooperados (técnico) ─────────────────────────────────────────────────

class ConviteEstado {
  final DateTime? expiraEm;
  final DateTime? enviadoEm;
  final bool expirado;

  const ConviteEstado({this.expiraEm, this.enviadoEm, this.expirado = false});

  factory ConviteEstado.fromJson(Map<String, dynamic> j) => ConviteEstado(
        expiraEm: lerData(j['expira_em']),
        enviadoEm: lerData(j['enviado_em']),
        expirado: _b(j['expirado']),
      );
}

class Cooperado {
  final String produtorId;
  final String nome;
  final String email;
  final String telefone;

  /// ativo | convidado
  final String situacao;
  final String acesso;
  final String origem;
  final List<GranjaResumo> granjas;
  final int galpoesTotal;
  final ConviteEstado? convite;
  final PatrocinioInfo? patrocinio;

  const Cooperado({
    required this.produtorId,
    required this.nome,
    this.email = '',
    this.telefone = '',
    required this.situacao,
    this.acesso = 'gestao',
    this.origem = 'cooperado',
    this.granjas = const [],
    this.galpoesTotal = 0,
    this.convite,
    this.patrocinio,
  });

  factory Cooperado.fromJson(Map<String, dynamic> j) => Cooperado(
        produtorId: _s(j['produtor_id']),
        nome: _s(j['nome']),
        email: _s(j['email']),
        telefone: _s(j['telefone']),
        situacao: _s(j['situacao']).isEmpty ? 'ativo' : _s(j['situacao']),
        acesso: _s(j['acesso']),
        origem: _s(j['origem']),
        granjas: _lista(j['granjas']).map(GranjaResumo.fromJson).toList(),
        galpoesTotal: _i(j['galpoes_total']),
        convite: j['convite'] is Map ? ConviteEstado.fromJson(_m(j['convite'])) : null,
        patrocinio: PatrocinioInfo.tryParse(j['patrocinio']),
      );

  bool get convidado => situacao == 'convidado';
  bool get conviteExpirado => convidado && (convite?.expirado ?? false);
}

class ConviteLink {
  final String link;
  final String whatsappUrl;
  final String mensagem;
  final DateTime? expiraEm;
  final bool emailEnviado;

  const ConviteLink({
    required this.link,
    this.whatsappUrl = '',
    this.mensagem = '',
    this.expiraEm,
    this.emailEnviado = false,
  });

  factory ConviteLink.fromJson(Map<String, dynamic> j) => ConviteLink(
        link: _s(j['link']),
        whatsappUrl: _s(j['whatsapp_url']),
        mensagem: _s(j['mensagem']),
        expiraEm: lerData(j['expira_em']),
        emailEnviado: _b(j['email_enviado']),
      );
}

class NovoCooperado {
  final String nome;
  final String email;
  final String telefone;
  final String? cpfCnpj;
  final String granjaNome;
  final String cidade;
  final String estado;
  final List<({String nome, int? capacidade})> galpoes;
  final bool patrocinar;

  /// Organização à qual o cooperado é vinculado (opcional).
  final String? organizacaoId;

  const NovoCooperado({
    required this.nome,
    required this.email,
    required this.telefone,
    this.cpfCnpj,
    required this.granjaNome,
    required this.cidade,
    required this.estado,
    required this.galpoes,
    this.patrocinar = false,
    this.organizacaoId,
  });

  Map<String, dynamic> toJson() => {
        'produtor': {
          'nome': nome,
          'email': email,
          'telefone': telefone,
          if (cpfCnpj != null && cpfCnpj!.isNotEmpty) 'cpf_cnpj': cpfCnpj,
        },
        'granja': {'nome': granjaNome, 'cidade': cidade, 'estado': estado},
        'galpoes': [
          for (final g in galpoes) {'nome': g.nome, if (g.capacidade != null) 'capacidade': g.capacidade},
        ],
        'declaracao_autorizacao': true,
        'patrocinar': patrocinar,
        'organizacao_id': ?organizacaoId,
      };
}

// ── Organização ──────────────────────────────────────────────────────────

class OrganizacaoResumo {
  final String id;
  final String nome;
  final String tipo;

  /// gestor | tecnico | produtor
  final String papel;

  const OrganizacaoResumo({required this.id, required this.nome, this.tipo = '', required this.papel});

  factory OrganizacaoResumo.fromJson(Map<String, dynamic> j) => OrganizacaoResumo(
        id: _s(j['id']),
        nome: _s(j['nome']),
        tipo: _s(j['tipo']),
        papel: _s(j['papel']),
      );
}

class OrganizacaoDetalhe {
  final String id;
  final String nome;
  final String tipo;
  final String cpfCnpj;
  final String emailCobranca;
  final bool ativo;
  final String papel;
  final int membrosTotal;

  const OrganizacaoDetalhe({
    required this.id,
    required this.nome,
    this.tipo = '',
    this.cpfCnpj = '',
    this.emailCobranca = '',
    this.ativo = true,
    this.papel = '',
    this.membrosTotal = 0,
  });

  factory OrganizacaoDetalhe.fromJson(Map<String, dynamic> j) => OrganizacaoDetalhe(
        id: _s(j['id']),
        nome: _s(j['nome']),
        tipo: _s(j['tipo']),
        cpfCnpj: _s(j['cpf_cnpj']),
        emailCobranca: _s(j['email_cobranca']),
        ativo: j['ativo'] is bool ? j['ativo'] as bool : true,
        papel: _s(j['papel']),
        membrosTotal: _i(j['membros_total']),
      );

  bool get gestor => papel == 'gestor';
}

class MembroOrganizacao {
  final String usuarioId;
  final String nome;
  final String email;
  final String tipo;
  final String papel;
  final DateTime? desde;
  final int galpoes;

  const MembroOrganizacao({
    required this.usuarioId,
    required this.nome,
    this.email = '',
    this.tipo = '',
    required this.papel,
    this.desde,
    this.galpoes = 0,
  });

  factory MembroOrganizacao.fromJson(Map<String, dynamic> j) => MembroOrganizacao(
        usuarioId: _s(j['usuario_id']),
        nome: _s(j['nome']),
        email: _s(j['email']),
        tipo: _s(j['tipo']),
        papel: _s(j['papel']),
        desde: lerData(j['desde']),
        galpoes: _i(j['galpoes']),
      );
}

/// Perfil estendido (GET /auth/profile): situação e organizações.
class PerfilConta {
  final String situacao;
  final List<OrganizacaoResumo> organizacoes;

  const PerfilConta({this.situacao = 'ativo', this.organizacoes = const []});

  factory PerfilConta.fromJson(Map<String, dynamic> j) => PerfilConta(
        situacao: _s(j['situacao']).isEmpty ? 'ativo' : _s(j['situacao']),
        organizacoes: _lista(j['organizacoes']).map(OrganizacaoResumo.fromJson).toList(),
      );
}

// ── Admin da plataforma ──────────────────────────────────────────────────

class AssinaturaAdmin {
  final String id;
  final String pagadorTipo;
  final String pagadorNome;
  final String pagadorEmail;
  final String planoNome;
  final String status;
  final String situacao;
  final int galpoes;
  final int valorMensalCentavos;
  final DateTime? trialAte;
  final DateTime? periodoFim;
  final DateTime? faturaVencidaDesde;
  final int patrocinados;

  const AssinaturaAdmin({
    required this.id,
    required this.pagadorTipo,
    required this.pagadorNome,
    this.pagadorEmail = '',
    this.planoNome = '',
    this.status = '',
    this.situacao = '',
    this.galpoes = 0,
    this.valorMensalCentavos = 0,
    this.trialAte,
    this.periodoFim,
    this.faturaVencidaDesde,
    this.patrocinados = 0,
  });

  factory AssinaturaAdmin.fromJson(Map<String, dynamic> j) => AssinaturaAdmin(
        id: _s(j['id']),
        pagadorTipo: _s(j['pagador_tipo']),
        pagadorNome: _s(j['pagador_nome']),
        pagadorEmail: _s(j['pagador_email']),
        planoNome: _s(j['plano_nome']),
        status: _s(j['status']),
        situacao: _s(j['situacao']),
        galpoes: _i(j['galpoes']),
        valorMensalCentavos: _i(j['valor_mensal_centavos']),
        trialAte: lerData(j['trial_ate']),
        periodoFim: lerData(j['periodo_fim']),
        faturaVencidaDesde: lerData(j['fatura_vencida_desde']),
        patrocinados: _i(j['patrocinados']),
      );
}

class OrganizacaoAdmin {
  final String id;
  final String nome;
  final String tipo;
  final String cpfCnpj;
  final String emailCobranca;
  final bool ativo;
  final int membros;
  final List<String> gestores;

  const OrganizacaoAdmin({
    required this.id,
    required this.nome,
    this.tipo = 'cooperativa',
    this.cpfCnpj = '',
    this.emailCobranca = '',
    this.ativo = true,
    this.membros = 0,
    this.gestores = const [],
  });

  factory OrganizacaoAdmin.fromJson(Map<String, dynamic> j) => OrganizacaoAdmin(
        id: _s(j['id']),
        nome: _s(j['nome']),
        tipo: _s(j['tipo']),
        cpfCnpj: _s(j['cpf_cnpj']),
        emailCobranca: _s(j['email_cobranca']),
        ativo: j['ativo'] is bool ? j['ativo'] as bool : true,
        membros: _i(j['membros']),
        gestores: (j['gestores'] is List) ? (j['gestores'] as List).map(_s).toList() : const [],
      );
}

class ParametrosCobranca {
  final int carenciaInadimplenciaDias;
  final int carenciaPatrocinioDias;
  final int diasVencimento;
  final String? trialPlanoId;
  final String gateway;

  const ParametrosCobranca({
    required this.carenciaInadimplenciaDias,
    required this.carenciaPatrocinioDias,
    required this.diasVencimento,
    this.trialPlanoId,
    this.gateway = 'fake',
  });

  factory ParametrosCobranca.fromJson(Map<String, dynamic> j) => ParametrosCobranca(
        carenciaInadimplenciaDias: _i(j['carencia_inadimplencia_dias']),
        carenciaPatrocinioDias: _i(j['carencia_patrocinio_dias']),
        diasVencimento: _i(j['dias_vencimento']),
        trialPlanoId: _sn(j['trial_plano_id']),
        gateway: _s(j['gateway']).isEmpty ? 'fake' : _s(j['gateway']),
      );

  Map<String, dynamic> toJson() => {
        'carencia_inadimplencia_dias': carenciaInadimplenciaDias,
        'carencia_patrocinio_dias': carenciaPatrocinioDias,
        'dias_vencimento': diasVencimento,
        'trial_plano_id': trialPlanoId,
      };
}
